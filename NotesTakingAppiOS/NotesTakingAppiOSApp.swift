import SwiftUI

@main
struct NotesTakingAppiOSApp: App {
    @State private var services: AppServices
    @State private var authViewModel: AuthViewModel
    @State private var theme: ThemeViewModel

    init() {
        if UITestLaunchConfiguration.disablesAnimations() { UIView.setAnimationsEnabled(false) }
        let services = AppServices.live()
        _services = State(initialValue: services)
        _authViewModel = State(initialValue: services.makeAuthViewModel())
        let themeStore = ThemeStore()
        if UITestLaunchConfiguration.resetsTheme() { themeStore.reset() }
        _theme = State(initialValue: ThemeViewModel(store: themeStore))
    }

    var body: some Scene {
        WindowGroup {
            ContentView(
                viewModel: authViewModel,
                makeEditorDependencies: { services.editorDependencies(identity: $0) },
                onEditorSessionEnded: { authViewModel.sessionEnded($0) },
                makeHomeViewModel: { identity in
                    services.makeHomeViewModel(identity: identity) { authViewModel.sessionEnded($0) }
                },
                makeFoldersViewModel: { identity in
                    services.makeFoldersViewModel(identity: identity) { authViewModel.sessionEnded($0) }
                },
                makeItemsViewModel: { identity in
                    services.makeItemActionsViewModel(identity: identity) { authViewModel.sessionEnded($0) }
                }
            )
            .environment(\.reviewStaticProgress, UITestLaunchConfiguration.isUITesting)
            .environment(theme)
            .windowTheme(theme.choice)
        }
    }
}
