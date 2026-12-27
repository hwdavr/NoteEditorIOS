#if DEBUG
import SwiftUI

// Deterministic data for the Theme conformance captures; the production tab shell and Settings screen render each
// state. The dark states are the same content captured with the dark appearance.
private struct ReviewTheme: ThemeStoring {
    var choice: ThemeChoice { .system }

    func save(_ choice: ThemeChoice) {}
}

private struct ReviewNoTitles: NoteTitleRepository {
    func loadTitles(for identity: SessionIdentity) async throws -> [NoteTitle] { [] }
}

@MainActor private func settingsThemeReview(choosing: Bool) -> some View {
    let tabs = TabSelectionViewModel()
    tabs.selectTab(.settings)
    let theme = ThemeViewModel(store: ReviewTheme())
    if choosing { theme.openChoices() }
    return MainTabsScreen(
        model: tabs,
        homeModel: HomeViewModel(identity: SessionIdentity(subject: "review", generation: UUID()),
                                 repository: ReviewNoTitles(), onSessionEnded: { _ in }),
        account: AccountDisplayModel(name: "Alex Morgan", email: "alex.morgan@example.com"),
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(theme)
}

/// The states this file draws, by UI_contract State ID, for its previews and the layout tests.
@MainActor private func settingsThemeReviewStates() -> ReviewStateTable {
    [
        "settings-theme-row": { AnyView(settingsThemeReview(choosing: false)) },
        "settings-theme-choices": { AnyView(settingsThemeReview(choosing: true)) }
    ]
}

@MainActor func settingsThemeReviewState(_ id: String) -> AnyView? { settingsThemeReviewStates()[id]?() }

#Preview("settings-theme-row") { settingsThemeReviewState("settings-theme-row") }
#Preview("settings-theme-choices") { settingsThemeReviewState("settings-theme-choices") }
#Preview("settings-theme-row-dark") { settingsThemeReviewState("settings-theme-row").preferredColorScheme(.dark) }
#Preview("settings-theme-choices-dark") {
    settingsThemeReviewState("settings-theme-choices").preferredColorScheme(.dark)
}
#endif
