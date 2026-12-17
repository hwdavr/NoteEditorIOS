/// The title and content exactly as one create or save request carries them.
struct NoteSnapshot: Codable, Equatable, Sendable {
    let title: String
    let content: String
}

/// Editor text of a draft that lost a conflict, kept so the user can copy from it.
struct DraftText: Codable, Equatable, Sendable {
    let title: String
    let body: String
}

/// What a local draft is based on and what has been sent for it, stored with the draft.
struct DraftSync: Codable, Equatable, Sendable {
    /// `nil` while the note has not been created on the service.
    var version: Int64?
    var title = ""
    var content = ""
    /// Sent without a confirmed outcome; it is replayed unchanged before anything newer is sent.
    var sent: NoteSnapshot?
    var conflict = false
    var kept: DraftText?
}

struct SavedNote: Equatable, Sendable {
    let version: Int64
}

enum NoteSaveOutcome: Equatable, Sendable {
    case saved(SavedNote)
    case conflict
}

protocol NoteSyncRepository: Sendable {
    /// Retry-safe for the same `id` and snapshot.
    func create(id: String, _ snapshot: NoteSnapshot, for identity: SessionIdentity) async throws -> NoteSaveOutcome
    /// Writes only while the note is still at `expectedVersion`, or already holds the snapshot.
    func save(
        id: String, _ snapshot: NoteSnapshot, expectedVersion: Int64, for identity: SessionIdentity
    ) async throws -> NoteSaveOutcome
}
