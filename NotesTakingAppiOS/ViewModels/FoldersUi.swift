import Foundation

enum CollectionsState: Equatable {
    case loading
    case loaded(NoteCollections)
    case failed
}

/// One visible row of the My Notes tree or of the search results, in display order.
struct TreeRowUi: Equatable, Identifiable {
    let id: String
    let name: String?
    let isFolder: Bool
    let depth: Int
    let expanded: Bool
    /// Shows the chevron; in the results a folder with nothing under it has none.
    let expandable: Bool
    /// Enables a folder's add button.
    let canAdd: Bool

    init(
        id: String,
        name: String?,
        isFolder: Bool,
        depth: Int,
        expanded: Bool,
        expandable: Bool? = nil,
        canAdd: Bool = true
    ) {
        self.id = id
        self.name = name
        self.isFolder = isFolder
        self.depth = depth
        self.expanded = expanded
        self.expandable = expandable ?? isFolder
        self.canAdd = canAdd
    }
}

/// The match trees of a search: the account's own items and the items shared with it.
struct FoldersSearchUi: Equatable {
    let ownedRows: [TreeRowUi]
    let sharedRows: [TreeRowUi]

    var isEmpty: Bool { ownedRows.isEmpty && sharedRows.isEmpty }
}

/// The bottom sheet over the Folders tab. `parentId` is `nil` for the top level (My Notes).
enum FoldersSheetUi: Equatable {
    case add(parentId: String?, parentName: String?)
    case name(NameSheet)

    struct NameSheet: Equatable {
        let isFolder: Bool
        let parentId: String?
        let parentName: String?
        var name = ""
        var creating = false
        var failed = false

        var canCreate: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !creating }
    }
}

extension FoldersSheetUi: Identifiable {
    /// One identity for every step, so moving from Add to the name step keeps the same presented sheet.
    var id: String { "folders-sheet" }
}

/// Depth-first rows of the folders that are expanded; siblings keep the order of the list.
func visibleRows(tree: [TreeItem], expanded: Set<String>) -> [TreeRowUi] {
    let children = Dictionary(grouping: tree, by: \.parentId)
    var rows: [TreeRowUi] = []
    func walk(_ parentId: String?, _ depth: Int) {
        for item in children[parentId] ?? [] {
            let open = item.isFolder && expanded.contains(item.id)
            rows.append(TreeRowUi(id: item.id, name: item.name, isFolder: item.isFolder, depth: depth, expanded: open))
            if open { walk(item.id, depth + 1) }
        }
    }
    walk(nil, 0)
    return rows
}

extension TreeRowUi {
    /// Result rows of a search; a folder offers its children only when it has some.
    static func results(_ matches: [TreeMatch], canAdd: Bool) -> [TreeRowUi] {
        matches.map {
            TreeRowUi(
                id: $0.item.id,
                name: $0.item.name,
                isFolder: $0.item.isFolder,
                depth: $0.depth,
                expanded: $0.item.isFolder && $0.expanded,
                expandable: $0.item.isFolder && $0.hasChildren,
                canAdd: canAdd
            )
        }
    }
}

extension FoldersViewModel {
    /// The item behind a row's more button, for the shared item actions sheet; `nil` until the tree is loaded.
    func targetFor(_ id: String) -> ItemTarget? {
        guard case .loaded(let collections) = state else { return nil }
        return (collections.tree + collections.shared).first { $0.id == id }.map {
            ItemTarget(
                id: $0.id,
                isFolder: $0.isFolder,
                name: $0.name,
                version: $0.version,
                isFavorite: $0.isFavorite,
                parentId: $0.parentId,
                description: $0.description,
                editable: $0.editable
            )
        }
    }
}
