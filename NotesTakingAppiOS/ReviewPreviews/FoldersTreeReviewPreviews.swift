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

#Preview("folders-tree-ready") { treeReviewPreview(.loaded(TreeFixture.ready), action: .expandPersonal) }
#Preview("folders-tree-loading") { treeReviewPreview(.loading) }
#Preview("folders-tree-failed") { treeReviewPreview(.failure) }
#Preview("folders-tree-empty") { treeReviewPreview(.loaded(TreeFixture.empty), action: .expandPersonal) }
#Preview("folders-add-sheet") { treeReviewPreview(.loaded(TreeFixture.ready), action: .addSheet) }
#Preview("folders-add-name-folder") { treeReviewPreview(.loaded(TreeFixture.ready), action: .nameFolder) }
#Preview("folders-add-name-note") { treeReviewPreview(.loaded(TreeFixture.ready), action: .nameNote) }
#Preview("folders-add-name-failed") { treeReviewPreview(.loaded(TreeFixture.ready), action: .createFolder) }
#endif
