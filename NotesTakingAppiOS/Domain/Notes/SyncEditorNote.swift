import Foundation

/// Creates or saves one snapshot, and reconciles a create whose note already differs.
struct SyncEditorNote: Sendable {
    private let repository: any NoteSyncRepository
    private let load: LoadEditorNote
    private let identity: SessionIdentity

    init(repository: any NoteSyncRepository, load: LoadEditorNote, identity: SessionIdentity) {
        self.repository = repository
        self.load = load
        self.identity = identity
    }

    /// The service refuses a blank name and no default is approved, so such a draft stays local and pending.
    static func canSend(title: String) -> Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func callAsFunction(id: String, _ snapshot: NoteSnapshot, expectedVersion: Int64?) async throws -> NoteSaveOutcome {
        if let expectedVersion {
            return try await repository.save(
                id: id, snapshot, expectedVersion: expectedVersion, for: identity
            )
        }
        let outcome = try await repository.create(id: id, snapshot, for: identity)
        guard outcome == .conflict else { return outcome }
        let stored = try await load(id: id)
        guard stored.title == snapshot.title, stored.rawContent == snapshot.content,
              let version = stored.version else { return .conflict }
        return .saved(SavedNote(version: version))
    }
}
