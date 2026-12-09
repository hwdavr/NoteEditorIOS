import SwiftUI

/// Launch root: resolves the saved session, then shows onboarding or the authenticated tabs. Signing in or out
/// replaces the root, so back navigation cannot cross the sign-in boundary.
struct ContentView: View {
    @State private var viewModel: AuthViewModel
    private let makeHomeViewModel: (SessionIdentity) -> HomeViewModel

    private let makeFoldersViewModel: (SessionIdentity) -> FoldersViewModel

    init(
        viewModel: AuthViewModel,
        makeHomeViewModel: @escaping (SessionIdentity) -> HomeViewModel,
        makeFoldersViewModel: @escaping (SessionIdentity) -> FoldersViewModel
    ) {
        _viewModel = State(initialValue: viewModel)
        self.makeHomeViewModel = makeHomeViewModel
        self.makeFoldersViewModel = makeFoldersViewModel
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
                    SignedInRoot(
                        identity: identity,
                        makeHome: makeHomeViewModel,
                        makeFolders: makeFoldersViewModel
                    ) { homeModel, foldersModel in
                        MainTabView(
                            homeModel: homeModel,
                            foldersModel: foldersModel,
                            account: account,
                            signOutStatus: viewModel.signOutStatus
                        ) {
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

/// Holds the tab models of one session. A different identity gets new models, so content never crosses sessions.
private struct SignedInRoot<Content: View>: View {
    @State private var homeModel: HomeViewModel
    @State private var foldersModel: FoldersViewModel
    let content: (HomeViewModel, FoldersViewModel) -> Content

    init(
        identity: SessionIdentity,
        makeHome: (SessionIdentity) -> HomeViewModel,
        makeFolders: (SessionIdentity) -> FoldersViewModel,
        content: @escaping (HomeViewModel, FoldersViewModel) -> Content
    ) {
        _homeModel = State(initialValue: makeHome(identity))
        _foldersModel = State(initialValue: makeFolders(identity))
        self.content = content
    }

    var body: some View { content(homeModel, foldersModel) }
}
