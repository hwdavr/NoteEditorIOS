#if DEBUG
import SwiftUI

private func appTabsReviewModel(_ tab: AppTab) -> TabSelectionViewModel {
    let model = TabSelectionViewModel()
    model.selectTab(tab)
    return model
}

/// Review previews never send an archive request; Archive reports a failure if it is ever reached.
struct ReviewNoteArchiver: NoteArchiving {
    func archive(_ note: NoteTitle, for identity: SessionIdentity) async throws -> NoteArchiveOutcome {
        .failed
    }
}

private struct ReviewNoteTitles: NoteTitleRepository {
    func loadTitles(for identity: SessionIdentity) async throws -> [NoteTitle] {
        ["Weekend ideas", "Project outline", ""]
            .enumerated()
            .compactMap { NoteTitle(id: "review-\($0.offset)", title: $0.element) }
    }
}

@MainActor private func reviewHomeModel() -> HomeViewModel {
    HomeViewModel(
        identity: SessionIdentity(subject: "review", generation: UUID()),
        repository: ReviewNoteTitles(),
        archiver: ReviewNoteArchiver(),
        onSessionEnded: { _ in }
    )
}

private let reviewAccount = AccountDisplayModel(name: "Alex Morgan", email: "alex.morgan@example.com")

#Preview("app-home-selected") {
    MainTabsScreen(
        model: appTabsReviewModel(.home),
        homeModel: reviewHomeModel(),
        account: reviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
}

#Preview("app-folders-selected") {
    MainTabsScreen(
        model: appTabsReviewModel(.folders),
        homeModel: reviewHomeModel(),
        account: reviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
}

#Preview("app-settings-selected") {
    MainTabsScreen(
        model: appTabsReviewModel(.settings),
        homeModel: reviewHomeModel(),
        account: reviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
}

// Deterministic data for the Home conformance captures; the production tab shell and Home screen render each state.
private struct HomeReviewRepository: NoteTitleRepository {
    enum Outcome: Sendable { case loading, populated, emptyFolders, emptyNotes, failure, emptyBody }
    let outcome: Outcome

    func loadTitles(for identity: SessionIdentity) async throws -> [NoteTitle] {
        try await loadHome(for: identity).titles
    }

    func loadHome(for identity: SessionIdentity) async throws -> HomePreview {
        if outcome == .loading {
            try await Task.sleep(for: .seconds(3_600))
        }
        if outcome == .failure { throw NoteTitleError.unavailable }
        let counts = outcome == .emptyNotes ? [0, 0, 0, 0] : [3, 1, 0, 0]
        let folders = ["Ideas", "Work", "Travel", "Personal"].enumerated().map { index, name in
            FolderPreview(
                id: "review-folder-\(index)",
                name: name,
                updatedAt: Date(timeIntervalSince1970: Double(4 - index)),
                noteCount: counts[index]
            )
        }
        let notes: [NoteTitle?] = [
            NoteTitle(
                id: "project",
                title: "Project synthesis",
                body: "Review the project plan and identify the next steps."
            ),
            NoteTitle(
                id: "reading",
                title: "Reading list",
                body: "Form follows function, but thoughtful details make it useful."
            ),
            NoteTitle(id: "shopping", title: "Shopping list", body: "Milk, bread and fresh fruit."),
            NoteTitle(id: "untitled", title: nil, body: "Kyoto architecture and museums to visit.")
        ]
        let titles: [NoteTitle]
        if outcome == .emptyNotes {
            titles = []
        } else if outcome == .emptyBody {
            titles = [NoteTitle(id: "empty-body", title: "Empty body")].compactMap { $0 }
                + notes.dropFirst().compactMap { $0 }
        } else {
            titles = notes.compactMap { $0 }
        }
        return HomePreview(folders: outcome == .emptyFolders ? [] : folders, titles: titles)
    }
}

@MainActor private func homeReviewModel(for outcome: HomeReviewRepository.Outcome) -> HomeViewModel {
    HomeViewModel(
        identity: SessionIdentity(subject: "review", generation: UUID()),
        repository: HomeReviewRepository(outcome: outcome),
        archiver: ReviewNoteArchiver(),
        onSessionEnded: { _ in }
    )
}

#Preview("loading") {
    MainTabsScreen(
        homeModel: homeReviewModel(for: .loading),
        account: reviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
        .environment(\.reviewStaticProgress, true)
}
#Preview("populated") {
    MainTabsScreen(
        homeModel: homeReviewModel(for: .populated),
        account: reviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
        .environment(\.reviewStaticProgress, true)
}
#Preview("empty-folders") {
    MainTabsScreen(
        homeModel: homeReviewModel(for: .emptyFolders),
        account: reviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
        .environment(\.reviewStaticProgress, true)
}
#Preview("empty-notes") {
    MainTabsScreen(
        homeModel: homeReviewModel(for: .emptyNotes),
        account: reviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
        .environment(\.reviewStaticProgress, true)
}
#Preview("load-error") {
    MainTabsScreen(
        homeModel: homeReviewModel(for: .failure),
        account: reviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
        .environment(\.reviewStaticProgress, true)
}
#Preview("note-with-empty-body") {
    MainTabsScreen(
        homeModel: homeReviewModel(for: .emptyBody),
        account: reviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
        .environment(\.reviewStaticProgress, true)
}
#endif
