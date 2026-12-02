import Foundation
import Testing
@testable import NotesTakingAppiOS

/// Scripted repository double at the session boundary. `signInGate`, when set, holds the hosted attempt open until
/// the gate yields so overlapping requests can be observed while it is pending.
final class ScriptedSessionRepository: SessionRepository, @unchecked Sendable {
    private let lock = NSLock()
    private var restored: ActiveAccount?
    private var signInOutcome: Result<ActiveAccount?, Error> = .success(nil)
    private var signOutError: Error?
    private var gate: AsyncStream<Void>?
    private var signInCount = 0
    private var signOutCount = 0

    var signInCalls: Int { lock.withLock { signInCount } }
    var signOutCalls: Int { lock.withLock { signOutCount } }

    func setRestored(_ account: ActiveAccount?) { lock.withLock { restored = account } }
    func setSignIn(_ outcome: Result<ActiveAccount?, Error>) { lock.withLock { signInOutcome = outcome } }
    func setSignOutError(_ error: Error?) { lock.withLock { signOutError = error } }
    func setSignInGate(_ gate: AsyncStream<Void>?) { lock.withLock { self.gate = gate } }

    func restoreSession() async -> ActiveAccount? { lock.withLock { restored } }

    func signIn() async throws -> ActiveAccount? {
        let (outcome, gate): (Result<ActiveAccount?, Error>, AsyncStream<Void>?) = lock.withLock {
            signInCount += 1
            return (signInOutcome, self.gate)
        }
        if let gate {
            var iterator = gate.makeAsyncIterator()
            _ = await iterator.next()
        }
        return try outcome.get()
    }

    func signOut(_ identity: SessionIdentity) async throws {
        let error: Error? = lock.withLock {
            signOutCount += 1
            return signOutError
        }
        if let error { throw error }
    }
}

@MainActor
struct AuthViewModelTests {
    private let account = ActiveAccount(
        identity: SessionIdentity(subject: "auth0|fixture-user-010", generation: UUID()),
        profile: AccountProfile(name: "Test User", email: "test.user@example.invalid")
    )

    @Test func testRestoreWithoutASavedSessionShowsOnboarding() async {
        let repository = ScriptedSessionRepository()
        let model = AuthViewModel(repository: repository)
        #expect(model.phase == .restoring)

        await model.restore()

        #expect(model.phase == .signedOut(.ready))
    }

    @Test func testRestoreWithASavedSessionShowsTheAccountProfile() async {
        let repository = ScriptedSessionRepository()
        repository.setRestored(account)
        let model = AuthViewModel(repository: repository)

        await model.restore()

        #expect(model.phase == .signedIn(AccountDisplayModel(account)))
    }

    @Test func testRestoreRunsOnlyOnce() async {
        let repository = ScriptedSessionRepository()
        let model = AuthViewModel(repository: repository)

        await model.restore()
        await model.restore()

        #expect(model.phase == .signedOut(.ready))
    }

    @Test func testSignInSuccessShowsTheTabsWithTheAccountProfile() async {
        let repository = ScriptedSessionRepository()
        repository.setSignIn(.success(account))
        let model = AuthViewModel(repository: repository)
        await model.restore()

        await model.signIn()

        #expect(model.phase == .signedIn(AccountDisplayModel(account)))
        #expect(repository.signInCalls == 1)
    }

    @Test func testSignInDismissedReturnsToOnboardingReady() async {
        let repository = ScriptedSessionRepository()
        repository.setSignIn(.success(nil))
        let model = AuthViewModel(repository: repository)
        await model.restore()

        await model.signIn()

        #expect(model.phase == .signedOut(.ready))
    }

    @Test func testSignInFailureShowsRecoverableOnboardingError() async {
        let repository = ScriptedSessionRepository()
        repository.setSignIn(.failure(SessionError.authorizationFailed))
        let model = AuthViewModel(repository: repository)
        await model.restore()

        await model.signIn()

        #expect(model.phase == .signedOut(.failed))
    }

    @Test func testOverlappingSignInIsIgnoredWhileAttemptIsPending() async {
        let repository = ScriptedSessionRepository()
        repository.setSignIn(.success(account))
        let (gate, release) = AsyncStream<Void>.makeStream()
        repository.setSignInGate(gate)
        let model = AuthViewModel(repository: repository)
        await model.restore()

        let first = Task { await model.signIn() }
        while repository.signInCalls == 0 { await Task.yield() }
        #expect(model.phase == .signedOut(.pending))

        await model.signIn()
        #expect(repository.signInCalls == 1)

        release.yield(())
        release.finish()
        await first.value
        #expect(model.phase == .signedIn(AccountDisplayModel(account)))
    }

    @Test func testSignInIsIgnoredWhenAnAccountIsAlreadySignedIn() async {
        let repository = ScriptedSessionRepository()
        repository.setRestored(account)
        let model = AuthViewModel(repository: repository)
        await model.restore()

        await model.signIn()

        #expect(repository.signInCalls == 0)
        #expect(model.phase == .signedIn(AccountDisplayModel(account)))
    }

    @Test func testSignOutReturnsToOnboardingAndClearsTheAccount() async {
        let repository = ScriptedSessionRepository()
        repository.setRestored(account)
        let model = AuthViewModel(repository: repository)
        await model.restore()

        await model.signOut()

        #expect(repository.signOutCalls == 1)
        #expect(model.phase == .signedOut(.ready))
        #expect(model.signOutStatus == .idle)
    }

    @Test func testSignOutFailureKeepsTheAccountAndAllowsRetry() async {
        let repository = ScriptedSessionRepository()
        repository.setRestored(account)
        repository.setSignOutError(SessionError.signOutFailed)
        let model = AuthViewModel(repository: repository)
        await model.restore()

        await model.signOut()

        #expect(model.phase == .signedIn(AccountDisplayModel(account)))
        #expect(model.signOutStatus == .failed)

        repository.setSignOutError(nil)
        await model.signOut()
        #expect(model.phase == .signedOut(.ready))
    }

    @Test func testSignOutWithoutAnActiveAccountDoesNothing() async {
        let repository = ScriptedSessionRepository()
        let model = AuthViewModel(repository: repository)
        await model.restore()

        await model.signOut()

        #expect(repository.signOutCalls == 0)
        #expect(model.phase == .signedOut(.ready))
    }

    @Test func testAccountDisplayModelKeepsOnlyDisplayValues() {
        let model = AccountDisplayModel(ActiveAccount(
            identity: account.identity,
            profile: AccountProfile(name: "  Test User  ", email: nil)
        ))
        #expect(model.name == "Test User")
        #expect(model.email == nil)
    }
}
