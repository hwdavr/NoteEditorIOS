import SwiftUI

@main
struct NotesTakingAppiOSApp: App {
    @State private var services: AppServices
    @State private var authViewModel: AuthViewModel

    init() {
        let services = AppServices.live()
        _services = State(initialValue: services)
        _authViewModel = State(initialValue: services.makeAuthViewModel())
    }

    var body: some Scene {
        WindowGroup {
            ContentView(
                viewModel: authViewModel,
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
        }
    }
}
