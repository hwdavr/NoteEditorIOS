struct EditorDraftUseCase: Sendable {
    private let repository: any EditorDraftRepository
    private let identity: SessionIdentity

    init(repository: any EditorDraftRepository, identity: SessionIdentity) {
        self.repository = repository
        self.identity = identity
    }

    func list() async throws -> [EditorDraftEntry] {
        try await repository.list(for: identity)
    }

    func load(id: String) async throws -> EditorDraft? {
        try await repository.load(id: id, for: identity)
    }

    func persist(_ draft: EditorDraft, id: String) async throws {
        try await repository.persist(draft, id: id, for: identity)
    }

    func discard(id: String, generation: UInt64) async throws -> Bool {
        try await repository.discard(id: id, generation: generation, for: identity)
    }

    func archiveConflictDraft(id: String) async throws {
        try await repository.archiveConflictDraft(id: id, for: identity)
    }
}
