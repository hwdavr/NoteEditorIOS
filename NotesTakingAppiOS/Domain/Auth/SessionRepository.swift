import Foundation

enum SessionError: Error, Equatable, Sendable {
    /// Tenant domain, client id or callback scheme is absent or malformed.
    case notConfigured
    /// The hosted flow or its callback did not produce a valid session.
    case authorizationFailed
    /// The complete session could not be written to or removed from secure storage.
    case storageFailed
    /// Another hosted attempt is already pending.
    case attemptInProgress
    /// Browser-session logout did not complete; the active session is unchanged.
    case signOutFailed
    /// The requested session is no longer the current one.
    case sessionChanged
}

protocol SessionRepository: Sendable {
    /// Resolves the stored session once at launch. Returns `nil` when none exists or it is unreadable.
    func restoreSession() async -> ActiveAccount?

    /// Runs the hosted sign-in. Returns `nil` when the user dismissed the browser.
    func signIn() async throws -> ActiveAccount?

    /// Ends the hosted browser session, then removes the stored session. The session is kept on any failure.
    func signOut(_ identity: SessionIdentity) async throws
}
