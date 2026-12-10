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
    /// Owned, active items of My Notes, siblings in `sortKey` order.
    var tree: [TreeItem] = []

    func items(_ kind: CollectionKind) -> [CollectionItem] {
        switch kind {
        case .allNotes: allNotes
        case .favorites: favorites
        case .archive: archive
        }
    }
}

/// One owned, active item of the My Notes tree. A `nil` name renders the untitled label.
struct TreeItem: Equatable, Sendable, Identifiable {
    let id: String
    let isFolder: Bool
    let name: String?
    let parentId: String?
    let sortKey: String
    /// Item version this device last synced; every change sends it. `nil` when the server did not return one.
    var version: Int64?
    var isFavorite = false
    /// The folder description (a folder's item content); empty for a note.
    var description = ""
}

/// Fractional-index keys for appending an item at the end of its siblings.
enum SortKeys {
    static let first = "a0"

    /// The largest sibling key with "0" appended sorts after every sibling.
    static func after(_ siblings: [String]) -> String {
        guard let largest = siblings.max() else { return first }
        return largest + "0"
    }
}

protocol CollectionsRepository: Sendable {
    /// Loads the collections of the given session. A rejected request is renewed and replayed at most once.
    func loadCollections(for identity: SessionIdentity) async throws -> NoteCollections

    /// Creates an empty folder or note under `parentId` (`nil` is the top level). A rejected request is renewed and
    /// replayed at most once; any other failure throws and keeps the session.
    func createItem(
        isFolder: Bool,
        parentId: String?,
        name: String,
        sortKey: String,
        for identity: SessionIdentity
    ) async throws
}
