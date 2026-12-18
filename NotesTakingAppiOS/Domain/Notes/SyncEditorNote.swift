import Foundation

/// Creates or saves one snapshot, and reconciles a create or a replayed save whose outcome was unknown.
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

    /// A first send goes straight out. A replay follows an exchange whose outcome is unknown, so a save is first
    /// compared with the stored note: equal text is acknowledged, the same version is resent, anything else conflicts.
    func callAsFunction(
        id: String, _ snapshot: NoteSnapshot, expectedVersion: Int64?, replay: Bool = false
    ) async throws -> NoteSaveOutcome {
        guard let expectedVersion else {
            let outcome = try await repository.create(id: id, snapshot, for: identity)
            guard outcome == .conflict else { return outcome }
            return try await reconciled(id: id, snapshot) ?? .conflict
        }
        if replay {
            let stored = try await load(id: id)
            if let saved = Self.saved(stored, snapshot) { return saved }
            guard stored.version == expectedVersion else { return .conflict }
        }
        return try await repository.save(id: id, snapshot, expectedVersion: expectedVersion, for: identity)
    }

    private func reconciled(id: String, _ snapshot: NoteSnapshot) async throws -> NoteSaveOutcome? {
        Self.saved(try await load(id: id), snapshot)
    }

    private static func saved(_ stored: EditorNote, _ snapshot: NoteSnapshot) -> NoteSaveOutcome? {
        guard stored.title == snapshot.title, stored.rawContent == snapshot.content,
              let version = stored.version else { return nil }
        return .saved(SavedNote(version: version))
    }
}
