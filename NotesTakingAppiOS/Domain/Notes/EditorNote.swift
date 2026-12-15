/// Raw remote content is preserved without interpreting its format.
struct EditorNote: Equatable, Sendable {
    enum Access: Equatable, Sendable {
        case full
        case readOnly
    }

    let id: String
    let title: String?
    let rawContent: String?
    let access: Access
    /// The current API has no trusted content-format discriminator.
    let isReadOnly: Bool
}

enum EditorNoteError: Error, Equatable, Sendable {
    case sessionEnded
    case sessionChanged
    case unavailable
    case notFound
}

protocol EditorNoteRepository: Sendable {
    func load(id: String, for identity: SessionIdentity) async throws -> EditorNote
}
