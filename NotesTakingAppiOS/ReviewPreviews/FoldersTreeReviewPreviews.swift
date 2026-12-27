#if DEBUG
import SwiftUI

/// The values of the approved folders-tree-sheets design frames.
private enum TreeFixture {
    static func dto(_ id: String, _ type: String, _ name: String, parent: String?, key: String) -> NoteItemDTO {
        var item = NoteItemDTO(
            id: id,
            type: type,
            name: name,
            parentId: parent,
            updatedAt: "2026-01-01T00:00:00Z",
            deletedAt: nil
        )
        item.sortKey = key
        return item
    }

    static let items = [
        dto("personal", "folder", "Personal", parent: nil, key: "a0"),
        dto("travel", "folder", "Travel Plans", parent: "personal", key: "a0"),
        dto("hong-kong", "note", "Hong Kong Itinerary", parent: "personal", key: "a1"),
        dto("health", "folder", "Health & Fitness", parent: "personal", key: "a2"),
        dto("work", "folder", "Work", parent: nil, key: "a1"),
        dto("ideas", "folder", "Ideas", parent: nil, key: "a2")
    ]

    /// Tiles show the counts of the design frames; the tree is the real mapping of `items`.
    static var ready: NoteCollections {
        var collections = DefaultCollectionsRepository.map(items)
        applyReviewTileCounts(to: &collections)
        return collections
    }

    static var empty: NoteCollections {
        var collections = ready
        collections.tree = []
        return collections
    }
}

private enum TreeReviewAction {
    case expandPersonal
    case addSheet
    case nameFolder
    case nameNote
    case createFolder

    @MainActor
    func apply(to folders: FoldersViewModel) {
        folders.toggle("personal")
        switch self {
        case .expandPersonal:
            break
        case .addSheet:
            folders.openAdd(parentId: "personal")
        case .nameFolder:
            folders.openAdd(parentId: "personal")
            folders.chooseKind(isFolder: true)
            folders.changeName("Projects")
        case .nameNote:
            folders.openAdd(parentId: "personal")
            folders.chooseKind(isFolder: false)
            folders.changeName("Packing list")
        case .createFolder:
            folders.openAdd(parentId: "personal")
            folders.chooseKind(isFolder: true)
            folders.changeName("Projects")
            folders.create()
        }
    }
}

@MainActor
private func treeReviewScene(
    _ outcome: CollectionsReviewRepository.Outcome,
    action: TreeReviewAction
) -> FoldersReviewScene {
    FoldersReviewScene(
        outcome,
        showFoldersOnAppear: true,
        afterFoldersLoad: { action.apply(to: $0) }
    )
}

@MainActor
@ViewBuilder
private func treeReviewPreview(
    _ outcome: CollectionsReviewRepository.Outcome,
    action: TreeReviewAction? = nil
) -> some View {
    if let action {
        treeReviewScene(outcome, action: action).content
    } else {
        FoldersReviewScene(outcome, showFoldersOnAppear: true).content
    }
}

/// The states this file draws, by UI_contract State ID, for its previews and the layout tests.
@MainActor private func foldersTreeReviewStates() -> ReviewStateTable {
    [
        "folders-tree-ready": { AnyView(treeReviewPreview(.loaded(TreeFixture.ready), action: .expandPersonal)) },
        "folders-tree-loading": { AnyView(treeReviewPreview(.loading)) },
        "folders-tree-failed": { AnyView(treeReviewPreview(.failure)) },
        "folders-tree-empty": { AnyView(treeReviewPreview(.loaded(TreeFixture.empty), action: .expandPersonal)) },
        "folders-add-sheet": { AnyView(treeReviewPreview(.loaded(TreeFixture.ready), action: .addSheet)) },
        "folders-add-name-folder": { AnyView(treeReviewPreview(.loaded(TreeFixture.ready), action: .nameFolder)) },
        "folders-add-name-note": { AnyView(treeReviewPreview(.loaded(TreeFixture.ready), action: .nameNote)) },
        "folders-add-name-failed": { AnyView(treeReviewPreview(.loaded(TreeFixture.ready), action: .createFolder)) }
    ]
}

@MainActor func foldersTreeReviewState(_ id: String) -> AnyView? { foldersTreeReviewStates()[id]?() }

#Preview("folders-tree-ready") { foldersTreeReviewState("folders-tree-ready") }
#Preview("folders-ready-dark") { foldersTreeReviewState("folders-tree-ready").preferredColorScheme(.dark) }
#Preview("folders-tree-loading") { foldersTreeReviewState("folders-tree-loading") }
#Preview("folders-loading-dark") { foldersTreeReviewState("folders-tree-loading").preferredColorScheme(.dark) }
#Preview("folders-tree-failed") { foldersTreeReviewState("folders-tree-failed") }
#Preview("folders-error-dark") { foldersTreeReviewState("folders-tree-failed").preferredColorScheme(.dark) }
#Preview("folders-tree-empty") { foldersTreeReviewState("folders-tree-empty") }
#Preview("folders-empty-dark") { foldersTreeReviewState("folders-tree-empty").preferredColorScheme(.dark) }
#Preview("folders-add-sheet") { foldersTreeReviewState("folders-add-sheet") }
#Preview("add-sheet-dark") { foldersTreeReviewState("folders-add-sheet").preferredColorScheme(.dark) }
#Preview("folders-add-name-folder") { foldersTreeReviewState("folders-add-name-folder") }
#Preview("folders-add-name-note") { foldersTreeReviewState("folders-add-name-note") }
#Preview("add-name-dark") { foldersTreeReviewState("folders-add-name-note").preferredColorScheme(.dark) }
#Preview("folders-add-name-failed") { foldersTreeReviewState("folders-add-name-failed") }
#endif
