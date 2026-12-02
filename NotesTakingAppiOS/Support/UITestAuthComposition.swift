import Foundation

/// Launch-argument composition of the sign-in boundary for XCUITest. Active only when `-UITesting` is passed; without
/// it `AppServices.live` never reads these arguments, so a production launch cannot reach the fake gateway or seed a
/// session. Values come from the shared JSON scenarios, which the UI tests read and pass as arguments:
///
/// - `-UITestResetSession`: remove any stored UI-test session before the app resolves it.
/// - `-UITestInitialSession <json>`: store one session before the app resolves it (`StubSession` shape).
/// - `-UITestHostedLogin <success|cancelled|failed|pending>` with `-UITestHostedGrant <json>` for `success`.
/// - `-UITestHostedLogout <success|failed|pending>`.
/// - `-UITestStorageFailure save`: the session store rejects writes (storage failure after a granted sign-in).
///
/// The UI-test session lives in its own Keychain service so it never touches a real user session.
struct UITestAuthConfiguration {
    static let resetArgument = "-UITestResetSession"
    static let initialSessionArgument = "-UITestInitialSession"
    static let hostedLoginArgument = "-UITestHostedLogin"
    static let hostedGrantArgument = "-UITestHostedGrant"
    static let hostedLogoutArgument = "-UITestHostedLogout"
    static let storageFailureArgument = "-UITestStorageFailure"

    enum HostedOutcome: String {
        case success, cancelled, failed, pending
    }

    enum LogoutOutcome: String {
        case success, failed, pending
    }

    /// Token and profile values of one fixture account.
    struct StubSession: Decodable {
        let subject: String
        let accessToken: String
        let refreshToken: String?
        let idToken: String?
        let name: String?
        let email: String?

        var authorization: AuthorizationResult {
            AuthorizationResult(
                subject: subject,
                credentials: SessionCredentials(
                    accessToken: accessToken,
                    refreshToken: refreshToken,
                    idToken: idToken,
                    expiresAt: Date(timeIntervalSinceNow: 3_600)
                ),
                profile: AccountProfile(name: name, email: email)
            )
        }
    }

    let resetSession: Bool
    let initialSession: StubSession?
    let hostedLogin: HostedOutcome
    let hostedGrant: StubSession?
    let hostedLogout: LogoutOutcome
    let failStorageWrites: Bool

    /// `nil` when the app was not launched for UI testing.
    init?(arguments: [String]) {
        guard arguments.contains(UITestLaunchConfiguration.uiTestingArgument) else { return nil }
        func value(_ name: String) -> String? {
            guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }
        func session(_ name: String) -> StubSession? {
            value(name).flatMap { $0.data(using: .utf8) }.flatMap { try? JSONDecoder().decode(StubSession.self, from: $0) }
        }
        resetSession = arguments.contains(Self.resetArgument)
        initialSession = session(Self.initialSessionArgument)
        hostedLogin = value(Self.hostedLoginArgument).flatMap(HostedOutcome.init) ?? .failed
        hostedGrant = session(Self.hostedGrantArgument)
        hostedLogout = value(Self.hostedLogoutArgument).flatMap(LogoutOutcome.init) ?? .success
        failStorageWrites = value(Self.storageFailureArgument) == "save"
    }

    func makeGateway() -> BrowserAuthGateway {
        FakeBrowserAuthGateway(login: hostedLogin, grant: hostedGrant, logout: hostedLogout)
    }

    /// Applies reset and seed before the session is resolved, then returns the store the app will use.
    func makeStore(service: String) -> SessionStoring {
        let keychain = KeychainSessionStore(service: service)
        if resetSession || initialSession != nil {
            try? keychain.delete()
        }
        if let seed = initialSession {
            let result = seed.authorization
            let session = Session(
                identity: SessionIdentity(subject: result.subject, generation: UUID()),
                credentials: result.credentials,
                profile: result.profile
            )
            try? keychain.save(session)
        }
        return failStorageWrites ? WriteRejectingSessionStore(base: keychain) : keychain
    }
}

/// Stands in for the hosted Auth0 browser. The repository, view models and screens above it are production code.
struct FakeBrowserAuthGateway: BrowserAuthGateway {
    let login: UITestAuthConfiguration.HostedOutcome
    let grant: UITestAuthConfiguration.StubSession?
    let logout: UITestAuthConfiguration.LogoutOutcome

    func authorize() async throws -> AuthorizationResult {
        switch login {
        case .success:
            guard let grant else { throw BrowserAuthError.failed }
            return grant.authorization
        case .cancelled: throw BrowserAuthError.cancelled
        case .failed: throw BrowserAuthError.failed
        case .pending:
            try await Task.sleep(for: .seconds(3_600))
            throw BrowserAuthError.failed
        }
    }

    func clearBrowserSession() async throws {
        switch logout {
        case .success: return
        case .failed: throw BrowserAuthError.failed
        case .pending:
            try await Task.sleep(for: .seconds(3_600))
            throw BrowserAuthError.failed
        }
    }
}

/// Reads and deletes pass through; saving fails, which exercises the storage-failure-after-grant path.
struct WriteRejectingSessionStore: SessionStoring {
    let base: SessionStoring

    func load() throws -> Session? { try base.load() }
    func save(_ session: Session) throws { throw SessionStoreError.keychain(errSecIO) }
    func delete() throws { try base.delete() }
}
