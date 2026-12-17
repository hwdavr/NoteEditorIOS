import Foundation

struct EditorDraft: Equatable, Sendable {
    let title: String
    let body: String
    let generation: UInt64
    var sync: DraftSync?
}

struct EditorDraftEntry: Equatable, Sendable {
    let id: String
    let draft: EditorDraft
}

enum EditorDraftError: Error, Equatable, Sendable {
    case sessionChanged
    case invalidIdentity
    case keyUnavailable
    case corrupted
    case storageFailure
    case staleGeneration
}

protocol EditorDraftRepository: Sendable {
    func list(for identity: SessionIdentity) async throws -> [EditorDraftEntry]
    func load(id: String, for identity: SessionIdentity) async throws -> EditorDraft?
    func persist(_ draft: EditorDraft, id: String, for identity: SessionIdentity) async throws
    func discard(id: String, generation: UInt64, for identity: SessionIdentity) async throws -> Bool
    /// Moves the draft's kept conflict text to the account's local history in one write; history is never removed.
    func archiveConflictDraft(id: String, for identity: SessionIdentity) async throws
}
