import Foundation
import Observation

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

/// Folders tab state for one signed-in session. Collections are loaded each time the tab is shown; they and the
/// search query are discarded when it is left. A new session gets a new model.
@MainActor
@Observable
final class FoldersViewModel {
    private(set) var state: CollectionsState = .loading
    /// The collection whose list is shown; `nil` shows the tiles.
    private(set) var openCollection: CollectionKind?
    /// Visible My Notes rows; empty until the items are loaded.
    private(set) var treeRows: [TreeRowUi] = []
    /// Shared notes appear independently of their parent folders in the overview.
    private(set) var sharedRows: [TreeRowUi] = []
    private(set) var sheet: FoldersSheetUi?
    /// Held in memory only: the query is never saved, logged or sent.
    private(set) var searchQuery = ""
    /// The results; non-nil only when the items are loaded and the query is not blank.
    private(set) var search: FoldersSearchUi?
    /// A query of spaces only is no search.
    var isSearching: Bool { !SearchQuery(searchQuery).isBlank }

    /// Called with the id of a note this tab just created, to open it in the editor.
    @ObservationIgnored var onNoteCreated: (String) -> Void = { _ in }
    /// The editor covers the tab; what was open and typed is kept for the return.
    @ObservationIgnored private var returning = false
    /// Kept for Retry of the same note, so a create with an unknown outcome is not repeated as a second note.
    @ObservationIgnored private var pendingNoteID: String?
    @ObservationIgnored private let identity: SessionIdentity
    @ObservationIgnored private let repository: CollectionsRepository
    @ObservationIgnored private let onSessionEnded: (SessionIdentity) -> Void
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var requestID = 0
    @ObservationIgnored private var visible = false
    @ObservationIgnored private var expanded: Set<String> = []
    @ObservationIgnored private var createTask: Task<Void, Never>?
    @ObservationIgnored private var query = SearchQuery("")
    /// Result folders the user closed; the tree's expanded folders are not touched by a search.
    @ObservationIgnored private var searchCollapsed: Set<String> = []
    @ObservationIgnored private var ownedSearch = TreeSearch()
    @ObservationIgnored private var sharedSearch = TreeSearch()

    init(
        identity: SessionIdentity,
        repository: CollectionsRepository,
        onSessionEnded: @escaping (SessionIdentity) -> Void
    ) {
        self.identity = identity
        self.repository = repository
        self.onSessionEnded = onSessionEnded
    }

    func shown() {
        guard !visible else { return }
        visible = true
        guard returning else { return startLoad() }
        returning = false
        let collection = openCollection
        startLoad(keepExpanded: true)
        openCollection = collection
    }

    func openingNote() {
        if visible { returning = true }
    }

    func hidden() {
        visible = false
        guard !returning else { return }
        clearSearch()
        reset()
    }

    func retry() {
        guard state == .failed else { return }
        startLoad()
    }

    /// A collection opens only once its items are loaded.
    func open(_ kind: CollectionKind) {
        guard case .loaded = state else { return }
        openCollection = kind
    }

    func close() {
        openCollection = nil
    }

    /// Narrows the tree as the user types; the query is kept while loading or failed.
    func updateSearchQuery(_ text: String) {
        // The text field can write the same text back; that must not reopen closed result folders.
        guard text != searchQuery else { return }
        searchQuery = text
        query = SearchQuery(text)
        searchCollapsed = []
        publishRows()
    }

    /// Folders expand and collapse; notes and unknown ids do nothing. In the results a folder with nothing under it
    /// does nothing either.
    func toggle(_ id: String) {
        if let search {
            guard (search.ownedRows + search.sharedRows).contains(where: { $0.id == id && $0.expandable })
            else { return }
            searchCollapsed.formSymmetricDifference([id])
        } else {
            guard tree.contains(where: { $0.id == id && $0.isFolder }) else { return }
            expanded.formSymmetricDifference([id])
        }
        publishRows()
    }

    /// The add buttons work only on a loaded tree. `nil` is the My Notes heading.
    func openAdd(parentId: String?) {
        guard case .loaded(let collections) = state else { return }
        let parent = parentId.flatMap { id in collections.tree.first { $0.id == id && $0.isFolder } }
        if parentId != nil && parent == nil { return }
        sheet = .add(parentId: parentId, parentName: parent?.name)
    }

    func chooseKind(isFolder: Bool) {
        guard case .add(let parentId, let parentName) = sheet else { return }
        pendingNoteID = nil
        sheet = .name(.init(isFolder: isFolder, parentId: parentId, parentName: parentName))
    }

    func changeName(_ name: String) {
        guard case .name(var current) = sheet, !current.creating else { return }
        // A different name is a different request, so it gets its own id.
        if name != current.name { pendingNoteID = nil }
        current.name = name
        current.failed = false
        sheet = .name(current)
    }

    /// The same call serves Create and Retry. A blank name or a request already in flight does nothing.
    func create() {
        guard case .name(var current) = sheet, current.canCreate else { return }
        let name = current.name.trimmingCharacters(in: .whitespacesAndNewlines)
        current.creating = true
        current.failed = false
        sheet = .name(current)
        let sortKey = SortKeys.after(tree.filter { $0.parentId == current.parentId }.map(\.sortKey))
        let request = requestID
        let target = current
        let noteID = target.isFolder ? nil : pendingNoteID ?? UUID().uuidString
        pendingNoteID = noteID
        createTask = Task { [repository, identity] in
            let outcome: Result<Void, NoteTitleError>
            do {
                if let noteID {
                    try await repository.createNote(
                        id: noteID, parentId: target.parentId, name: name, sortKey: sortKey, for: identity
                    )
                } else {
                    try await repository.createItem(
                        isFolder: true, parentId: target.parentId, name: name, sortKey: sortKey, for: identity
                    )
                }
                outcome = .success(())
            } catch let error as NoteTitleError {
                outcome = .failure(error)
            } catch {
                outcome = .failure(.unavailable)
            }
            self.finishCreate(outcome, parentId: target.parentId, noteID: noteID, request: request)
        }
    }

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

    /// Reloads the shown tab after a merged change; a move also opens the destination folder.
    func refresh(expanding folderId: String?) {
        guard visible else { return }
        if let folderId { expanded.insert(folderId) }
        startLoad(keepExpanded: true)
    }

    func dismissSheet() {
        sheet = nil
    }

    private var tree: [TreeItem] {
        if case .loaded(let collections) = state { return collections.tree }
        return []
    }

    private func publishRows() {
        treeRows = visibleRows(tree: tree, expanded: expanded)
        if case .loaded(let collections) = state {
            sharedRows = collections.shared.filter { !$0.isFolder }.map {
                TreeRowUi(id: $0.id, name: $0.name, isFolder: false, depth: 0, expanded: false, canAdd: false)
            }
        } else {
            sharedRows = []
        }
        guard case .loaded = state, !query.isBlank else {
            search = nil
            return
        }
        // Shared folders cannot be added to until the Shared section is delivered.
        search = FoldersSearchUi(
            ownedRows: resultRows(ownedSearch.rows(query, collapsed: searchCollapsed), canAdd: true),
            sharedRows: resultRows(sharedSearch.rows(query, collapsed: searchCollapsed), canAdd: false)
        )
    }

    private func resultRows(_ matches: [TreeMatch], canAdd: Bool) -> [TreeRowUi] {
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

    private func clearSearch() {
        searchQuery = ""
        query = SearchQuery("")
        searchCollapsed = []
        search = nil
    }

    private func finishCreate(
        _ outcome: Result<Void, NoteTitleError>, parentId: String?, noteID: String?, request: Int
    ) {
        guard request == requestID, !Task.isCancelled else { return }
        switch outcome {
        case .success:
            // The tree shows the new item: the search ends and every folder down to it opens.
            let parents = Dictionary(tree.map { ($0.id, $0.parentId) }) { first, _ in first }
            clearSearch()
            if let parentId { expanded.formUnion(withAncestors(parents, parentId)) }
            startLoad(keepExpanded: true)
            pendingNoteID = nil
            if let noteID { onNoteCreated(noteID) }
        case .failure(.unavailable):
            if case .name(var current) = sheet, current.creating {
                current.creating = false
                current.failed = true
                sheet = .name(current)
            }
        case .failure(.sessionChanged):
            // AC-030: close the sheet and discard the previous session's tree; the owner replaces this model.
            clearSearch()
            reset()
        case .failure(.sessionEnded):
            clearSearch()
            reset()
            onSessionEnded(identity)
        }
    }

    private func reset(keepExpanded: Bool = false) {
        loadTask?.cancel()
        createTask?.cancel()
        requestID += 1
        openCollection = nil
        treeRows = []
        sharedRows = []
        search = nil
        sheet = nil
        if !keepExpanded { expanded = [] }
        state = .loading
    }

    private func startLoad(keepExpanded: Bool = false) {
        reset(keepExpanded: keepExpanded)
        let request = requestID
        loadTask = Task { [repository, identity] in
            let outcome: Result<NoteCollections, NoteTitleError>
            do {
                outcome = .success(try await repository.loadCollections(for: identity))
            } catch let error as NoteTitleError {
                outcome = .failure(error)
            } catch {
                outcome = .failure(.unavailable)
            }
            self.finish(outcome, request: request)
        }
    }

    private func finish(_ outcome: Result<NoteCollections, NoteTitleError>, request: Int) {
        guard request == requestID, !Task.isCancelled else { return }
        switch outcome {
        case .success(let collections):
            ownedSearch = TreeSearch(collections.tree)
            sharedSearch = TreeSearch(collections.shared)
            state = .loaded(collections)
            publishRows()
        case .failure(.sessionChanged):
            // The owner replaces this model for the new session.
            clearSearch()
        case .failure(.sessionEnded):
            clearSearch()
            onSessionEnded(identity)
        case .failure(.unavailable):
            state = .failed
        }
    }
}
