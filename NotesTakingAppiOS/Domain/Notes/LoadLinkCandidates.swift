/// The notes a link can point at: every non-archived note the account can open, shared ones included, except the
/// note that holds the link.
struct LoadLinkCandidates: Sendable {
    private let repository: any NoteTitleRepository
    private let identity: SessionIdentity

    init(repository: any NoteTitleRepository, identity: SessionIdentity) {
        self.repository = repository
        self.identity = identity
    }

    func execute(excluding currentNoteId: String) async throws -> [NoteTitle] {
        try await repository.loadHome(for: identity).titles.filter { $0.id != currentNoteId }
    }
}
