import Foundation
import Observation

enum CollectionsState: Equatable {
    case loading
    case loaded(NoteCollections)
    case failed
}

/// One visible row of the My Notes tree, in display order.
struct TreeRowUi: Equatable, Identifiable {
    let id: String
    let name: String?
    let isFolder: Bool
    let depth: Int
    let expanded: Bool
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

/// Folders tab state for one signed-in session. Collections are loaded each time the tab is shown and discarded
/// when it is left; a new session gets a new model.
@MainActor
@Observable
final class FoldersViewModel {
    private(set) var state: CollectionsState = .loading
    /// The collection whose list is shown; `nil` shows the tiles.
    private(set) var openCollection: CollectionKind?
    /// Visible My Notes rows; empty until the items are loaded.
    private(set) var treeRows: [TreeRowUi] = []
    private(set) var sheet: FoldersSheetUi?

    @ObservationIgnored private let identity: SessionIdentity
    @ObservationIgnored private let repository: CollectionsRepository
    @ObservationIgnored private let onSessionEnded: (SessionIdentity) -> Void
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var requestID = 0
    @ObservationIgnored private var visible = false
    @ObservationIgnored private var expanded: Set<String> = []
    @ObservationIgnored private var createTask: Task<Void, Never>?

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
        startLoad()
    }

    func hidden() {
        visible = false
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

    /// Folders expand and collapse; notes and unknown ids do nothing.
    func toggle(_ id: String) {
        guard tree.contains(where: { $0.id == id && $0.isFolder }) else { return }
        if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
        publishTree()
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
        sheet = .name(.init(isFolder: isFolder, parentId: parentId, parentName: parentName))
    }

    func changeName(_ name: String) {
        guard case .name(var current) = sheet, !current.creating else { return }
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
        createTask = Task { [repository, identity] in
            let outcome: Result<Void, NoteTitleError>
            do {
                try await repository.createItem(
                    isFolder: target.isFolder,
                    parentId: target.parentId,
                    name: name,
                    sortKey: sortKey,
                    for: identity
                )
                outcome = .success(())
            } catch let error as NoteTitleError {
                outcome = .failure(error)
            } catch {
                outcome = .failure(.unavailable)
            }
            self.finishCreate(outcome, parentId: target.parentId, request: request)
        }
    }

    /// The item behind a row's more button, for the shared item actions sheet; `nil` until the tree is loaded.
    func targetFor(_ id: String) -> ItemTarget? {
        tree.first { $0.id == id }.map {
            ItemTarget(
                id: $0.id,
                isFolder: $0.isFolder,
                name: $0.name,
                version: $0.version,
                isFavorite: $0.isFavorite,
                parentId: $0.parentId,
                description: $0.description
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

    private func publishTree() {
        treeRows = visibleRows(tree: tree, expanded: expanded)
    }

    private func finishCreate(_ outcome: Result<Void, NoteTitleError>, parentId: String?, request: Int) {
        guard request == requestID, !Task.isCancelled else { return }
        switch outcome {
        case .success:
            if let parentId { expanded.insert(parentId) }
            startLoad(keepExpanded: true)
        case .failure(.unavailable):
            if case .name(var current) = sheet, current.creating {
                current.creating = false
                current.failed = true
                sheet = .name(current)
            }
        case .failure(.sessionChanged):
            break
        case .failure(.sessionEnded):
            onSessionEnded(identity)
        }
    }

    private func reset(keepExpanded: Bool = false) {
        loadTask?.cancel()
        createTask?.cancel()
        requestID += 1
        openCollection = nil
        treeRows = []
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
            state = .loaded(collections)
            publishTree()
        case .failure(.sessionChanged):
            // The owner replaces this model for the new session.
            break
        case .failure(.sessionEnded):
            onSessionEnded(identity)
        case .failure(.unavailable):
            state = .failed
        }
    }
}
