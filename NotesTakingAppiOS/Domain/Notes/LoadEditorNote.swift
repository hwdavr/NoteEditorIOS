struct LoadEditorNote: Sendable {
    private let repository: any EditorNoteRepository
    private let identity: SessionIdentity

    init(repository: any EditorNoteRepository, identity: SessionIdentity) {
        self.repository = repository
        self.identity = identity
    }

    func callAsFunction(id: String) async throws -> EditorNote {
        try await repository.load(id: id, for: identity)
    }
}
