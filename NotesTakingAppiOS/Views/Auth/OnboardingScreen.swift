import SwiftUI

struct OnboardingScreen: View {
    let status: SignInStatus
    let onAccountAction: () -> Void

    init(viewModel: AuthViewModel, status: SignInStatus) {
        self.init(status: status) { Task { await viewModel.signIn() } }
    }

    init(status: SignInStatus, onAccountAction: @escaping () -> Void) {
        self.status = status
        self.onAccountAction = onAccountAction
    }

    var body: some View {
        OnboardingContent(status: status, onAccountAction: onAccountAction)
    }
}

/// Stateless onboarding layout shared by the ready, pending and error states.
struct OnboardingContent: View {
    let status: SignInStatus
    let onAccountAction: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                HStack(spacing: 7) {
                    Text("onboarding_title_accent_label").foregroundStyle(SampleColors.primary)
                    Text("onboarding_title_rest_label").foregroundStyle(SampleColors.text)
                }
                .font(.system(size: 28))
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, DesignChrome.statusBarHeight + 28)
                Image("onboarding_hero")
                    .resizable()
                    .frame(width: 220, height: 220)
                    .padding(.top, 28)
                    .accessibilityHidden(true)
                Text("onboarding_headline_title")
                    .font(.system(size: 32))
                    .foregroundStyle(SampleColors.text)
                    .multilineTextAlignment(.center)
                    .padding(.top, 28)
                    .padding(.horizontal, 24)
            }
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) { accountActions }
        .background(ThemeColors.background)
        // Design frame coordinates: the bottom group sits 33.5 pt above the screen edge, not above the home indicator.
        .ignoresSafeArea(.container)
    }

    private var accountActions: some View {
        // Design bottom section: status area 40 pt, 10 pt to the 58 pt action, 18 pt to the login row (19 pt of
        // text inside a 48 pt target, so the target overlaps 14.5 pt above and below the text).
        VStack(spacing: 0) {
            statusMessage
                .frame(height: 40)
            Button(action: onAccountAction) {
                Text("onboarding_create_account_button_label")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(ThemeColors.onPrimary)
                    .frame(width: 194, height: 58)
                    .background(ThemeColors.primary.opacity(isPending ? 0.4 : 1), in: Capsule())
            }
            .disabled(isPending)
            .accessibilityIdentifier("onboarding_create_account")
            .padding(.top, 10)
            HStack(spacing: 6) {
                Text("onboarding_login_prompt_label")
                    .foregroundStyle(ThemeColors.textPrimary)
                Button(action: onAccountAction) {
                    Text("onboarding_log_in_button_label")
                        .foregroundStyle(ThemeColors.primary.opacity(isPending ? 0.4 : 1))
                        .frame(minWidth: 48, minHeight: 48)
                }
                .disabled(isPending)
                .accessibilityIdentifier("onboarding_log_in")
            }
            .font(.system(size: 16))
            .padding(.top, 3.5)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 33.5)
        .frame(maxWidth: .infinity)
    }

    private var isPending: Bool { status == .pending }

    @ViewBuilder private var statusMessage: some View {
        switch status {
        case .ready:
            EmptyView()
        case .pending:
            // Design: the indicator starts 22 pt inside the 194 pt action column, text 10 pt after it.
            HStack(spacing: 10) {
                StatusProgressView(diameter: 16, identifier: "onboarding_auth_progress")
                Text("onboarding_auth_pending_label")
                    .font(.system(size: 14))
                    .foregroundStyle(ThemeColors.textSecondary)
            }
            .padding(.leading, 22)
            .frame(width: 194, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.updatesFrequently)
        case .expired:
            Text("onboarding_session_expired_message_label")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ThemeColors.error)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("onboarding_session_expired")
        case .failed:
            Text("onboarding_auth_error_message_label")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ThemeColors.error)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("onboarding_auth_error")
        }
    }
}
