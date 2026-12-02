import Foundation
import os

extension Logger {
    /// Auth lifecycle events. Only categories are logged: never tokens, profile values or provider messages.
    static let auth = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.example.notesapp", category: "Auth")
}

/// App-scoped owner of the session: serialises sign-in, restore and sign-out and keeps the credentials inside
/// the data and domain layers.
actor DefaultSessionRepository: SessionRepository {
    private let gateway: BrowserAuthGateway
    private let store: SessionStoring
    private var current: Session?
    private var attemptPending = false

    init(gateway: BrowserAuthGateway, store: SessionStoring) {
        self.gateway = gateway
        self.store = store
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
}
