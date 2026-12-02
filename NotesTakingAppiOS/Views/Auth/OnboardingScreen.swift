import SwiftUI

struct OnboardingScreen: View {
    let viewModel: AuthViewModel
    let status: SignInStatus

    var body: some View {
        OnboardingContent(status: status) {
            Task { await viewModel.signIn() }
        }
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
                .padding(.top, 28)
                OnboardingIllustration()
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
        .background(ThemeColors.background.ignoresSafeArea())
    }

    private var accountActions: some View {
        VStack(spacing: 18) {
            statusMessage
            Button(action: onAccountAction) {
                Text("onboarding_create_account_button_label")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(ThemeColors.onPrimary)
                    .frame(width: 194, height: 58)
                    .background(ThemeColors.primary.opacity(isPending ? 0.4 : 1), in: Capsule())
            }
            .disabled(isPending)
            .accessibilityIdentifier("onboarding_create_account")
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
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity)
    }

    private var isPending: Bool { status == .pending }

    @ViewBuilder private var statusMessage: some View {
        switch status {
        case .ready:
            EmptyView()
        case .pending:
            HStack(spacing: 10) {
                ProgressView().tint(ThemeColors.primary)
                    .accessibilityIdentifier("onboarding_auth_progress")
                Text("onboarding_auth_pending_label")
                    .font(.system(size: 14))
                    .foregroundStyle(ThemeColors.textSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.updatesFrequently)
        case .failed:
            Text("onboarding_auth_error_message_label")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ThemeColors.error)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("onboarding_auth_error")
        }
    }
}

/// Decorative hero art from the onboarding design frame.
private struct OnboardingIllustration: View {
    var body: some View {
        ZStack {
            Circle().fill(SampleColors.background)
            Ellipse().fill(SampleColors.gray).frame(width: 136, height: 28).offset(y: 70)
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 6).fill(SampleColors.background).frame(width: 42, height: 78)
                RoundedRectangle(cornerRadius: 6).fill(SampleColors.background).frame(width: 42, height: 78)
            }
            .frame(width: 132, height: 106)
            .background(.white, in: RoundedRectangle(cornerRadius: 14))
            .offset(y: 8)
            RoundedRectangle(cornerRadius: 9).fill(SampleColors.primary)
                .frame(width: 18, height: 118)
                .rotationEffect(.degrees(-27))
                .offset(x: 0, y: -4)
            RoundedRectangle(cornerRadius: 3).fill(SampleColors.yellow)
                .frame(width: 22, height: 22)
                .rotationEffect(.degrees(-27))
                .offset(x: 6, y: 28)
        }
    }
}
