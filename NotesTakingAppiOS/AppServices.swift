import Foundation
import os

/// App-scoped service container: composes the session repository once and hands it to screen-scoped view models.
@MainActor
final class AppServices {
    let sessionRepository: SessionRepository
    /// Notes service endpoint. `nil` when release configuration is absent: callers must treat that as unavailable
    /// and never substitute a placeholder URL.
    let notesAPI: NotesAPIConfiguration?

    init(sessionRepository: SessionRepository, notesAPI: NotesAPIConfiguration?) {
        self.sessionRepository = sessionRepository
        self.notesAPI = notesAPI
    }

    static func live(
        bundle: Bundle = .main,
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> AppServices {
        let info = bundle.infoDictionary ?? [:]
        let bundleIdentifier = bundle.bundleIdentifier ?? ""
        let authConfiguration: AuthConfiguration?
        do {
            authConfiguration = try AuthConfiguration.load(from: info, bundleIdentifier: bundleIdentifier)
        } catch {
            Logger.auth.error("tenant configuration is missing or invalid; sign-in is unavailable")
            authConfiguration = nil
        }
        let repository: DefaultSessionRepository
        if let uiTest = UITestAuthConfiguration(arguments: arguments) {
            repository = DefaultSessionRepository(
                gateway: uiTest.makeGateway(),
                store: uiTest.makeStore(service: "\(bundleIdentifier).uitest.session")
            )
        } else {
            repository = DefaultSessionRepository(
                gateway: Auth0Gateway(configuration: authConfiguration),
                store: KeychainSessionStore(service: "\(bundleIdentifier).session")
            )
        }
        let notesAPI = UITestLaunchConfiguration.apiConfiguration(arguments: arguments)
            ?? NotesAPIConfiguration.production(from: info)
        return AppServices(sessionRepository: repository, notesAPI: notesAPI)
    }

    func makeAuthViewModel() -> AuthViewModel {
        AuthViewModel(repository: sessionRepository)
    }
}
