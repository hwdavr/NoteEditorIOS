import SwiftUI

/// Launch root: resolves the saved session, then shows onboarding or the authenticated tabs. Signing in or out
/// replaces the root, so back navigation cannot cross the sign-in boundary.
struct ContentView: View {
    @State private var viewModel: AuthViewModel
    private let makeHomeViewModel: (SessionIdentity) -> HomeViewModel

    init(viewModel: AuthViewModel, makeHomeViewModel: @escaping (SessionIdentity) -> HomeViewModel) {
        _viewModel = State(initialValue: viewModel)
        self.makeHomeViewModel = makeHomeViewModel
    }

    var body: some View {
        Group {
            switch viewModel.phase {
            case .restoring:
                SessionRestoringScreen()
            case .signedOut(let status):
                OnboardingScreen(viewModel: viewModel, status: status)
            case .signedIn(let account):
                if let identity = viewModel.activeIdentity {
                    SignedInRoot(identity: identity, make: makeHomeViewModel) { homeModel in
                        MainTabView(homeModel: homeModel, account: account, signOutStatus: viewModel.signOutStatus) {
                            Task { await viewModel.signOut() }
                        }
                    }
                    .id(identity)
                }
            }
        }
        .task { await viewModel.restore() }
    }
}

/// Holds the Home model of one session. A different identity gets a new model, so titles never cross sessions.
private struct SignedInRoot<Content: View>: View {
    @State private var homeModel: HomeViewModel
    let content: (HomeViewModel) -> Content

    init(
        identity: SessionIdentity,
        make: (SessionIdentity) -> HomeViewModel,
        content: @escaping (HomeViewModel) -> Content
    ) {
        _homeModel = State(initialValue: make(identity))
        self.content = content
    }

    var body: some View { content(homeModel) }
}
