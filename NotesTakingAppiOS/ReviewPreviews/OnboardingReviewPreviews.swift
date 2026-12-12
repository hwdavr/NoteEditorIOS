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
        onSessionEnded: { _ in }
    )
}

@MainActor private func onboardingReviewTabsModel(_ tab: AppTab) -> TabSelectionViewModel {
    let model = TabSelectionViewModel()
    model.selectTab(tab)
    return model
}

@MainActor private func onboardingStatusReviewPreview(_ status: SignInStatus) -> some View {
    OnboardingScreen(status: status, onAccountAction: {})
        .environment(\.reviewStaticProgress, true)
}

@MainActor private func homeReviewPreview(
    _ outcome: ReviewTitleRepository.Outcome,
    loadsHomeOnAppear: Bool = true
) -> some View {
    reviewTabsContent(
        model: onboardingReviewTabsModel(.home),
        homeModel: onboardingReviewHome(outcome),
        loadsHomeOnAppear: loadsHomeOnAppear
    )
}

@MainActor private func settingsReviewPreview(
    account: AccountDisplayModel = reviewPreviewAccount,
    signOutStatus: SignOutStatus = .idle
) -> some View {
    reviewTabsContent(
        model: onboardingReviewTabsModel(.settings),
        homeModel: onboardingReviewHome(.titles),
        account: account,
        signOutStatus: signOutStatus
    )
}

@MainActor private func signedInSettingsReviewPreview() -> some View {
    settingsReviewPreview()
}

#Preview("launch-restoring-session") { SessionRestoringScreen().environment(\.reviewStaticProgress, true) }
#Preview("onboarding-ready") { onboardingStatusReviewPreview(.ready) }
#Preview("onboarding-authentication-pending") { onboardingStatusReviewPreview(.pending) }
#Preview("onboarding-authentication-error") { onboardingStatusReviewPreview(.failed) }
#Preview("onboarding-session-expired") { onboardingStatusReviewPreview(.expired) }
#Preview("home-signed-in") { homeReviewPreview(.pending, loadsHomeOnAppear: false) }
#Preview("home-loading-titles") { homeReviewPreview(.pending) }
#Preview("home-loaded-titles") { homeReviewPreview(.titles) }
#Preview("home-empty-titles") { homeReviewPreview(.empty) }
#Preview("home-title-load-error") { homeReviewPreview(.failure) }
#Preview("folders-signed-in-preview") {
    reviewTabsContent(model: onboardingReviewTabsModel(.folders), homeModel: onboardingReviewHome(.titles))
}
#Preview("settings-signed-in") { signedInSettingsReviewPreview() }
#Preview("signed-in-account") { signedInSettingsReviewPreview() }
#Preview("settings-signed-in-single-identity") {
    settingsReviewPreview(account: AccountDisplayModel(name: nil, email: "alex.morgan@example.com"))
}
#Preview("settings-signed-in-profile-unavailable") {
    settingsReviewPreview(account: AccountDisplayModel(name: nil, email: nil))
}
#Preview("settings-signing-out") { settingsReviewPreview(signOutStatus: .pending) }
#Preview("settings-sign-out-error") { settingsReviewPreview(signOutStatus: .failed) }
#endif
