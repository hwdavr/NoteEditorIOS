import Foundation
import Testing
@testable import NotesTakingAppiOS

/// Test double for the hosted browser boundary. The Auth0 SDK cannot reach a hosted tenant from unit tests, so the
/// gateway returns the result a verified callback would produce; the real gateway is covered on-device.
final class FakeBrowserAuthGateway: BrowserAuthGateway, @unchecked Sendable {
    private let authorizationResult: AuthorizationResult?
    private let authorizationError: Error?
    private let clearError: Error?

    init(result: AuthorizationResult? = nil, authorizationError: Error? = nil, clearError: Error? = nil) {
        self.authorizationResult = result
        self.authorizationError = authorizationError
        self.clearError = clearError
    }

    func authorize() async throws -> AuthorizationResult {
        if let authorizationError { throw authorizationError }
        guard let authorizationResult else { throw BrowserAuthError.failed }
        return authorizationResult
    }

    func clearBrowserSession() async throws {
        if let clearError { throw clearError }
    }
}

/// In-memory secure-store double at the storage boundary, recording the last session written.
final class InMemorySessionStore: SessionStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var session: Session?
    private let failsOnSave: Bool

    init(session: Session? = nil, failsOnSave: Bool = false) {
        self.session = session
        self.failsOnSave = failsOnSave
    }

    var savedSession: Session? { lock.withLock { session } }

    func load() throws -> Session? { lock.withLock { session } }

    func save(_ session: Session) throws {
        try lock.withLock {
            if failsOnSave { throw SessionStoreError.keychain(-25300) }
            self.session = session
        }
    }

    func delete() throws { lock.withLock { session = nil } }
}

/// Builds an unsigned JWT-shaped ID token from fixture claims. Signature validation is the SDK's job and is not
/// under test here; the app only decodes the claims it has already accepted.
func makeFixtureIDToken(_ claims: [String: Any]) throws -> String {
    func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
    let header = try JSONSerialization.data(withJSONObject: ["alg": "none", "typ": "JWT"])
    let payload = try JSONSerialization.data(withJSONObject: claims)
    return "\(base64URL(header)).\(base64URL(payload)).fixture"
}

struct AuthSessionIntegrationTests {
    @Test func testAuthenticationReadTheActiveAccountProfile() async throws {
        let authorization = try SharedScenario.load("auth0-authorization.json")
        let tokenGrants = try SharedScenario.load("auth0-token-grants.json")
        _ = try authorization.caseNamed("callbackSuccess")
        let grant = try tokenGrants.caseNamed("authorizationCodeGrant")

        let subject = try #require(grant["subject"] as? String)
        let profile = try #require(grant["profile"] as? [String: String])
        let tokens = try #require(grant["tokens"] as? [String: String])
        let expected = try #require(grant["expected"] as? [String: Any])
        #expect(expected["domain"] as? String == "credentials-committed")

        let idToken = try makeFixtureIDToken([
            "sub": subject, "name": profile["name"] ?? "", "email": profile["email"] ?? ""
        ])
        let parsed = try #require(IDTokenClaims(idToken: idToken))
        #expect(parsed.subject == subject)

        let gateway = FakeBrowserAuthGateway(result: AuthorizationResult(
            subject: parsed.subject,
            credentials: SessionCredentials(
                accessToken: try #require(tokens["accessToken"]),
                refreshToken: tokens["refreshToken"],
                idToken: idToken,
                expiresAt: Date(timeIntervalSinceNow: 3600)
            ),
            profile: AccountProfile(name: parsed.name, email: parsed.email)
        ))
        let store = InMemorySessionStore()
        let repository = DefaultSessionRepository(gateway: gateway, store: store)

        let account = try #require(try await repository.signIn())

        #expect(account.profile.name == profile["name"])
        #expect(account.profile.email == profile["email"])
        let saved = try #require(store.savedSession)
        #expect(saved.profile == account.profile)
        #expect(saved.credentials.accessToken == tokens["accessToken"])
        #expect(saved.credentials.refreshToken == tokens["refreshToken"])
        #expect(saved.credentials.idToken == idToken)
    }

    @Test func testSignInDismissedByTheUserStoresNoSession() async throws {
        let scenario = try SharedScenario.load("auth0-authorization.json")
        let dismissed = try scenario.caseNamed("userCancelled")
        #expect((dismissed["expected"] as? [String: Any])?["domain"] as? String == "no-session")

        let store = InMemorySessionStore()
        let repository = DefaultSessionRepository(
            gateway: FakeBrowserAuthGateway(authorizationError: BrowserAuthError.cancelled),
            store: store
        )

        #expect(try await repository.signIn() == nil)
        #expect(store.savedSession == nil)
    }

    @Test func testSignInWithMissingConfigurationFailsClosed() async throws {
        let scenario = try SharedScenario.load("auth0-authorization.json")
        try scenario.requireScenarioID("auth0-authorization")

        let store = InMemorySessionStore()
        let repository = DefaultSessionRepository(
            gateway: FakeBrowserAuthGateway(authorizationError: SessionError.notConfigured),
            store: store
        )

        await #expect(throws: SessionError.notConfigured) {
            _ = try await repository.signIn()
        }
        #expect(store.savedSession == nil)
    }

    @Test func testAuthorizationRejectedStoresNoSession() async throws {
        let scenario = try SharedScenario.load("auth0-authorization.json")
        let mismatch = try scenario.caseNamed("stateMismatch")
        #expect((mismatch["expected"] as? [String: Any])?["domain"] as? String == "no-session")

        let store = InMemorySessionStore()
        let repository = DefaultSessionRepository(
            gateway: FakeBrowserAuthGateway(authorizationError: BrowserAuthError.failed),
            store: store
        )

        await #expect(throws: SessionError.authorizationFailed) {
            _ = try await repository.signIn()
        }
        #expect(store.savedSession == nil)
    }

    @Test func testFirstSessionStorageFailureDoesNotPublishASession() async throws {
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let grant = try grants.caseNamed("authorizationCodeGrant")
        let tokens = try #require(grant["tokens"] as? [String: String])

        let identity = SessionIdentity(subject: "fixture|account-one", generation: UUID())
        let credentials = SessionCredentials(
            accessToken: tokens["accessToken"] ?? "",
            refreshToken: tokens["refreshToken"],
            idToken: tokens["idToken"],
            expiresAt: Date()
        )
        let store = InMemorySessionStore(failsOnSave: true)
        let repository = DefaultSessionRepository(
            gateway: FakeBrowserAuthGateway(result: AuthorizationResult(
                subject: identity.subject,
                credentials: credentials,
                profile: .unavailable
            )),
            store: store
        )

        await #expect(throws: SessionError.storageFailed) {
            _ = try await repository.signIn()
        }
        #expect(store.savedSession == nil)
        #expect(await repository.restoreSession() == nil)
    }

    @Test func testSignOutFailureKeepsTheActiveSession() async throws {
        let logout = try SharedScenario.load("auth0-logout.json")
        let failure = try logout.caseNamed("logoutFailure")
        #expect((failure["expected"] as? [String: Any])?["domain"] as? String == "session-retained")

        let session = Session(
            identity: SessionIdentity(subject: "fixture|account-one", generation: UUID()),
            credentials: SessionCredentials(
                accessToken: "fixture-access-account-one",
                refreshToken: nil,
                idToken: nil,
                expiresAt: Date()
            ),
            profile: AccountProfile(name: "Test Account", email: nil)
        )
        let store = InMemorySessionStore(session: session)
        let repository = DefaultSessionRepository(
            gateway: FakeBrowserAuthGateway(clearError: BrowserAuthError.failed),
            store: store
        )
        _ = await repository.restoreSession()

        await #expect(throws: SessionError.signOutFailed) {
            try await repository.signOut(session.identity)
        }
        #expect(store.savedSession == session)
    }

    @Test func testSignOutRemovesTheStoredSessionAfterHostedLogout() async throws {
        let logout = try SharedScenario.load("auth0-logout.json")
        let success = try logout.caseNamed("logoutSuccess")
        #expect((success["expected"] as? [String: Any])?["domain"] as? String == "local-session-cleared")

        let session = Session(
            identity: SessionIdentity(subject: "fixture|account-one", generation: UUID()),
            credentials: SessionCredentials(
                accessToken: "fixture-access-account-one",
                refreshToken: nil,
                idToken: nil,
                expiresAt: Date()
            ),
            profile: .unavailable
        )
        let store = InMemorySessionStore(session: session)
        let repository = DefaultSessionRepository(gateway: FakeBrowserAuthGateway(), store: store)
        _ = await repository.restoreSession()

        try await repository.signOut(session.identity)

        #expect(store.savedSession == nil)
        #expect(await repository.restoreSession() == nil)
    }

    @Test func testKeychainSessionStoreRoundTripsTheCompleteSession() throws {
        let service = "NotesTakingAppiOSTests.session-\(UUID().uuidString)"
        let store = KeychainSessionStore(service: service)
        defer { try? store.delete() }
        let session = Session(
            identity: SessionIdentity(subject: "fixture|account-six", generation: UUID()),
            credentials: SessionCredentials(
                accessToken: "fixture-access-account-six",
                refreshToken: "fixture-refresh-account-six",
                idToken: "fixture-id-account-six",
                expiresAt: Date(timeIntervalSince1970: 1_800_000_000)
            ),
            profile: AccountProfile(name: "Second Account", email: "account.two@example.test")
        )

        try store.save(session)
        #expect(try store.load() == session)

        try store.delete()
        #expect(try store.load() == nil)
    }
}
