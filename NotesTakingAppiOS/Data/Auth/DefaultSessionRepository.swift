import Foundation
import os

extension Logger {
    /// Auth lifecycle events. Only categories are logged: never tokens, profile values or provider messages.
    static let auth = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.example.notesapp", category: "Auth")
}

/// Access token of one session, captured when a protected request is sent. Only the data layer sees it.
struct AccessGrant: Equatable, Sendable {
    let identity: SessionIdentity
    let accessToken: String
}

enum CredentialError: Error, Equatable, Sendable {
    /// The session is no longer the current one.
    case sessionChanged
    /// The session was rejected for good and has been cleared.
    case sessionEnded
    /// Renewal failed temporarily; the session is kept for a later attempt.
    case temporarilyUnavailable
}

/// Data-layer view of the session used by authenticated transports: hands out the current access token and
/// coordinates renewal after a 401.
protocol SessionCredentialProviding: Sendable {
    /// The current access token of `identity`, or `CredentialError.sessionChanged` when it is not current.
    func accessGrant(for identity: SessionIdentity) async throws -> AccessGrant
    /// Renews the session whose `grant` was rejected. Concurrent callers for the same rejected token share one
    /// renewal; a grant already superseded by a committed renewal returns the newer one without a new request.
    func renewAfterRejection(of grant: AccessGrant) async throws -> AccessGrant
    /// Clears the session when `grant` is still its current access token (the replayed request was refused too).
    func invalidate(_ grant: AccessGrant) async
}

private struct InFlightRenewal {
    let identity: SessionIdentity
    let staleToken: String
    let task: Task<AccessGrant, Error>
}

/// App-scoped owner of the session: serialises sign-in, restore and sign-out and keeps the credentials inside
/// the data and domain layers.
actor DefaultSessionRepository: SessionRepository, SessionCredentialProviding {
    private let gateway: BrowserAuthGateway
    private let store: SessionStoring
    private let renewer: TokenRenewing?
    private var current: Session?
    private var attemptPending = false
    private var renewal: InFlightRenewal?

    init(gateway: BrowserAuthGateway, store: SessionStoring, renewer: TokenRenewing? = nil) {
        self.gateway = gateway
        self.store = store
        self.renewer = renewer
    }

    func restoreSession() async -> ActiveAccount? {
        do {
            current = try store.load()
        } catch {
            Logger.auth.error("session restore failed: storage unavailable")
            current = nil
        }
        return current?.account
    }

    func signIn() async throws -> ActiveAccount? {
        guard !attemptPending else { throw SessionError.attemptInProgress }
        attemptPending = true
        defer { attemptPending = false }

        let result: AuthorizationResult
        do {
            result = try await gateway.authorize()
        } catch BrowserAuthError.cancelled {
            Logger.auth.info("sign-in dismissed by the user")
            return nil
        } catch SessionError.notConfigured {
            Logger.auth.error("sign-in blocked: tenant configuration is missing or invalid")
            throw SessionError.notConfigured
        } catch {
            Logger.auth.error("sign-in failed: hosted flow did not complete")
            throw SessionError.authorizationFailed
        }

        let session = Session(
            identity: SessionIdentity(subject: result.subject, generation: UUID()),
            credentials: result.credentials,
            profile: result.profile
        )
        do {
            try store.save(session)
        } catch {
            Logger.auth.error("sign-in failed: session could not be stored")
            throw SessionError.storageFailed
        }
        current = session
        Logger.auth.info("sign-in completed")
        return session.account
    }

    func signOut(_ identity: SessionIdentity) async throws {
        guard let session = current, session.identity == identity else { throw SessionError.sessionChanged }
        do {
            try await gateway.clearBrowserSession()
        } catch {
            Logger.auth.error("sign-out failed: browser session was not cleared")
            throw SessionError.signOutFailed
        }
        guard current?.identity == identity else { throw SessionError.sessionChanged }
        do {
            try store.delete()
        } catch {
            Logger.auth.error("sign-out failed: stored session was not removed")
            throw SessionError.storageFailed
        }
        current = nil
        Logger.auth.info("sign-out completed")
    }

    // MARK: - Protected-request credentials

    func accessGrant(for identity: SessionIdentity) async throws -> AccessGrant {
        guard let session = current, session.identity == identity else { throw CredentialError.sessionChanged }
        return Self.grant(for: session)
    }

    func renewAfterRejection(of grant: AccessGrant) async throws -> AccessGrant {
        guard let session = current, session.identity == grant.identity else { throw CredentialError.sessionChanged }
        if session.credentials.accessToken != grant.accessToken {
            return Self.grant(for: session)
        }
        if let renewal, renewal.identity == grant.identity, renewal.staleToken == grant.accessToken {
            return try await renewal.task.value
        }
        let task = Task { try await self.performRenewal(of: session) }
        renewal = InFlightRenewal(identity: session.identity, staleToken: grant.accessToken, task: task)
        return try await task.value
    }

    func invalidate(_ grant: AccessGrant) async {
        guard let session = current, session.identity == grant.identity,
              session.credentials.accessToken == grant.accessToken else { return }
        endSession(session)
    }

    private func performRenewal(of session: Session) async throws -> AccessGrant {
        defer { renewal = nil }
        guard let refreshToken = session.credentials.refreshToken, !refreshToken.isEmpty else {
            Logger.auth.notice("renewal skipped: session has no refresh credential")
            endSession(session)
            throw CredentialError.sessionEnded
        }
        guard let renewer else {
            Logger.auth.error("renewal unavailable: no token renewer is configured")
            throw CredentialError.temporarilyUnavailable
        }
        let renewed: RenewedCredentials
        do {
            renewed = try await renewer.renew(refreshToken: refreshToken)
        } catch TokenRenewalError.rejected {
            Logger.auth.notice("renewal rejected by the provider")
            endSession(session)
            throw CredentialError.sessionEnded
        } catch {
            Logger.auth.notice("renewal failed temporarily")
            throw CredentialError.temporarilyUnavailable
        }
        guard let latest = current, latest.identity == session.identity else { throw CredentialError.sessionChanged }
        if latest.credentials.accessToken != session.credentials.accessToken {
            return Self.grant(for: latest)
        }
        let updated = Session(
            identity: latest.identity,
            credentials: SessionCredentials(
                accessToken: renewed.accessToken,
                refreshToken: renewed.refreshToken ?? latest.credentials.refreshToken,
                idToken: renewed.idToken ?? latest.credentials.idToken,
                expiresAt: renewed.expiresAt
            ),
            profile: latest.profile
        )
        do {
            try store.save(updated)
        } catch {
            Logger.auth.error("renewal failed: renewed session could not be stored")
            throw CredentialError.temporarilyUnavailable
        }
        current = updated
        Logger.auth.info("session renewed")
        return Self.grant(for: updated)
    }

    /// Removes a rejected session. The in-memory session is dropped even when storage cannot be cleared, so
    /// the rejected credentials are never used again in this run.
    private func endSession(_ session: Session) {
        do {
            try store.delete()
        } catch {
            Logger.auth.error("rejected session could not be removed from storage")
        }
        current = nil
        Logger.auth.notice("session ended: sign-in required")
    }

    private static func grant(for session: Session) -> AccessGrant {
        AccessGrant(identity: session.identity, accessToken: session.credentials.accessToken)
    }
}
