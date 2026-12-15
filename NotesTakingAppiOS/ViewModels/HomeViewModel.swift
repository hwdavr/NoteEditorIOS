import Foundation
import Observation

/// One read-only title card. `title` is display-ready: a blank note title is already replaced by its label.
struct NoteTitleItem: Equatable, Identifiable {
    let id: String
    let title: String
    var body: String?
    /// False for a read-only note: its options open, but every action is disabled.
    var editable = false
}

enum HomeNotesState: Equatable {
    /// No request has been made for this session yet.
    case idle
    case loading
    case loaded([NoteTitleItem])
    case empty
    case failed
}

/// Home state for one signed-in session. The model is created per session and outlives tab switches, so loaded
/// titles and the selected folder stay visible when the user returns to Home; a new session gets a new model.
@MainActor
@Observable
final class HomeViewModel {
    private(set) var state: HomeNotesState = .idle
    private(set) var folders: [FolderPreview] = []
    /// The folder whose notes Home shows; `nil` is All Notes.
    private(set) var selectedFolderID: String?
    /// The selected folder's name; `nil` while All Notes is selected.
    var selectedFolderName: String? {
        folders.first { $0.id == selectedFolderID }?.name
    }
    /// Every active note, shown on the All Notes card whichever folder is selected.
    private(set) var allNotesCount = 0
    /// Held in memory only: the query is never saved, logged or sent.
    private(set) var searchQuery = ""
    /// True while the query narrows the notes, so an empty list is a search with no match.
    var isSearching: Bool { !SearchQuery(searchQuery).isBlank }

    @ObservationIgnored private let identity: SessionIdentity
    @ObservationIgnored private let repository: NoteTitleRepository
    @ObservationIgnored private let drafts: EditorDraftUseCase?
    private(set) var localDraftIDs: Set<String> = []
    private(set) var hasLoadError = false
    @ObservationIgnored private var remotePreview = HomePreview(folders: [], titles: [])
    @ObservationIgnored private var draftEntries: [EditorDraftEntry] = []
    @ObservationIgnored private let onSessionEnded: (SessionIdentity) -> Void
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var requestID = 0
    @ObservationIgnored private var titles: [NoteTitle] = [] {
        didSet { foldedNotes = [:] }
    }
    @ObservationIgnored private var query = SearchQuery("")
    /// Folded title and body per note, built on first search and kept until the next load.
    @ObservationIgnored private var foldedNotes: [String: [String]] = [:]

    init(
        identity: SessionIdentity,
        repository: NoteTitleRepository,
        drafts: EditorDraftUseCase? = nil,
        onSessionEnded: @escaping (SessionIdentity) -> Void
    ) {
        self.identity = identity
        self.repository = repository
        self.drafts = drafts
        self.onSessionEnded = onSessionEnded
    }

    /// Starts the first load of the session. Later calls (tab returns) keep what is already shown or running.
    func loadIfNeeded() {
        guard state == .idle else { return }
        startLoad()
    }

    /// Retry after a failed load: shows loading again and requests a fresh result.
    func retry() {
        guard state == .failed || hasLoadError else { return }
        if case .loaded = state { refresh() } else { startLoad() }
    }

    /// Shows the notes of `folderID` and its subfolders; `nil` shows every note. Tapping the selected folder keeps it
    /// selected, and an identifier that is not a folder on Home is ignored.
    func selectFolder(_ folderID: String?) {
        guard case .loaded = state else { return }
        if let folderID, !folders.contains(where: { $0.id == folderID }) { return }
        selectedFolderID = folderID
        state = .loaded(visibleItems())
    }

    /// Narrows the selected filter as the user types; the query is kept while loading or failed.
    func updateSearchQuery(_ text: String) {
        searchQuery = text
        query = SearchQuery(text)
        guard case .loaded = state else { return }
        state = .loaded(visibleItems())
    }

    /// The note behind a card's more button, for the shared item actions sheet.
    func targetFor(_ noteID: String) -> ItemTarget? {
        guard !localDraftIDs.contains(noteID) else { return nil }
        return titles.first { $0.id == noteID }.map {
            ItemTarget(
                id: $0.id,
                isFolder: false,
                name: $0.title,
                version: $0.version,
                isFavorite: $0.isFavorite,
                parentId: $0.parentId,
                editable: $0.editable
            )
        }
    }

    /// Reloads after a merged change without the loading state; a failed reload keeps what is shown.
    func refresh() {
        if state == .failed || state == .idle { startLoad(); return }
        guard case .loaded = state else { return }
        loadTask?.cancel()
        requestID += 1
        let request = requestID
        loadTask = Task { [repository, identity, drafts] in
            let outcome = await Self.loadOutcome(repository: repository, identity: identity, drafts: drafts)
            self.finishRefresh(outcome, request: request)
        }
    }

    private struct LoadOutcome {
        let remote: Result<HomePreview, NoteTitleError>
        let local: Result<[EditorDraftEntry], EditorDraftError>
    }

    private static func loadRemote(repository: NoteTitleRepository, identity: SessionIdentity)
        async -> Result<HomePreview, NoteTitleError> {
        do {
            return .success(try await repository.loadHome(for: identity))
        } catch let error as NoteTitleError {
            return .failure(error)
        } catch {
            return .failure(.unavailable)
        }
    }

    private static func loadDrafts(
        _ drafts: EditorDraftUseCase?
    ) async -> Result<[EditorDraftEntry], EditorDraftError> {
        do {
            return .success(try await drafts?.list() ?? [])
        } catch let error as EditorDraftError {
            return .failure(error)
        } catch {
            return .failure(.storageFailure)
        }
    }

    private static func loadOutcome(
        repository: NoteTitleRepository, identity: SessionIdentity, drafts: EditorDraftUseCase?
    ) async -> LoadOutcome {
        async let remote = loadRemote(repository: repository, identity: identity)
        async let local = loadDrafts(drafts)
        return await LoadOutcome(remote: remote, local: local)
    }

    private func finishRefresh(_ outcome: LoadOutcome, request: Int) {
        finish(outcome, request: request)
    }

    private func startLoad() {
        loadTask?.cancel()
        requestID += 1
        let request = requestID
        folders = []
        titles = []
        allNotesCount = 0
        selectedFolderID = nil
        hasLoadError = false
        state = .loading
        loadTask = Task { [repository, identity, drafts] in
            let outcome = await Self.loadOutcome(repository: repository, identity: identity, drafts: drafts)
            self.finish(outcome, request: request)
        }
    }

    private func finish(_ outcome: LoadOutcome, request: Int) {
        guard request == requestID, !Task.isCancelled else { return }
        switch outcome.remote {
        case .failure(.sessionEnded):
            state = .idle
            updateSearchQuery("")
            onSessionEnded(identity)
            return
        case .failure(.sessionChanged):
            state = .idle
            updateSearchQuery("")
            return
        case .success(let preview): remotePreview = preview
        case .failure(.unavailable): break
        }
        if case .failure(.sessionChanged) = outcome.local {
            state = .idle
            updateSearchQuery("")
            return
        }
        if case .success(let entries) = outcome.local { draftEntries = entries }
        let remoteFailed: Bool
        if case .failure = outcome.remote { remoteFailed = true } else { remoteFailed = false }
        let localFailed: Bool
        if case .failure = outcome.local { localFailed = true } else { localFailed = false }
        hasLoadError = remoteFailed || localFailed
        let remoteIDs = Set(remotePreview.titles.map(\.id))
        let local = draftEntries.filter { !remoteIDs.contains($0.id) }.compactMap { entry in
            NoteTitle(id: entry.id, title: entry.draft.title, body: entry.draft.body, editable: true)
        }
        localDraftIDs = Set(local.map(\.id))
        folders = remotePreview.folders
        titles = remotePreview.titles + local
        allNotesCount = titles.count
        if !folders.contains(where: { $0.id == selectedFolderID }) { selectedFolderID = nil }
        state = hasLoadError && titles.isEmpty ? .failed : .loaded(visibleItems())
    }

    private func visibleItems() -> [NoteTitleItem] {
        let selected = selectedFolderID
        return Self.items(from: titles.filter { title in
            guard let selected else { return true }
            return title.folderIds.contains(selected)
        }.filter(matchesQuery))
    }

    private func matchesQuery(_ note: NoteTitle) -> Bool {
        guard !query.isBlank else { return true }
        let fields = foldedNotes[note.id]
            ?? [SearchQuery.fold(note.title ?? ""), SearchQuery.fold(note.body ?? "")]
        foldedNotes[note.id] = fields
        return query.matches(foldedFields: fields)
    }

    static func items(from titles: [NoteTitle]) -> [NoteTitleItem] {
        titles.map {
            NoteTitleItem(
                id: $0.id,
                title: $0.title ?? String(localized: "home_untitled_note_label"),
                body: $0.body,
                editable: $0.editable
            )
        }
    }
}
