import Observation

/// Account values shown in Settings. Both values are display-ready; neither is ever blank.
struct AccountDisplayModel: Equatable {
    let name: String?
    let email: String?

    init(name: String?, email: String?) {
        self.name = name
        self.email = email
    }

    init(_ account: ActiveAccount) {
        self.init(name: account.profile.name, email: account.profile.email)
    }
}

enum SignInStatus: Equatable {
    case ready
    case pending
    case failed
    /// The rejected session was cleared; the user must sign in again.
    case expired
}

enum SignOutStatus: Equatable {
    case idle
    case pending
    case failed
}

enum AuthPhase: Equatable {
    case restoring
    case signedOut(SignInStatus)
    case signedIn(AccountDisplayModel)
}

@MainActor
@Observable
final class AuthViewModel {
    private(set) var phase: AuthPhase = .restoring
    private(set) var signOutStatus: SignOutStatus = .idle

    @ObservationIgnored private let repository: SessionRepository
    @ObservationIgnored private var activeAccount: ActiveAccount?
    @ObservationIgnored private var restoreStarted = false

    init(repository: SessionRepository) {
        self.repository = repository
    }

    func restore() async {
        guard !restoreStarted else { return }
        restoreStarted = true
        apply(await repository.restoreSession())
    }

    /// Identity of the current session, for session-scoped screen state.
    var activeIdentity: SessionIdentity? { activeAccount?.identity }

    /// A protected request proved `identity` can no longer be used. Ignored when another session is current.
    func sessionEnded(_ identity: SessionIdentity) {
        guard activeAccount?.identity == identity else { return }
        activeAccount = nil
        signOutStatus = .idle
        phase = .signedOut(.expired)
    }

    func signIn() async {
        guard case .signedOut(let status) = phase, status != .pending else { return }
        phase = .signedOut(.pending)
        do {
            if let account = try await repository.signIn() {
                apply(account)
            } else {
                phase = .signedOut(.ready)
            }
        } catch {
            phase = .signedOut(.failed)
        }
    }

    func signOut() async {
        guard let account = activeAccount, signOutStatus != .pending else { return }
        signOutStatus = .pending
        do {
            try await repository.signOut(account.identity)
            guard activeAccount?.identity == account.identity else { return }
            activeAccount = nil
            signOutStatus = .idle
            phase = .signedOut(.ready)
        } catch {
            guard activeAccount?.identity == account.identity else { return }
            signOutStatus = .failed
        }
    }

    private func apply(_ account: ActiveAccount?) {
        activeAccount = account
        signOutStatus = .idle
        phase = account.map { .signedIn(AccountDisplayModel($0)) } ?? .signedOut(.ready)
    }
}
