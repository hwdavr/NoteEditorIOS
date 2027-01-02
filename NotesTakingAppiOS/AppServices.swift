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
    private let codeHighlighter = JavaScriptCodeHighlighter()
    private let diagrams = DiagramEngines(renderer: JavaScriptDiagramRenderer(), files: TemporaryDiagramFiles())
    private var editorNotes: (any EditorNoteRepository)?
    private var editorDrafts: (any EditorDraftRepository)?
    private var editorSync: (any NoteSyncRepository)?
    private var pageDetails = LookUpPageDetails(lookup: DefaultPageDetailsLookup())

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
        let services = AppServices(
            sessionRepository: restoring ?? repository,
            notesAPI: notesAPI,
            noteTitleRepository: noteTitles,
            itemChanger: itemChanger,
            collectionsRepository: DefaultCollectionsRepository(service: notesService, credentials: repository)
        )
        #if DEBUG
        if let transport = UITestPageComposition.transport(arguments: arguments) {
            services.pageDetails = LookUpPageDetails(lookup: DefaultPageDetailsLookup(transport: transport))
        }
        #endif
        services.editorNotes = DefaultEditorNoteRepository(service: notesService, credentials: repository)
        services.editorSync = DefaultNoteSyncRepository(service: notesService, credentials: repository)
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("EditorDrafts", isDirectory: true)
        let draftStore = EditorDraftStore(
            credentials: repository, root: root, keychainService: "\(bundleIdentifier).editor-drafts"
        )
        services.editorDrafts = UITestLaunchConfiguration.draftStore(base: draftStore, arguments: arguments)
        return services
    }

    func makeHomeViewModel(
        identity: SessionIdentity,
        onSessionEnded: @escaping (SessionIdentity) -> Void
    ) -> HomeViewModel {
        HomeViewModel(
            identity: identity,
            repository: noteTitleRepository,
            drafts: editorDrafts.map { EditorDraftUseCase(repository: $0, identity: identity) },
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

    func editorDependencies(identity: SessionIdentity) -> EditorDependencies? {
        guard let editorNotes, let editorDrafts else { return nil }
        let load = LoadEditorNote(repository: editorNotes, identity: identity)
        return EditorDependencies(
            load: load,
            formulaService: NativeFormulaService(),
            highlighter: codeHighlighter,
            diagrams: diagrams,
            drafts: EditorDraftUseCase(repository: editorDrafts, identity: identity),
            sync: editorSync.map { SyncEditorNote(repository: $0, load: load, identity: identity) },
            linkCandidates: LoadLinkCandidates(repository: noteTitleRepository, identity: identity),
            pageDetails: pageDetails
        )
    }

    func makeAuthViewModel() -> AuthViewModel {
        AuthViewModel(repository: sessionRepository)
    }
}
