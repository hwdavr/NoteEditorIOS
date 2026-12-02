#if DEBUG
import SwiftUI

private func sampleTabsReviewModel(_ tab: SampleTab) -> SampleTabsViewModel {
    let model = SampleTabsViewModel()
    model.selectTab(tab)
    return model
}

private struct ReviewNoteTitles: NoteTitleRepository {
    func loadTitles(for identity: SessionIdentity) async throws -> [NoteTitle] {
        ["Weekend ideas", "Project outline", ""].enumerated().compactMap { NoteTitle(id: "review-\($0.offset)", title: $0.element) }
    }
}

@MainActor private func reviewHomeModel() -> HomeViewModel {
    HomeViewModel(
        identity: SessionIdentity(subject: "review", generation: UUID()),
        repository: ReviewNoteTitles(),
        onSessionEnded: { _ in }
    )
}

private let reviewAccount = AccountDisplayModel(name: "Alex Morgan", email: "alex.morgan@example.com")

#Preview("sample-home-selected") {
    SampleTabsScreen(model: sampleTabsReviewModel(.home), homeModel: reviewHomeModel(), account: reviewAccount, signOutStatus: .idle, onSignOut: {})
}

#Preview("sample-folders-selected") {
    SampleTabsScreen(model: sampleTabsReviewModel(.folders), homeModel: reviewHomeModel(), account: reviewAccount, signOutStatus: .idle, onSignOut: {})
}

#Preview("sample-settings-selected") {
    SampleTabsScreen(model: sampleTabsReviewModel(.settings), homeModel: reviewHomeModel(), account: reviewAccount, signOutStatus: .idle, onSignOut: {})
}
#endif
