import Foundation

enum CollectionKind: CaseIterable, Sendable {
    case allNotes
    case favorites
    case archive
}

/// One read-only entry of a collection. A `nil` name renders the untitled label.
struct CollectionItem: Equatable, Sendable, Identifiable {
    enum Kind: Equatable, Sendable {
        case note(preview: String?)
        case folder
    }

    let id: String
    let kind: Kind
    let name: String?
}

/// The three collections of one account, each most recently updated first.
struct NoteCollections: Equatable, Sendable {
    var allNotes: [CollectionItem] = []
    var favorites: [CollectionItem] = []
    var archive: [CollectionItem] = []

    func items(_ kind: CollectionKind) -> [CollectionItem] {
        switch kind {
        case .allNotes: allNotes
        case .favorites: favorites
        case .archive: archive
        }
    }
}

protocol CollectionsRepository: Sendable {
    /// Loads the collections of the given session. A rejected request is renewed and replayed at most once.
    func loadCollections(for identity: SessionIdentity) async throws -> NoteCollections
}
