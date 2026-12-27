#if DEBUG
import Foundation

// The repositories behind the note editor previews.

/// The one local draft of a preview, or a store that cannot read or write.
struct EditorReviewDrafts: EditorDraftRepository {
    enum Mode: Sendable { case ready, loadFails, writeFails }

    var mode = Mode.ready
    var draft: EditorDraft?

    func list(for identity: SessionIdentity) async throws -> [EditorDraftEntry] { [] }

    func load(id: String, for identity: SessionIdentity) async throws -> EditorDraft? {
        if mode == .loadFails { throw EditorDraftError.storageFailure }
        return draft
    }

    func persist(_ draft: EditorDraft, id: String, for identity: SessionIdentity) async throws {
        if mode == .writeFails { throw EditorDraftError.storageFailure }
    }

    func discard(id: String, generation: UInt64, for identity: SessionIdentity) async throws -> Bool { true }

    func archiveConflictDraft(id: String, for identity: SessionIdentity) async throws {}
}

/// The latest saved version of a conflicted note; `nil` fails to load.
struct EditorReviewNotes: EditorNoteRepository {
    let latest: EditorNote?
    var failure = EditorNoteError.unavailable

    func load(id: String, for identity: SessionIdentity) async throws -> EditorNote {
        guard let latest else { throw failure }
        return latest
    }
}

/// Every save fails.
struct EditorReviewSync: NoteSyncRepository {
    func create(id: String, _ snapshot: NoteSnapshot, for identity: SessionIdentity) async throws -> NoteSaveOutcome {
        throw EditorNoteError.unavailable
    }

    func save(
        id: String, _ snapshot: NoteSnapshot, expectedVersion: Int64, for identity: SessionIdentity
    ) async throws -> NoteSaveOutcome {
        throw EditorNoteError.unavailable
    }
}
#endif
