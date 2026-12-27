#if DEBUG
import SwiftUI

/// The values of the approved sheet-actions design frames (UI_contract.md states UI-1 to UI-15).
enum ReviewTargets {
    static let personal = ItemTarget(
        id: "personal", isFolder: true, name: "Personal", version: 1, isFavorite: false, parentId: nil,
        description: "Family and personal notes."
    )
    static let itinerary = ItemTarget(
        id: "hong-kong", isFolder: false, name: "Hong Kong Itinerary", version: 1, isFavorite: false,
        parentId: "personal"
    )
    static let topLevel = ItemTarget(
        id: "hong-kong", isFolder: false, name: "Hong Kong Itinerary", version: 1, isFavorite: false, parentId: nil
    )
    static let nested = ItemTarget(
        id: "nested", isFolder: false, name: "Nested", version: 1, isFavorite: false, parentId: "plans"
    )

    static let tree: [TreeItem] = [
        folder("personal", "Personal", nil, "a0"),
        folder("travel", "Travel Plans", "personal", "a0"),
        TreeItem(id: "hong-kong", isFolder: false, name: "Hong Kong Itinerary", parentId: "personal", sortKey: "a1"),
        folder("health", "Health & Fitness", "personal", "a2"),
        folder("work", "Work", nil, "a1"),
        folder("ideas", "Ideas", nil, "a2")
    ]

    private static func folder(_ id: String, _ name: String, _ parent: String?, _ key: String) -> TreeItem {
        TreeItem(id: id, isFolder: true, name: name, parentId: parent, sortKey: key)
    }

    static var collections: NoteCollections {
        var collections = NoteCollections(tree: tree)
        applyReviewTileCounts(to: &collections)
        return collections
    }
}

enum ReviewMode: Sendable {
    case ready
    case loading
    case empty
    case failing
    case pending
}

struct SheetReviewCollections: CollectionsRepository {
    /// The picker alone loads slowly or without folders; the tab behind it keeps the ready tree.
    let mode: ReviewMode

    func loadCollections(for identity: SessionIdentity) async throws -> NoteCollections {
        if mode == .loading { try await Task.sleep(for: .seconds(3_600)) }
        if mode == .empty { return NoteCollections() }
        return ReviewTargets.collections
    }

    func createItem(
        isFolder: Bool,
        parentId: String?,
        name: String,
        sortKey: String,
        for identity: SessionIdentity
    ) async throws {}
}

struct SheetReviewChanger: ItemChanging {
    let mode: ReviewMode

    func apply(
        _ change: ItemChange,
        itemID: String,
        version: Int64,
        for identity: SessionIdentity
    ) async throws -> Bool {
        if mode == .pending { try await Task.sleep(for: .seconds(3_600)) }
        return mode != .failing
    }
}

private struct SheetReviewTitles: NoteTitleRepository {
    func loadTitles(for identity: SessionIdentity) async throws -> [NoteTitle] { [] }

    func loadHome(for identity: SessionIdentity) async throws -> HomePreview {
        let folders = [("ideas", "Ideas", 3), ("work", "Work", 1), ("travel", "Travel", 0), ("plans", "Plans", 0)]
            .map { FolderPreview(id: $0.0, name: $0.1, updatedAt: .distantPast, noteCount: $0.2) }
        let note = NoteTitle(
            id: "nested", title: "Nested", body: "Nested body", folderIds: ["plans"], version: 1, editable: true
        )
        return HomePreview(folders: folders, titles: note.map { [$0] } ?? [])
    }
}

@MainActor private func loaded(_ items: ItemActionsViewModel) async {
    while items.move?.loading == true { await Task.yield() }
}

/// The production tab shell over deterministic doubles, driven to a state through the models' own methods.
@MainActor
private struct SheetReviewScene {
    let tabs = TabSelectionViewModel()
    let home: HomeViewModel
    let folders: FoldersViewModel
    let items: ItemActionsViewModel
    let account = AccountDisplayModel(name: "Alex Morgan", email: "alex.morgan@example.com")

    init(_ tab: AppTab, _ mode: ReviewMode, drive: @escaping @MainActor (ItemActionsViewModel) async -> Void) {
        let identity = SessionIdentity(subject: "review", generation: UUID())
        let folders = FoldersViewModel(
            identity: identity,
            repository: SheetReviewCollections(mode: .ready),
            onSessionEnded: { _ in }
        )
        let home = HomeViewModel(identity: identity, repository: SheetReviewTitles(), onSessionEnded: { _ in })
        let items = ItemActionsViewModel(
            identity: identity,
            changer: SheetReviewChanger(mode: mode),
            collections: SheetReviewCollections(mode: mode),
            onSessionEnded: { _ in }
        )
        tabs.selectTab(tab)
        if tab == .folders { folders.shown() } else { home.loadIfNeeded() }
        Task { @MainActor in
            if tab == .folders {
                while folders.state == .loading { await Task.yield() }
                folders.toggle("personal")
            } else {
                while home.state == .loading || home.state == .idle { await Task.yield() }
                home.selectFolder("plans")
            }
            await drive(items)
        }
        self.home = home
        self.folders = folders
        self.items = items
    }
}

private extension MainTabsScreen {
    /// Each preview names the production screen itself, driven by its scene's models.
    @MainActor init(scene: SheetReviewScene) {
        self.init(
            model: scene.tabs,
            homeModel: scene.home,
            foldersModel: scene.folders,
            itemsModel: scene.items,
            account: scene.account,
            signOutStatus: .idle,
            onSignOut: {}
        )
    }
}

/// The states this file draws, by UI_contract State ID, for its previews and the layout tests.
@MainActor private func sheetActionsReviewStates() -> ReviewStateTable {
    sheetActionsReviewStatesPart1().merging(sheetActionsReviewStatesPart2()) { first, _ in first }
}

@MainActor private func sheetActionsReviewStatesPart1() -> ReviewStateTable {
    [
        "folders-folder-actions-enabled": {
            AnyView(
                MainTabsScreen(scene: SheetReviewScene(.folders, .ready) {
                    $0.open(ReviewTargets.personal)
                })
                .environment(\.reviewStaticProgress, true)
            )
        },
        "folders-note-actions-enabled": {
            AnyView(
                MainTabsScreen(scene: SheetReviewScene(.folders, .ready) {
                    $0.open(ReviewTargets.itinerary)
                })
                .environment(\.reviewStaticProgress, true)
            )
        },
        "folders-actions-pending": {
            AnyView(
                MainTabsScreen(scene: SheetReviewScene(.folders, .pending) {
                    $0.open(ReviewTargets.personal)
                    $0.archive()
                })
                .environment(\.reviewStaticProgress, true)
            )
        },
        "folders-rename-sheet": {
            AnyView(
                MainTabsScreen(scene: SheetReviewScene(.folders, .ready) {
                    $0.open(ReviewTargets.personal)
                    $0.startRename()
                })
                .environment(\.reviewStaticProgress, true)
            )
        },
        "folders-rename-failed": {
            AnyView(
                MainTabsScreen(scene: SheetReviewScene(.folders, .failing) {
                    $0.open(ReviewTargets.personal)
                    $0.startRename()
                    $0.changeValue("Personal Trips")
                    $0.save()
                })
                .environment(\.reviewStaticProgress, true)
            )
        },
        "folders-description-sheet": {
            AnyView(
                MainTabsScreen(scene: SheetReviewScene(.folders, .ready) {
                    $0.open(ReviewTargets.personal)
                    $0.startDescription()
                })
                .environment(\.reviewStaticProgress, true)
            )
        },
        "folders-description-failed": {
            AnyView(
                MainTabsScreen(scene: SheetReviewScene(.folders, .failing) {
                    $0.open(ReviewTargets.personal)
                    $0.startDescription()
                    $0.changeValue("Family notes and trip ideas.")
                    $0.save()
                })
                .environment(\.reviewStaticProgress, true)
            )
        },
        "folders-move-picker": {
            AnyView(
                MainTabsScreen(scene: SheetReviewScene(.folders, .ready) {
                    $0.open(ReviewTargets.itinerary)
                    $0.openMove()
                    await loaded($0)
                    $0.select("work")
                })
                .environment(\.reviewStaticProgress, true)
            )
        }
    ]
}

@MainActor private func sheetActionsReviewStatesPart2() -> ReviewStateTable {
    [
        "folders-move-picker-loading": {
            AnyView(
                MainTabsScreen(scene: SheetReviewScene(.folders, .loading) {
                    $0.open(ReviewTargets.itinerary)
                    $0.openMove()
                })
                .environment(\.reviewStaticProgress, true)
            )
        },
        "folders-move-picker-failed": {
            AnyView(
                MainTabsScreen(scene: SheetReviewScene(.folders, .failing) {
                    $0.open(ReviewTargets.itinerary)
                    $0.openMove()
                    await loaded($0)
                    $0.select("work")
                    $0.confirmMove()
                })
                .environment(\.reviewStaticProgress, true)
            )
        },
        "folders-move-picker-empty": {
            AnyView(
                MainTabsScreen(scene: SheetReviewScene(.folders, .empty) {
                    $0.open(ReviewTargets.topLevel)
                    $0.openMove()
                })
                .environment(\.reviewStaticProgress, true)
            )
        },
        "folders-action-error-dialog": {
            AnyView(
                MainTabsScreen(scene: SheetReviewScene(.folders, .failing) {
                    $0.open(ReviewTargets.personal)
                    $0.toggleFavorite()
                })
                .environment(\.reviewStaticProgress, true)
            )
        },
        "home-note-options-enabled": {
            AnyView(
                MainTabsScreen(scene: SheetReviewScene(.home, .ready) {
                    $0.open(ReviewTargets.nested)
                })
                .environment(\.reviewStaticProgress, true)
            )
        },
        "home-rename-sheet": {
            AnyView(
                MainTabsScreen(scene: SheetReviewScene(.home, .ready) {
                    $0.open(ReviewTargets.nested)
                    $0.startRename()
                })
                .environment(\.reviewStaticProgress, true)
            )
        },
        "home-note-options-pending": {
            AnyView(
                MainTabsScreen(scene: SheetReviewScene(.home, .pending) {
                    $0.open(ReviewTargets.nested)
                    $0.archive()
                })
                .environment(\.reviewStaticProgress, true)
            )
        }
    ]
}

@MainActor func sheetActionsReviewState(_ id: String) -> AnyView? { sheetActionsReviewStates()[id]?() }

#Preview("folders-folder-actions-enabled") { sheetActionsReviewState("folders-folder-actions-enabled") }
#Preview("folders-note-actions-enabled") { sheetActionsReviewState("folders-note-actions-enabled") }
#Preview("item-options-dark") { sheetActionsReviewState("folders-note-actions-enabled").preferredColorScheme(.dark) }
#Preview("folders-actions-pending") { sheetActionsReviewState("folders-actions-pending") }
#Preview("folders-rename-sheet") { sheetActionsReviewState("folders-rename-sheet") }
#Preview("rename-dialog-dark") { sheetActionsReviewState("folders-rename-sheet").preferredColorScheme(.dark) }
#Preview("folders-rename-failed") { sheetActionsReviewState("folders-rename-failed") }
#Preview("folders-description-sheet") { sheetActionsReviewState("folders-description-sheet") }
#Preview("description-dialog-dark") { sheetActionsReviewState("folders-description-sheet").preferredColorScheme(.dark) }
#Preview("folders-description-failed") { sheetActionsReviewState("folders-description-failed") }
#Preview("folders-move-picker") { sheetActionsReviewState("folders-move-picker") }
#Preview("move-dark") { sheetActionsReviewState("folders-move-picker").preferredColorScheme(.dark) }
#Preview("folders-move-picker-loading") { sheetActionsReviewState("folders-move-picker-loading") }
#Preview("folders-move-picker-failed") { sheetActionsReviewState("folders-move-picker-failed") }
#Preview("folders-move-picker-empty") { sheetActionsReviewState("folders-move-picker-empty") }
#Preview("folders-action-error-dialog") { sheetActionsReviewState("folders-action-error-dialog") }
#Preview("item-error-dialog-dark") {
    sheetActionsReviewState("folders-action-error-dialog").preferredColorScheme(.dark)
}
#Preview("home-note-options-enabled") { sheetActionsReviewState("home-note-options-enabled") }
#Preview("home-rename-sheet") { sheetActionsReviewState("home-rename-sheet") }
#Preview("home-note-options-pending") { sheetActionsReviewState("home-note-options-pending") }
#endif
