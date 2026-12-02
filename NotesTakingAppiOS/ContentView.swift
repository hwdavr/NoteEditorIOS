import SwiftUI

/// Launch root: resolves the saved session, then shows onboarding or the authenticated tabs. Signing in or out
/// replaces the root, so back navigation cannot cross the sign-in boundary.
struct ContentView: View {
    @State private var viewModel: AuthViewModel

    init(viewModel: AuthViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        Group {
            switch viewModel.phase {
            case .restoring:
                SessionRestoringScreen()
            case .signedOut(let status):
                OnboardingScreen(viewModel: viewModel, status: status)
            case .signedIn(let account):
                MainTabView(account: account, signOutStatus: viewModel.signOutStatus) {
                    Task { await viewModel.signOut() }
                }
            }
        }
        .task { await viewModel.restore() }
    }
}
