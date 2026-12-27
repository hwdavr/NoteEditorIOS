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

/// The states this file draws, by UI_contract State ID, for its previews and the layout tests.
@MainActor private func onboardingReviewStates() -> ReviewStateTable {
    [
        "launch-restoring-session": { AnyView(SessionRestoringScreen().environment(\.reviewStaticProgress, true)) },
        "onboarding-ready": { AnyView(onboardingStatusReviewPreview(.ready)) },
        "onboarding-authentication-pending": { AnyView(onboardingStatusReviewPreview(.pending)) },
        "onboarding-authentication-error": { AnyView(onboardingStatusReviewPreview(.failed)) },
        "onboarding-session-expired": { AnyView(onboardingStatusReviewPreview(.expired)) },
        "home-signed-in": { AnyView(homeReviewPreview(.pending, loadsHomeOnAppear: false)) },
        "home-loading-titles": { AnyView(homeReviewPreview(.pending)) },
        "home-loaded-titles": { AnyView(homeReviewPreview(.titles)) },
        "home-empty-titles": { AnyView(homeReviewPreview(.empty)) },
        "home-title-load-error": { AnyView(homeReviewPreview(.failure)) },
        "folders-signed-in-preview": {
            AnyView(
                reviewTabsContent(model: onboardingReviewTabsModel(.folders), homeModel: onboardingReviewHome(.titles))
            )
        },
        "settings-signed-in": { AnyView(signedInSettingsReviewPreview()) },
        "signed-in-account": { AnyView(signedInSettingsReviewPreview()) },
        "settings-signed-in-single-identity": {
            AnyView(
                settingsReviewPreview(account: AccountDisplayModel(name: nil, email: "alex.morgan@example.com"))
            )
        },
        "settings-signed-in-profile-unavailable": {
            AnyView(
                settingsReviewPreview(account: AccountDisplayModel(name: nil, email: nil))
            )
        },
        "settings-signing-out": { AnyView(settingsReviewPreview(signOutStatus: .pending)) },
        "settings-sign-out-error": { AnyView(settingsReviewPreview(signOutStatus: .failed)) }
    ]
}

@MainActor func onboardingReviewState(_ id: String) -> AnyView? { onboardingReviewStates()[id]?() }

#Preview("launch-restoring-session") { onboardingReviewState("launch-restoring-session") }
#Preview("restoring-dark") { onboardingReviewState("launch-restoring-session").preferredColorScheme(.dark) }
#Preview("onboarding-ready") { onboardingReviewState("onboarding-ready") }
#Preview("onboarding-ready-dark") { onboardingReviewState("onboarding-ready").preferredColorScheme(.dark) }
#Preview("onboarding-authentication-pending") { onboardingReviewState("onboarding-authentication-pending") }
#Preview("onboarding-pending-dark") {
    onboardingReviewState("onboarding-authentication-pending").preferredColorScheme(.dark)
}
#Preview("onboarding-authentication-error") { onboardingReviewState("onboarding-authentication-error") }
#Preview("onboarding-error-dark") {
    onboardingReviewState("onboarding-authentication-error").preferredColorScheme(.dark)
}
#Preview("onboarding-session-expired") { onboardingReviewState("onboarding-session-expired") }
#Preview("home-signed-in") { onboardingReviewState("home-signed-in") }
#Preview("home-loading-titles") { onboardingReviewState("home-loading-titles") }
#Preview("home-loaded-titles") { onboardingReviewState("home-loaded-titles") }
#Preview("home-empty-titles") { onboardingReviewState("home-empty-titles") }
#Preview("home-title-load-error") { onboardingReviewState("home-title-load-error") }
#Preview("folders-signed-in-preview") { onboardingReviewState("folders-signed-in-preview") }
#Preview("settings-signed-in") { onboardingReviewState("settings-signed-in") }
#Preview("signed-in-account") { onboardingReviewState("signed-in-account") }
#Preview("settings-signed-in-single-identity") { onboardingReviewState("settings-signed-in-single-identity") }
#Preview("settings-signed-in-profile-unavailable") { onboardingReviewState("settings-signed-in-profile-unavailable") }
#Preview("settings-signing-out") { onboardingReviewState("settings-signing-out") }
#Preview("settings-sign-out-error") { onboardingReviewState("settings-sign-out-error") }
#endif
