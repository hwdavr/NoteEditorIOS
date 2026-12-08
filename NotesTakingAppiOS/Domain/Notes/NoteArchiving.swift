import Foundation

/// Result of one Archive request. `failed` covers a `conflict` answer, an HTTP error and a missing response: in each
/// case the note stays on this device unchanged.
enum NoteArchiveOutcome: Equatable, Sendable {
    case archived(noteID: String)
    case failed
}

protocol NoteArchiving: Sendable {
    /// Sends one soft-delete request for `note` in the session `identity`. Each rejected request is renewed and
    /// replayed at most once, the same as the Home title load.
    func archive(_ note: NoteTitle, for identity: SessionIdentity) async throws -> NoteArchiveOutcome
}
