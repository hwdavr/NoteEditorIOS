#if DEBUG
import SwiftUI

/// What a repository answers in one review state.
private enum SearchReviewOutcome: Sendable {
    case loading
    case failure
    case loaded
}

/// The values of the approved Home and Folders search frames.
private enum SearchFixture {
    static let folders = [
        FolderPreview(id: "work", name: "Work", updatedAt: Date(timeIntervalSince1970: 3), noteCount: 2),
        FolderPreview(id: "travel", name: "Travel", updatedAt: Date(timeIntervalSince1970: 2), noteCount: 1),
        FolderPreview(id: "personal", name: "Personal", updatedAt: Date(timeIntervalSince1970: 1), noteCount: 1)
    ]

    static let titles = [
        NoteTitle(id: "synthesis", title: "Project synthesis", body: "Review the project plan.", folderIds: ["work"]),
        NoteTitle(id: "trips", title: "Travel plans", body: "Hotel and flights.", folderIds: ["travel"]),
        NoteTitle(id: "review", title: "Weekly review", body: "Form follows function.", folderIds: ["work"]),
        NoteTitle(id: "recipes", title: "Recipes", body: "Soup and bread.", folderIds: ["personal"])
    ].compactMap { $0 }

    static func dto(
        _ id: String,
        _ type: String,
        _ name: String?,
        parent: String? = nil,
        key: String,
        content: String? = nil,
        isShared: Bool = false
    ) -> NoteItemDTO {
        var item = NoteItemDTO(
            id: id,
            type: type,
            name: name,
            content: content,
            parentId: parent,
            updatedAt: "2026-01-01T00:00:00Z",
            deletedAt: nil
        )
        item.sortKey = key
        item.isShared = isShared
        return item
    }

    static let items = [
        dto("personal", "folder", "Personal", key: "a0"),
        dto("travel", "folder", "Travel Plans", parent: "personal", key: "a0"),
        dto("day-one", "note", "Day 1 plan", parent: "travel", key: "a0"),
        dto("hong-kong", "note", "Hong Kong Itinerary", parent: "personal", key: "a1", content: "Plan the ferry."),
        dto("health", "folder", "Health & Fitness", parent: "personal", key: "a2"),
        dto("work", "folder", "Work", key: "a1"),
        dto("projects", "folder", "Projects", parent: "work", key: "a0"),
        dto("roadmap", "note", "Quarterly roadmap", parent: "projects", key: "a0", content: "The release plan."),
        dto("meals", "folder", "Meal plans", key: "a2"),
        dto("untitled", "note", nil, key: "a3", content: "A plan without a title."),
        dto("release", "note", "Release plan", key: "a0", isShared: true)
    ]

    /// The folders-search-idle design frame shows another tree (Work and Ideas, no Meal plans) than the results frame.
    static let idleItems = items.filter { !["meals", "untitled", "release"].contains($0.id) }
        + [dto("ideas", "folder", "Ideas", key: "a2")]

    /// Tiles show the counts of the design frames; the tree and the shared items are the real mapping of the items.
    static func collections(idleTree: Bool) -> NoteCollections {
        var collections = DefaultCollectionsRepository.map(idleTree ? idleItems : items)
        collections.allNotes = (0..<12).map { CollectionItem(id: "n\($0)", kind: .note(preview: nil), name: "N") }
        collections.favorites = (0..<3).map { CollectionItem(id: "f\($0)", kind: .folder, name: "F") }
        collections.archive = (0..<2).map { CollectionItem(id: "a\($0)", kind: .folder, name: "A") }
        return collections
    }
}

private struct SearchReviewRepository: NoteTitleRepository, CollectionsRepository {
    let outcome: SearchReviewOutcome
    let idleTree: Bool

    private func answer<Value: Sendable>(_ value: Value) async throws -> Value {
        switch outcome {
        case .loading:
            try await Task.sleep(for: .seconds(3_600))
            return value
        case .failure:
            throw NoteTitleError.unavailable
        case .loaded:
            return value
        }
    }

    func loadTitles(for identity: SessionIdentity) async throws -> [NoteTitle] {
        try await answer(SearchFixture.titles)
    }

    func loadHome(for identity: SessionIdentity) async throws -> HomePreview {
        try await answer(HomePreview(folders: SearchFixture.folders, titles: SearchFixture.titles))
    }

    func loadCollections(for identity: SessionIdentity) async throws -> NoteCollections {
        try await answer(SearchFixture.collections(idleTree: idleTree))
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

/// The models of one review state over a deterministic repository. The query is typed through the model's own method,
/// and the Folders idle state opens Personal like the design frame.
@MainActor
private final class SearchReviewModels {
    let tabs = TabSelectionViewModel()
    let home: HomeViewModel
    let folders: FoldersViewModel
    private let tab: AppTab
    private let query: String

    init(_ tab: AppTab, _ outcome: SearchReviewOutcome = .loaded, query: String = "", idleTree: Bool = false) {
        let identity = SessionIdentity(subject: "review", generation: UUID())
        let repository = SearchReviewRepository(outcome: outcome, idleTree: idleTree)
        tabs.selectTab(tab)
        home = HomeViewModel(identity: identity, repository: repository) { _ in }
        folders = FoldersViewModel(identity: identity, repository: repository) { _ in }
        self.tab = tab
        self.query = query
    }

    func apply() async {
        switch tab {
        case .home: home.updateSearchQuery(query)
        default:
            folders.updateSearchQuery(query)
            if query.isEmpty { await openPersonalLikeTheDesign() }
        }
    }

    /// The folders-search-idle design frame shows Personal expanded; the user's own tree starts collapsed, so this
    /// review state opens it once the collections have loaded.
    private func openPersonalLikeTheDesign() async {
        for _ in 0..<100 {
            if case .loaded = folders.state { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        folders.toggle("personal")
    }
}

private let searchReviewAccount = AccountDisplayModel(name: "Alex Morgan", email: "alex.morgan@example.com")

#Preview("home-search-idle") {
    let models = SearchReviewModels(.home)
    MainTabsScreen(
        model: models.tabs,
        homeModel: models.home,
        foldersModel: models.folders,
        account: searchReviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
    .task { await models.apply() }
}

#Preview("home-search-typing") {
    let models = SearchReviewModels(.home, query: "pla")
    MainTabsScreen(
        model: models.tabs,
        homeModel: models.home,
        foldersModel: models.folders,
        account: searchReviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
    .task { await models.apply() }
}

#Preview("home-search-results") {
    let models = SearchReviewModels(.home, query: "plan")
    MainTabsScreen(
        model: models.tabs,
        homeModel: models.home,
        foldersModel: models.folders,
        account: searchReviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
    .task { await models.apply() }
}

#Preview("home-search-no-matches") {
    let models = SearchReviewModels(.home, query: "zebra")
    MainTabsScreen(
        model: models.tabs,
        homeModel: models.home,
        foldersModel: models.folders,
        account: searchReviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
    .task { await models.apply() }
}

#Preview("home-search-loading") {
    let models = SearchReviewModels(.home, .loading, query: "plan")
    MainTabsScreen(
        model: models.tabs,
        homeModel: models.home,
        foldersModel: models.folders,
        account: searchReviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
    .task { await models.apply() }
}

#Preview("home-search-failed") {
    let models = SearchReviewModels(.home, .failure, query: "plan")
    MainTabsScreen(
        model: models.tabs,
        homeModel: models.home,
        foldersModel: models.folders,
        account: searchReviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
    .task { await models.apply() }
}

#Preview("folders-search-idle") {
    let models = SearchReviewModels(.folders, idleTree: true)
    MainTabsScreen(
        model: models.tabs,
        homeModel: models.home,
        foldersModel: models.folders,
        account: searchReviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
    .task { await models.apply() }
}

#Preview("folders-search-results") {
    let models = SearchReviewModels(.folders, query: "plan")
    MainTabsScreen(
        model: models.tabs,
        homeModel: models.home,
        foldersModel: models.folders,
        account: searchReviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
    .task { await models.apply() }
}

#Preview("folders-search-no-matches") {
    let models = SearchReviewModels(.folders, query: "zebra")
    MainTabsScreen(
        model: models.tabs,
        homeModel: models.home,
        foldersModel: models.folders,
        account: searchReviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
    .task { await models.apply() }
}

#Preview("folders-search-loading") {
    let models = SearchReviewModels(.folders, .loading, query: "plan")
    MainTabsScreen(
        model: models.tabs,
        homeModel: models.home,
        foldersModel: models.folders,
        account: searchReviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
    .task { await models.apply() }
}

#Preview("folders-search-failed") {
    let models = SearchReviewModels(.folders, .failure, query: "plan")
    MainTabsScreen(
        model: models.tabs,
        homeModel: models.home,
        foldersModel: models.folders,
        account: searchReviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
    .task { await models.apply() }
}
#endif
