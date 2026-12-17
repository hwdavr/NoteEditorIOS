import SwiftUI

/// Launch root: resolves the saved session, then shows onboarding or the authenticated tabs. Signing in or out
/// replaces the root, so back navigation cannot cross the sign-in boundary.
struct ContentView: View {
    @State private var viewModel: AuthViewModel
    private let makeEditorDependencies: (SessionIdentity) -> EditorDependencies?
    private let onEditorSessionEnded: (SessionIdentity) -> Void
    private let makeHomeViewModel: (SessionIdentity) -> HomeViewModel

    private let makeFoldersViewModel: (SessionIdentity) -> FoldersViewModel

    private let makeItemsViewModel: (SessionIdentity) -> ItemActionsViewModel

    init(
        viewModel: AuthViewModel,
        makeEditorDependencies: @escaping (SessionIdentity) -> EditorDependencies?,
        onEditorSessionEnded: @escaping (SessionIdentity) -> Void,
        makeHomeViewModel: @escaping (SessionIdentity) -> HomeViewModel,
        makeFoldersViewModel: @escaping (SessionIdentity) -> FoldersViewModel,
        makeItemsViewModel: @escaping (SessionIdentity) -> ItemActionsViewModel
    ) {
        _viewModel = State(initialValue: viewModel)
        self.makeEditorDependencies = makeEditorDependencies
        self.onEditorSessionEnded = onEditorSessionEnded
        self.makeHomeViewModel = makeHomeViewModel
        self.makeFoldersViewModel = makeFoldersViewModel
        self.makeItemsViewModel = makeItemsViewModel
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
                        makeFolders: makeFoldersViewModel,
                        makeItems: makeItemsViewModel
                    ) { homeModel, foldersModel, itemsModel in
                        MainTabView(
                            homeModel: homeModel,
                            editorDependencies: makeEditorDependencies(identity),
                            makeEditorItems: { makeItemsViewModel(identity) },
                            onEditorSessionEnded: { onEditorSessionEnded(identity) },
                            foldersModel: foldersModel,
                            itemsModel: itemsModel,
                            account: account,
                            signOutStatus: viewModel.signOutStatus,
                            onSignOut: { Task { await viewModel.signOut() } }
                        )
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
    @State private var itemsModel: ItemActionsViewModel
    let content: (HomeViewModel, FoldersViewModel, ItemActionsViewModel) -> Content

    init(
        identity: SessionIdentity,
        makeHome: (SessionIdentity) -> HomeViewModel,
        makeFolders: (SessionIdentity) -> FoldersViewModel,
        makeItems: (SessionIdentity) -> ItemActionsViewModel,
        content: @escaping (HomeViewModel, FoldersViewModel, ItemActionsViewModel) -> Content
    ) {
        _homeModel = State(initialValue: makeHome(identity))
        _foldersModel = State(initialValue: makeFolders(identity))
        _itemsModel = State(initialValue: makeItems(identity))
        self.content = content
    }

    var body: some View {
        content(homeModel, foldersModel, itemsModel)
            // A merged change reloads what both tabs show.
            .task {
                itemsModel.onChanged = { [weak homeModel, weak foldersModel] folderId in
                    homeModel?.refresh()
                    foldersModel?.refresh(expanding: folderId)
                }
            }
    }
}
