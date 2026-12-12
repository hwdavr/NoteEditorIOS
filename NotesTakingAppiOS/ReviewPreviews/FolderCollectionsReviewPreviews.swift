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

struct CollectionsReviewRepository: CollectionsRepository {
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

struct CollectionsReviewTitles: NoteTitleRepository {
    func loadTitles(for identity: SessionIdentity) async throws -> [NoteTitle] { [] }
}

let reviewPreviewAccount = AccountDisplayModel(name: "Alex Morgan", email: "alex.morgan@example.com")

@MainActor
func reviewTabsContent(
    model: TabSelectionViewModel,
    homeModel: HomeViewModel,
    foldersModel: FoldersViewModel? = nil,
    loadsHomeOnAppear: Bool = true,
    account: AccountDisplayModel = reviewPreviewAccount,
    signOutStatus: SignOutStatus = .idle,
    onSignOut: @escaping () -> Void = {}
) -> some View {
    MainTabsScreen(
        model: model,
        homeModel: homeModel,
        foldersModel: foldersModel,
        loadsHomeOnAppear: loadsHomeOnAppear,
        account: account,
        signOutStatus: signOutStatus,
        onSignOut: onSignOut
    )
    .environment(\.reviewStaticProgress, true)
}

/// Shared tile counts used by tree, search, and sheet review fixtures.
func applyReviewTileCounts(to collections: inout NoteCollections) {
    collections.allNotes = (0..<12).map { CollectionItem(id: "n\($0)", kind: .note(preview: nil), name: "N") }
    collections.favorites = (0..<3).map { CollectionItem(id: "f\($0)", kind: .folder, name: "F") }
    collections.archive = (0..<2).map { CollectionItem(id: "a\($0)", kind: .folder, name: "A") }
}

/// The models behind the production tab shell, with a deterministic repository.
@MainActor
struct FoldersReviewScene {
    let tabs = TabSelectionViewModel()
    let home: HomeViewModel
    let folders: FoldersViewModel
    let account = reviewPreviewAccount

    init(
        _ outcome: CollectionsReviewRepository.Outcome,
        showFoldersOnAppear: Bool = false,
        afterFoldersLoad: (@MainActor (FoldersViewModel) -> Void)? = nil
    ) {
        let identity = SessionIdentity(subject: "review", generation: UUID())
        let folders = FoldersViewModel(
            identity: identity,
            repository: CollectionsReviewRepository(outcome: outcome),
            onSessionEnded: { _ in }
        )
        if showFoldersOnAppear {
            folders.shown()
        }
        if let afterFoldersLoad {
            Task { @MainActor in
                while folders.state == .loading { await Task.yield() }
                afterFoldersLoad(folders)
            }
        }
        tabs.selectTab(.folders)
        home = HomeViewModel(
            identity: identity,
            repository: CollectionsReviewTitles(),
            onSessionEnded: { _ in }
        )
        self.folders = folders
    }
}

extension FoldersReviewScene {
    var content: some View {
        reviewTabsContent(model: tabs, homeModel: home, foldersModel: folders, account: account)
    }
}

private enum CollectionsPreviewState {
    case ready
    case loading
    case failed
    case allNotes
    case favorites
    case archive
    case emptyFavorites
}

@MainActor
private func collectionScene(_ collections: NoteCollections, open kind: CollectionKind) -> FoldersReviewScene {
    FoldersReviewScene(
        .loaded(collections),
        showFoldersOnAppear: true,
        afterFoldersLoad: { $0.open(kind) }
    )
}

@MainActor
private func collectionsReviewPreview(_ state: CollectionsPreviewState) -> some View {
    let scene: FoldersReviewScene
    switch state {
    case .ready:
        scene = FoldersReviewScene(.loaded(CollectionsFixture.ready))
    case .loading:
        scene = FoldersReviewScene(.loading)
    case .failed:
        scene = FoldersReviewScene(.failure)
    case .allNotes:
        scene = collectionScene(CollectionsFixture.allNotesList, open: .allNotes)
    case .favorites:
        scene = collectionScene(CollectionsFixture.ready, open: .favorites)
    case .archive:
        scene = collectionScene(CollectionsFixture.ready, open: .archive)
    case .emptyFavorites:
        scene = collectionScene(NoteCollections(), open: .favorites)
    }
    return scene.content
}

#Preview("folders-collections-ready") { collectionsReviewPreview(.ready) }
#Preview("folders-collections-loading") { collectionsReviewPreview(.loading) }
#Preview("folders-collections-failed") { collectionsReviewPreview(.failed) }
#Preview("collection-all-notes") { collectionsReviewPreview(.allNotes) }
#Preview("collection-favorites") { collectionsReviewPreview(.favorites) }
#Preview("collection-archive") { collectionsReviewPreview(.archive) }
#Preview("collection-favorites-empty") { collectionsReviewPreview(.emptyFavorites) }
#endif
