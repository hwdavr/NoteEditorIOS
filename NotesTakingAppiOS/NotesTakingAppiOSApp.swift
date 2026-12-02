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
            ContentView(viewModel: authViewModel) { identity in
                services.makeHomeViewModel(identity: identity) { ended in
                    authViewModel.sessionEnded(ended)
                }
            }
        }
    }
}
