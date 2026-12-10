import Foundation
import os

/// App-scoped service container: composes the session repository once and hands it to screen-scoped view models.
@MainActor
final class AppServices {
    let sessionRepository: SessionRepository
    /// Notes service endpoint. `nil` when release configuration is absent: callers must treat that as unavailable
    /// and never substitute a placeholder URL.
    let notesAPI: NotesAPIConfiguration?
    let noteTitleRepository: NoteTitleRepository
    let itemChanger: ItemChanging
    let collectionsRepository: CollectionsRepository

    init(
        sessionRepository: SessionRepository,
        notesAPI: NotesAPIConfiguration?,
        noteTitleRepository: NoteTitleRepository,
        itemChanger: ItemChanging,
        collectionsRepository: CollectionsRepository
    ) {
        self.sessionRepository = sessionRepository
        self.notesAPI = notesAPI
        self.noteTitleRepository = noteTitleRepository
        self.itemChanger = itemChanger
        self.collectionsRepository = collectionsRepository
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
        var restoring: SessionRepository?
        if let uiTest = UITestAuthConfiguration(arguments: arguments) {
            repository = DefaultSessionRepository(
                gateway: uiTest.makeGateway(),
                store: uiTest.makeStore(service: "\(bundleIdentifier).uitest.session"),
                renewer: uiTest.makeRenewer()
            )
            if uiTest.holdRestore { restoring = HoldingRestoreSessionRepository(base: repository) }
        } else {
            repository = DefaultSessionRepository(
                gateway: Auth0Gateway(configuration: authConfiguration),
                store: KeychainSessionStore(service: "\(bundleIdentifier).session"),
                renewer: Auth0TokenRenewer(configuration: authConfiguration)
            )
        }
        let notesAPI = UITestLaunchConfiguration.apiConfiguration(arguments: arguments)
            ?? NotesAPIConfiguration.production(from: info)
        let notesService = NotesService(configuration: notesAPI)
        let noteTitles = DefaultNoteTitleRepository(service: notesService, credentials: repository)
        let itemChanger = DefaultItemActions(
            service: notesService,
            credentials: repository,
            deviceIDs: DeviceIdentifierStore()
        )
        return AppServices(
            sessionRepository: restoring ?? repository,
            notesAPI: notesAPI,
            noteTitleRepository: noteTitles,
            itemChanger: itemChanger,
            collectionsRepository: DefaultCollectionsRepository(service: notesService, credentials: repository)
        )
    }

    func makeHomeViewModel(
        identity: SessionIdentity,
        onSessionEnded: @escaping (SessionIdentity) -> Void
    ) -> HomeViewModel {
        HomeViewModel(
            identity: identity,
            repository: noteTitleRepository,
            onSessionEnded: onSessionEnded
        )
    }

    func makeFoldersViewModel(
        identity: SessionIdentity,
        onSessionEnded: @escaping (SessionIdentity) -> Void
    ) -> FoldersViewModel {
        FoldersViewModel(identity: identity, repository: collectionsRepository, onSessionEnded: onSessionEnded)
    }

    func makeItemActionsViewModel(
        identity: SessionIdentity,
        onSessionEnded: @escaping (SessionIdentity) -> Void
    ) -> ItemActionsViewModel {
        ItemActionsViewModel(
            identity: identity,
            changer: itemChanger,
            collections: collectionsRepository,
            onSessionEnded: onSessionEnded
        )
    }

    func makeAuthViewModel() -> AuthViewModel {
        AuthViewModel(repository: sessionRepository)
    }
}
