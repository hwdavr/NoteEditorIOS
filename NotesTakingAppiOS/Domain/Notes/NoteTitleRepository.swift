import Foundation

enum NoteTitleError: Error, Equatable, Sendable {
    /// The session was rejected for good (renewal impossible or the retry was refused) and has been cleared.
    case sessionEnded
    /// The requested session is no longer the current one; the result must be dropped.
    case sessionChanged
    /// A temporary failure (network, server, throttling, renewal or storage); the session is kept.
    case unavailable
}

protocol NoteTitleRepository: Sendable {
    /// Loads the note titles of the given session. Each rejected request is renewed and replayed at most once.
    func loadTitles(for identity: SessionIdentity) async throws -> [NoteTitle]
    func loadHome(for identity: SessionIdentity) async throws -> HomePreview
}

extension NoteTitleRepository {
    func loadHome(for identity: SessionIdentity) async throws -> HomePreview {
        HomePreview(folders: [], titles: try await loadTitles(for: identity))
    }
}
