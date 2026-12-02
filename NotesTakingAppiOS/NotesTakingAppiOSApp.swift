import SwiftUI

@main
struct NotesTakingAppiOSApp: App {
    @State private var authViewModel = AppServices.live().makeAuthViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView(viewModel: authViewModel)
        }
    }
}
