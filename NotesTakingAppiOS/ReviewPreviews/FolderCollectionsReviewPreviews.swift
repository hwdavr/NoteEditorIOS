#if DEBUG
import SwiftUI

/// The values of the approved folder-collections design frames.
private enum CollectionsFixture {
    static let hongKong = note(
        "hong-kong", "Hong Kong Itinerary",
        "Day 1: arrive at HKG, check in at Central, evening walk along the Victoria Harbour promenade."
    )
    static let packing = note(
        "packing", "Packing List",
        "Passport, chargers, travel adapter, light rain jacket and comfortable walking shoes."
    )
    static let meeting = note(
        "meeting", "Meeting Notes",
        "Agreed the release scope. Follow up with design on the empty states before Friday."
    )
    static let untitled = note("untitled", nil, "Call the clinic about the appointment next week.")
    static let draft = note(
        "draft", "Draft ideas",
        "A weekly review template that collects unfinished tasks from every project."
    )
    static let travel = CollectionItem(id: "travel", kind: .folder, name: "Travel Plans")
    static let oldProjects = CollectionItem(id: "old", kind: .folder, name: "Old Projects")

    static func note(_ id: String, _ name: String?, _ preview: String) -> CollectionItem {
        CollectionItem(id: id, kind: .note(preview: preview), name: name)
    }

    static let ready = NoteCollections(
        allNotes: [hongKong, packing, meeting, untitled] + (0..<8).map { note("more-\($0)", "More", "More") },
        favorites: [travel, hongKong, meeting],
        archive: [oldProjects, draft]
    )
    /// The All Notes list frame shows four rows; the tiles frame counts twelve.
    static let allNotesList = NoteCollections(allNotes: [hongKong, packing, meeting, untitled])
}

private struct CollectionsReviewRepository: CollectionsRepository {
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

private struct CollectionsReviewTitles: NoteTitleRepository {
    func loadTitles(for identity: SessionIdentity) async throws -> [NoteTitle] { [] }
}

private struct CollectionsReviewArchiver: NoteArchiving {
    func archive(_ note: NoteTitle, for identity: SessionIdentity) async throws -> NoteArchiveOutcome { .failed }
}

/// The models behind the production tab shell, with a deterministic repository.
@MainActor
private struct CollectionsReviewScene {
    let tabs = TabSelectionViewModel()
    let home: HomeViewModel
    let folders: FoldersViewModel
    let account = AccountDisplayModel(name: "Alex Morgan", email: "alex.morgan@example.com")

    init(_ outcome: CollectionsReviewRepository.Outcome, open kind: CollectionKind? = nil) {
        let identity = SessionIdentity(subject: "review", generation: UUID())
        let folders = FoldersViewModel(
            identity: identity,
            repository: CollectionsReviewRepository(outcome: outcome),
            onSessionEnded: { _ in }
        )
        if let kind {
            folders.shown()
            Task { @MainActor in
                while folders.state == .loading { await Task.yield() }
                folders.open(kind)
            }
        }
        tabs.selectTab(.folders)
        home = HomeViewModel(
            identity: identity,
            repository: CollectionsReviewTitles(),
            archiver: CollectionsReviewArchiver(),
            onSessionEnded: { _ in }
        )
        self.folders = folders
    }
}

#Preview("folders-collections-ready") {
    let scene = CollectionsReviewScene(.loaded(CollectionsFixture.ready))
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
#Preview("folders-collections-loading") {
    let scene = CollectionsReviewScene(.loading)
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
#Preview("folders-collections-failed") {
    let scene = CollectionsReviewScene(.failure)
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
#Preview("collection-all-notes") {
    let scene = CollectionsReviewScene(.loaded(CollectionsFixture.allNotesList), open: .allNotes)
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
#Preview("collection-favorites") {
    let scene = CollectionsReviewScene(.loaded(CollectionsFixture.ready), open: .favorites)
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
#Preview("collection-archive") {
    let scene = CollectionsReviewScene(.loaded(CollectionsFixture.ready), open: .archive)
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
#Preview("collection-favorites-empty") {
    let scene = CollectionsReviewScene(.loaded(NoteCollections()), open: .favorites)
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
