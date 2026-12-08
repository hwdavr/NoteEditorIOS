#if DEBUG
import SwiftUI

// Review captures for the US-2 conformance review (UI-01..UI-16). Each preview renders a production screen with one
// deterministic fixture: Swiftshot draws the real status bar and safe areas, so no simulated chrome is added.
// Indeterminate indicators render as a fixed ring (`reviewStaticProgress`) so every capture reaches a settled frame.
// UI-06 renders Home with `loadsOnAppear` off: production starts the first load on the first frame, so the idle body
// would otherwise be transient. Runtime screens never set either switch.

/// Repository for review previews. Each outcome renders one deterministic Home state.
private struct ReviewTitleRepository: NoteTitleRepository {
    enum Outcome: Sendable {
        case titles, empty, failure, pending
    }

    let outcome: Outcome

    func loadTitles(for identity: SessionIdentity) async throws -> [NoteTitle] {
        switch outcome {
        case .titles:
            // Third note has no title, so Home shows its "Untitled note" label.
            let titles: [NoteTitle?] = [
                NoteTitle(id: "review-0", title: "Weekend ideas"),
                NoteTitle(id: "review-1", title: "Project outline"),
                NoteTitle(id: "review-2", title: nil)
            ]
            return titles.compactMap { $0 }
        case .empty:
            return []
        case .failure:
            throw NoteTitleError.unavailable
        case .pending:
            try await Task.sleep(for: .seconds(3_600))
            return []
        }
    }
}

@MainActor private func onboardingReviewHome(_ outcome: ReviewTitleRepository.Outcome) -> HomeViewModel {
    HomeViewModel(
        identity: SessionIdentity(subject: "review", generation: UUID()),
        repository: ReviewTitleRepository(outcome: outcome),
        archiver: ReviewNoteArchiver(),
        onSessionEnded: { _ in }
    )
}

@MainActor private func onboardingReviewTabsModel(_ tab: AppTab) -> TabSelectionViewModel {
    let model = TabSelectionViewModel()
    model.selectTab(tab)
    return model
}

private let onboardingReviewAccount = AccountDisplayModel(name: "Alex Morgan", email: "alex.morgan@example.com")

#Preview("launch-restoring-session") {
    SessionRestoringScreen().environment(\.reviewStaticProgress, true)
}

#Preview("onboarding-ready") {
    OnboardingScreen(status: .ready, onAccountAction: {}).environment(\.reviewStaticProgress, true)
}

#Preview("onboarding-authentication-pending") {
    OnboardingScreen(status: .pending, onAccountAction: {}).environment(\.reviewStaticProgress, true)
}

#Preview("onboarding-authentication-error") {
    OnboardingScreen(status: .failed, onAccountAction: {}).environment(\.reviewStaticProgress, true)
}

#Preview("onboarding-session-expired") {
    OnboardingScreen(status: .expired, onAccountAction: {}).environment(\.reviewStaticProgress, true)
}

#Preview("home-signed-in") {
    MainTabsScreen(
        model: onboardingReviewTabsModel(.home),
        homeModel: onboardingReviewHome(.pending),
        loadsHomeOnAppear: false,
        account: onboardingReviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
}

#Preview("home-loading-titles") {
    MainTabsScreen(
        model: onboardingReviewTabsModel(.home),
        homeModel: onboardingReviewHome(.pending),
        loadsHomeOnAppear: true,
        account: onboardingReviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
}

#Preview("home-loaded-titles") {
    MainTabsScreen(
        model: onboardingReviewTabsModel(.home),
        homeModel: onboardingReviewHome(.titles),
        loadsHomeOnAppear: true,
        account: onboardingReviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
}

#Preview("home-empty-titles") {
    MainTabsScreen(
        model: onboardingReviewTabsModel(.home),
        homeModel: onboardingReviewHome(.empty),
        loadsHomeOnAppear: true,
        account: onboardingReviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
}

#Preview("home-title-load-error") {
    MainTabsScreen(
        model: onboardingReviewTabsModel(.home),
        homeModel: onboardingReviewHome(.failure),
        loadsHomeOnAppear: true,
        account: onboardingReviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
}

#Preview("folders-signed-in-preview") {
    MainTabsScreen(
        model: onboardingReviewTabsModel(.folders),
        homeModel: onboardingReviewHome(.titles),
        loadsHomeOnAppear: true,
        account: onboardingReviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
}

#Preview("settings-signed-in") {
    MainTabsScreen(
        model: onboardingReviewTabsModel(.settings),
        homeModel: onboardingReviewHome(.titles),
        loadsHomeOnAppear: true,
        account: onboardingReviewAccount,
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
}

#Preview("settings-signed-in-single-identity") {
    MainTabsScreen(
        model: onboardingReviewTabsModel(.settings),
        homeModel: onboardingReviewHome(.titles),
        loadsHomeOnAppear: true,
        account: AccountDisplayModel(name: nil, email: "alex.morgan@example.com"),
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
}

#Preview("settings-signed-in-profile-unavailable") {
    MainTabsScreen(
        model: onboardingReviewTabsModel(.settings),
        homeModel: onboardingReviewHome(.titles),
        loadsHomeOnAppear: true,
        account: AccountDisplayModel(name: nil, email: nil),
        signOutStatus: .idle,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
}

#Preview("settings-signing-out") {
    MainTabsScreen(
        model: onboardingReviewTabsModel(.settings),
        homeModel: onboardingReviewHome(.titles),
        loadsHomeOnAppear: true,
        account: onboardingReviewAccount,
        signOutStatus: .pending,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
}

#Preview("settings-sign-out-error") {
    MainTabsScreen(
        model: onboardingReviewTabsModel(.settings),
        homeModel: onboardingReviewHome(.titles),
        loadsHomeOnAppear: true,
        account: onboardingReviewAccount,
        signOutStatus: .failed,
        onSignOut: {}
    )
    .environment(\.reviewStaticProgress, true)
}
#endif
