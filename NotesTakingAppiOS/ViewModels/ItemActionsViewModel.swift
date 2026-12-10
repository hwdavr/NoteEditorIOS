import Foundation
import Observation

/// The item an actions sheet or the Move to screen acts on. A read-only note, or one without a version, cannot change.
struct ItemTarget: Equatable, Sendable {
    let id: String
    let isFolder: Bool
    let name: String?
    let version: Int64?
    let isFavorite: Bool
    let parentId: String?
    var description = ""
    var editable = true

    var canChange: Bool { editable && version != nil }
}

enum EditField: Equatable, Sendable {
    case rename
    case description
}

/// The action whose request is in flight; its row shows progress and every other row is dimmed.
enum BusyAction: Equatable, Sendable {
    case favorite
    case archive
}

struct EditSheetState: Equatable, Sendable {
    let target: ItemTarget
    let field: EditField
    var value: String
    var saving = false
    var failed = false

    /// Rename needs a changed, nonblank name; a description only needs to differ (empty clears it).
    var canSave: Bool {
        guard !saving else { return false }
        switch field {
        case .rename:
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return !trimmed.isEmpty && trimmed != target.name
        case .description:
            return value != target.description
        }
    }
}

enum ItemSheetUi: Equatable, Sendable {
    case actions(ItemTarget, busy: BusyAction?)
    case edit(EditSheetState)
}

/// One row of the Move to tree. `parentId` is what the server receives; `nil` is My Notes.
struct DestinationUi: Equatable, Sendable, Identifiable {
    let parentId: String?
    let name: String?
    let depth: Int
    let root: Bool
    /// The item's current location: shown, not selectable.
    let current: Bool

    var id: String { parentId ?? "root" }
}

struct MoveUi: Equatable, Sendable {
    let target: ItemTarget
    var destinations: [DestinationUi] = []
    var loading = true
    var loadFailed = false
    var hasSelection = false
    var selectedParentId: String?
    var moving = false
    var failed = false

    var canMove: Bool { hasSelection && !moving && !loading }
}

/// Owns the item actions sheet, its rename and description fields, the Move to screen and the failure dialog of one
/// signed-in session, for both the Home and Folders tabs. A merged change is reported through `onChanged`.
@MainActor
@Observable
final class ItemActionsViewModel {
    private(set) var sheet: ItemSheetUi?
    private(set) var move: MoveUi?
    private(set) var errorDialog = false

    /// Called after a merged change with the folder the Folders tree should open (a move target), or `nil`.
    @ObservationIgnored var onChanged: (String?) -> Void = { _ in }

    @ObservationIgnored private let identity: SessionIdentity
    @ObservationIgnored private let changer: ItemChanging
    @ObservationIgnored private let collections: CollectionsRepository
    @ObservationIgnored private let onSessionEnded: (SessionIdentity) -> Void
    @ObservationIgnored private var task: Task<Void, Never>?

    init(
        identity: SessionIdentity,
        changer: ItemChanging,
        collections: CollectionsRepository,
        onSessionEnded: @escaping (SessionIdentity) -> Void
    ) {
        self.identity = identity
        self.changer = changer
        self.collections = collections
        self.onSessionEnded = onSessionEnded
    }

    /// Nothing opens while another sheet, the picker or the dialog is active.
    func open(_ target: ItemTarget) {
        guard sheet == nil, move == nil, !errorDialog else { return }
        sheet = .actions(target, busy: nil)
    }

    /// Scrim and drag dismiss a sheet, except while its request is in flight.
    func dismiss() {
        switch sheet {
        case .actions(_, .some)?: return
        case .edit(let edit)? where edit.saving: return
        default: sheet = nil
        }
    }

    func dismissError() {
        errorDialog = false
    }

    func toggleFavorite() {
        guard let target = actionableTarget else { return }
        run(target, busy: .favorite, change: .favorite(!target.isFavorite))
    }

    func archive() {
        guard let target = actionableTarget else { return }
        run(target, busy: .archive, change: .archive)
    }

    func startRename() {
        guard let target = actionableTarget else { return }
        sheet = .edit(.init(target: target, field: .rename, value: target.name ?? ""))
    }

    func startDescription() {
        guard let target = actionableTarget, target.isFolder else { return }
        sheet = .edit(.init(target: target, field: .description, value: target.description))
    }

    func changeValue(_ value: String) {
        // A multi-line field hands back its unchanged text when it is re-enabled; that is not an edit.
        guard case .edit(var edit) = sheet, !edit.saving, value != edit.value else { return }
        edit.value = value
        edit.failed = false
        sheet = .edit(edit)
    }

    /// The same call serves Save and Retry.
    func save() {
        guard case .edit(var edit) = sheet, edit.canSave, let version = edit.target.version else { return }
        let change: ItemChange = switch edit.field {
        case .rename: .rename(edit.value.trimmingCharacters(in: .whitespacesAndNewlines))
        case .description: .description(edit.value)
        }
        edit.saving = true
        edit.failed = false
        sheet = .edit(edit)
        send(change, to: edit.target, version: version) { applied in
            if applied {
                self.sheet = nil
                self.onChanged(nil)
            } else {
                edit.saving = false
                edit.failed = true
                self.sheet = .edit(edit)
            }
        }
    }

    /// Replaces the actions sheet by the full-screen picker and loads the destinations.
    func openMove() {
        guard let target = actionableTarget else { return }
        sheet = nil
        move = MoveUi(target: target)
        loadDestinations(for: target)
    }

    func retryDestinations() {
        guard var current = move, current.loadFailed else { return }
        current.loading = true
        current.loadFailed = false
        move = current
        loadDestinations(for: current.target)
    }

    func select(_ parentId: String?) {
        guard var current = move, !current.moving, !current.loading,
              let destination = current.destinations.first(where: { $0.parentId == parentId }),
              !destination.current else { return }
        current.hasSelection = true
        current.selectedParentId = parentId
        current.failed = false
        move = current
    }

    /// The same call serves Move and Retry.
    func confirmMove() {
        guard var current = move, current.canMove, let version = current.target.version else { return }
        let parentId = current.selectedParentId
        current.moving = true
        current.failed = false
        move = current
        send(.move(parentId: parentId), to: current.target, version: version) { applied in
            if applied {
                self.move = nil
                self.onChanged(parentId)
            } else {
                current.moving = false
                current.failed = true
                self.move = current
            }
        }
    }

    /// Back leaves the picker unchanged, except while its request is in flight.
    func closeMove() {
        guard let current = move, !current.moving else { return }
        task?.cancel()
        move = nil
    }

    private var actionableTarget: ItemTarget? {
        guard case .actions(let target, nil) = sheet, target.canChange else { return nil }
        return target
    }

    /// Favorite and Archive: the sheet stays open with progress; a merge closes it, a failure shows the dialog.
    private func run(_ target: ItemTarget, busy: BusyAction, change: ItemChange) {
        guard let version = target.version else { return }
        sheet = .actions(target, busy: busy)
        send(change, to: target, version: version) { applied in
            self.sheet = nil
            if applied {
                self.onChanged(nil)
            } else {
                self.errorDialog = true
            }
        }
    }

    private func send(
        _ change: ItemChange,
        to target: ItemTarget,
        version: Int64,
        finish: @escaping (Bool) -> Void
    ) {
        task?.cancel()
        task = Task { [changer, identity] in
            let outcome: Result<Bool, NoteTitleError>
            do {
                outcome = .success(try await changer.apply(change, itemID: target.id, version: version, for: identity))
            } catch let error as NoteTitleError {
                outcome = .failure(error)
            } catch {
                outcome = .failure(.unavailable)
            }
            guard !Task.isCancelled else { return }
            switch outcome {
            case .success(let applied): finish(applied)
            case .failure(.unavailable): finish(false)
            case .failure(.sessionChanged): break
            case .failure(.sessionEnded): onSessionEnded(identity)
            }
        }
    }

    private func loadDestinations(for target: ItemTarget) {
        task?.cancel()
        task = Task { [collections, identity] in
            let outcome: Result<NoteCollections, NoteTitleError>
            do {
                outcome = .success(try await collections.loadCollections(for: identity))
            } catch let error as NoteTitleError {
                outcome = .failure(error)
            } catch {
                outcome = .failure(.unavailable)
            }
            guard !Task.isCancelled, var current = move else { return }
            switch outcome {
            case .success(let loaded):
                current.destinations = Self.destinations(tree: loaded.tree, target: target)
                current.loading = false
                current.loadFailed = false
                move = current
            case .failure(.unavailable):
                current.loading = false
                current.loadFailed = true
                move = current
            case .failure(.sessionChanged):
                break
            case .failure(.sessionEnded):
                onSessionEnded(identity)
            }
        }
    }

    /// My Notes, then the owned folders depth first. The item's own subtree is dropped; its current parent is marked.
    static func destinations(tree: [TreeItem], target: ItemTarget) -> [DestinationUi] {
        let children = Dictionary(grouping: tree.filter(\.isFolder), by: \.parentId)
        var rows = [DestinationUi(parentId: nil, name: nil, depth: 0, root: true, current: target.parentId == nil)]
        func walk(_ parentId: String?, _ depth: Int) {
            for folder in children[parentId] ?? [] where folder.id != target.id {
                rows.append(DestinationUi(
                    parentId: folder.id,
                    name: folder.name,
                    depth: depth,
                    root: false,
                    current: folder.id == target.parentId
                ))
                walk(folder.id, depth + 1)
            }
        }
        walk(nil, 0)
        return rows
    }
}
