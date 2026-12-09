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
        collections.allNotes = (0..<12).map { CollectionItem(id: "n\($0)", kind: .note(preview: nil), name: "N") }
        collections.favorites = (0..<3).map { CollectionItem(id: "f\($0)", kind: .folder, name: "F") }
        collections.archive = (0..<2).map { CollectionItem(id: "a\($0)", kind: .folder, name: "A") }
        return collections
    }

    static var empty: NoteCollections {
        var collections = ready
        collections.tree = []
        return collections
    }
}

private struct TreeReviewRepository: CollectionsRepository {
    enum Outcome: Sendable {
        case loading
        case failure
        case loaded(NoteCollections)
    }

    let outcome: Outcome

    func loadCollections(for identity: SessionIdentity) async throws -> NoteCollections {
        switch outcome {
        case .loading:
            try await Task.sleep(for: .seconds(3_600))
            return NoteCollections()
        case .failure:
            throw NoteTitleError.unavailable
        case .loaded(let collections):
            return collections
        }
    }

    func createItem(
        isFolder: Bool,
        parentId: String?,
        name: String,
        sortKey: String,
        for identity: SessionIdentity
    ) async throws {
        throw NoteTitleError.unavailable
    }
}

private struct TreeReviewTitles: NoteTitleRepository {
    func loadTitles(for identity: SessionIdentity) async throws -> [NoteTitle] { [] }
}

private struct TreeReviewArchiver: NoteArchiving {
    func archive(_ note: NoteTitle, for identity: SessionIdentity) async throws -> NoteArchiveOutcome { .failed }
}

/// The production tab shell over a deterministic repository, driven to a state through the model's own methods.
@MainActor
private struct TreeReviewScene {
    let tabs = TabSelectionViewModel()
    let home: HomeViewModel
    let folders: FoldersViewModel
    let account = AccountDisplayModel(name: "Alex Morgan", email: "alex.morgan@example.com")

    init(_ outcome: TreeReviewRepository.Outcome, drive: (@MainActor (FoldersViewModel) -> Void)? = nil) {
        let identity = SessionIdentity(subject: "review", generation: UUID())
        let folders = FoldersViewModel(
            identity: identity,
            repository: TreeReviewRepository(outcome: outcome),
            onSessionEnded: { _ in }
        )
        folders.shown()
        if let drive {
            Task { @MainActor in
                while folders.state == .loading { await Task.yield() }
                folders.toggle("personal")
                drive(folders)
            }
        }
        tabs.selectTab(.folders)
        home = HomeViewModel(
            identity: identity,
            repository: TreeReviewTitles(),
            archiver: TreeReviewArchiver(),
            onSessionEnded: { _ in }
        )
        self.folders = folders
    }
}

#Preview("folders-tree-ready") {
    let scene = TreeReviewScene(.loaded(TreeFixture.ready), drive: { _ in })
    MainTabsScreen(
        model: scene.tabs,
        homeModel: scene.home,
        foldersModel: scene.folders,
        account: scene.account,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
}
#Preview("folders-tree-loading") {
    let scene = TreeReviewScene(.loading)
    MainTabsScreen(
        model: scene.tabs,
        homeModel: scene.home,
        foldersModel: scene.folders,
        account: scene.account,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
}
#Preview("folders-tree-failed") {
    let scene = TreeReviewScene(.failure)
    MainTabsScreen(
        model: scene.tabs,
        homeModel: scene.home,
        foldersModel: scene.folders,
        account: scene.account,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
}
#Preview("folders-tree-empty") {
    let scene = TreeReviewScene(.loaded(TreeFixture.empty), drive: { _ in })
    MainTabsScreen(
        model: scene.tabs,
        homeModel: scene.home,
        foldersModel: scene.folders,
        account: scene.account,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
}
#Preview("folders-add-sheet") {
    let scene = TreeReviewScene(.loaded(TreeFixture.ready), drive: { $0.openAdd(parentId: "personal") })
    MainTabsScreen(
        model: scene.tabs,
        homeModel: scene.home,
        foldersModel: scene.folders,
        account: scene.account,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
}
#Preview("folders-add-name-folder") {
    let scene = TreeReviewScene(.loaded(TreeFixture.ready), drive: {
        $0.openAdd(parentId: "personal")
        $0.chooseKind(isFolder: true)
        $0.changeName("Projects")
    })
    MainTabsScreen(
        model: scene.tabs,
        homeModel: scene.home,
        foldersModel: scene.folders,
        account: scene.account,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
}
#Preview("folders-add-name-note") {
    let scene = TreeReviewScene(.loaded(TreeFixture.ready), drive: {
        $0.openAdd(parentId: "personal")
        $0.chooseKind(isFolder: false)
        $0.changeName("Packing list")
    })
    MainTabsScreen(
        model: scene.tabs,
        homeModel: scene.home,
        foldersModel: scene.folders,
        account: scene.account,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
}
#Preview("folders-add-name-failed") {
    let scene = TreeReviewScene(.loaded(TreeFixture.ready), drive: {
        $0.openAdd(parentId: "personal")
        $0.chooseKind(isFolder: true)
        $0.changeName("Projects")
        $0.create()
    })
    MainTabsScreen(
        model: scene.tabs,
        homeModel: scene.home,
        foldersModel: scene.folders,
        account: scene.account,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
}
#Preview("folders-folder-actions") {
    let scene = TreeReviewScene(.loaded(TreeFixture.ready), drive: { $0.openActions("personal") })
    MainTabsScreen(
        model: scene.tabs,
        homeModel: scene.home,
        foldersModel: scene.folders,
        account: scene.account,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
}
#Preview("folders-note-actions") {
    let scene = TreeReviewScene(.loaded(TreeFixture.ready), drive: { $0.openActions("hong-kong") })
    MainTabsScreen(
        model: scene.tabs,
        homeModel: scene.home,
        foldersModel: scene.folders,
        account: scene.account,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
}
#endif
