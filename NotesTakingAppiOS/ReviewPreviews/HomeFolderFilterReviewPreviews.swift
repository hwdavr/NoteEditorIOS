#if DEBUG
import SwiftUI

// Deterministic fixture matching sharedContracts/test-scenarios/home-preview-items.json: folders Empty (0 notes),
// Projects (2 notes) and Plans (1 note), in the repository's order (updatedAt descending). Note Nested belongs to
// Plans and, as an ancestor-folder member, to Projects; note Direct belongs to Projects only.
private struct FolderFilterReviewRepository: NoteTitleRepository {
    func loadTitles(for identity: SessionIdentity) async throws -> [NoteTitle] {
        try await loadHome(for: identity).titles
    }

    func loadHome(for identity: SessionIdentity) async throws -> HomePreview {
        let folders = [
            FolderPreview(id: "empty", name: "Empty", updatedAt: Date(timeIntervalSince1970: 3), noteCount: 0),
            FolderPreview(id: "root", name: "Projects", updatedAt: Date(timeIntervalSince1970: 2), noteCount: 2),
            FolderPreview(id: "nested", name: "Plans", updatedAt: Date(timeIntervalSince1970: 1), noteCount: 1)
        ]
        let titles: [NoteTitle?] = [
            NoteTitle(id: "note-direct", title: "Direct", body: "Direct body", folderIds: ["root"]),
            NoteTitle(id: "note-nested", title: "Nested", body: "Nested body", folderIds: ["nested", "root"])
        ]
        return HomePreview(folders: folders, titles: titles.compactMap { $0 })
    }
}

@MainActor private func folderFilterReviewModel() -> HomeViewModel {
    HomeViewModel(
        identity: SessionIdentity(subject: "review", generation: UUID()),
        repository: FolderFilterReviewRepository(),
        archiver: ReviewNoteArchiver(),
        onSessionEnded: { _ in }
    )
}

private let folderFilterReviewAccount = AccountDisplayModel(name: "Alex Morgan", email: "alex.morgan@example.com")

/// Loads the fixture, then selects `folderID` once the load has settled, as a tap on that folder card would.
@MainActor private func settleFolderSelection(_ model: HomeViewModel, _ folderID: String?) async {
    model.loadIfNeeded()
    while model.state == .loading {
        await Task.yield()
    }
    model.selectFolder(folderID)
}

#Preview("folder-filter-populated") {
    let model = folderFilterReviewModel()
    MainTabsScreen(homeModel: model, account: folderFilterReviewAccount, signOutStatus: .idle, onSignOut: {})
        .environment(\.reviewStaticProgress, true)
        .task { await settleFolderSelection(model, nil) }
}

#Preview("folder-filter-plans-selected") {
    let model = folderFilterReviewModel()
    MainTabsScreen(homeModel: model, account: folderFilterReviewAccount, signOutStatus: .idle, onSignOut: {})
        .environment(\.reviewStaticProgress, true)
        .task { await settleFolderSelection(model, "nested") }
}

#Preview("folder-filter-empty-selected") {
    let model = folderFilterReviewModel()
    MainTabsScreen(homeModel: model, account: folderFilterReviewAccount, signOutStatus: .idle, onSignOut: {})
        .environment(\.reviewStaticProgress, true)
        .task { await settleFolderSelection(model, "empty") }
}

#Preview("folder-border-populated") {
    let model = folderFilterReviewModel()
    MainTabsScreen(homeModel: model, account: folderFilterReviewAccount, signOutStatus: .idle, onSignOut: {})
        .environment(\.reviewStaticProgress, true)
        .task { await settleFolderSelection(model, nil) }
}

#Preview("folder-border-plans-selected") {
    let model = folderFilterReviewModel()
    MainTabsScreen(homeModel: model, account: folderFilterReviewAccount, signOutStatus: .idle, onSignOut: {})
        .environment(\.reviewStaticProgress, true)
        .task { await settleFolderSelection(model, "nested") }
}

#Preview("folder-border-empty-selected") {
    let model = folderFilterReviewModel()
    MainTabsScreen(homeModel: model, account: folderFilterReviewAccount, signOutStatus: .idle, onSignOut: {})
        .environment(\.reviewStaticProgress, true)
        .task { await settleFolderSelection(model, "empty") }
}
#endif
