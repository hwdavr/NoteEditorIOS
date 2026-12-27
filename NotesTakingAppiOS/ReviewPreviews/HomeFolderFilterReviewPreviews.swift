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

@MainActor private func folderFilterReviewContent(_ folderID: String?) -> some View {
    let model = folderFilterReviewModel()
    return MainTabsScreen(homeModel: model, account: folderFilterReviewAccount, signOutStatus: .idle, onSignOut: {})
        .environment(\.reviewStaticProgress, true)
        .task { await settleFolderSelection(model, folderID) }
}

/// The states this file draws, by UI_contract State ID, for its previews and the layout tests.
@MainActor private func homeFolderFilterReviewStates() -> ReviewStateTable {
    [
        "folder-filter-populated": { AnyView(folderFilterReviewContent(nil)) },
        "folder-filter-plans-selected": { AnyView(folderFilterReviewContent("nested")) },
        "folder-filter-empty-selected": { AnyView(folderFilterReviewContent("empty")) },
        "folder-border-populated": { AnyView(folderFilterReviewContent(nil)) },
        "folder-border-plans-selected": { AnyView(folderFilterReviewContent("nested")) },
        "folder-border-empty-selected": { AnyView(folderFilterReviewContent("empty")) }
    ]
}

@MainActor func homeFolderFilterReviewState(_ id: String) -> AnyView? { homeFolderFilterReviewStates()[id]?() }

#Preview("folder-filter-populated") { homeFolderFilterReviewState("folder-filter-populated") }
#Preview("home-ready-dark") { homeFolderFilterReviewState("folder-filter-populated").preferredColorScheme(.dark) }
#Preview("folder-filter-plans-selected") { homeFolderFilterReviewState("folder-filter-plans-selected") }
#Preview("folder-filter-empty-selected") { homeFolderFilterReviewState("folder-filter-empty-selected") }
#Preview("folder-border-populated") { homeFolderFilterReviewState("folder-border-populated") }
#Preview("folder-border-plans-selected") { homeFolderFilterReviewState("folder-border-plans-selected") }
#Preview("folder-border-empty-selected") { homeFolderFilterReviewState("folder-border-empty-selected") }
#endif
