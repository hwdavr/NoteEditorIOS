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
        onSessionEnded: @escaping (SessionIdentity) -> Void
    ) {
        self.identity = identity
        self.repository = repository
        self.onSessionEnded = onSessionEnded
    }

    /// Starts the first load of the session. Later calls (tab returns) keep what is already shown or running.
    func loadIfNeeded() {
        guard state == .idle else { return }
        startLoad()
    }

    /// Retry after a failed load: shows loading again and requests a fresh result.
    func retry() {
        guard state == .failed else { return }
        startLoad()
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
        titles.first { $0.id == noteID }.map {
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
        guard case .loaded = state else { return }
        loadTask?.cancel()
        requestID += 1
        let request = requestID
        loadTask = Task { [repository, identity] in
            let outcome: Result<HomePreview, NoteTitleError>
            do {
                outcome = .success(try await repository.loadHome(for: identity))
            } catch let error as NoteTitleError {
                outcome = .failure(error)
            } catch {
                outcome = .failure(.unavailable)
            }
            self.finishRefresh(outcome, request: request)
        }
    }

    private func finishRefresh(_ outcome: Result<HomePreview, NoteTitleError>, request: Int) {
        guard request == requestID, !Task.isCancelled else { return }
        switch outcome {
        case .success(let preview):
            folders = preview.folders
            titles = preview.titles
            allNotesCount = preview.titles.count
            if !folders.contains(where: { $0.id == selectedFolderID }) { selectedFolderID = nil }
            state = .loaded(visibleItems())
        case .failure(.sessionEnded):
            updateSearchQuery("")
            onSessionEnded(identity)
        case .failure:
            break
        }
    }

    private func startLoad() {
        loadTask?.cancel()
        requestID += 1
        let request = requestID
        folders = []
        titles = []
        allNotesCount = 0
        selectedFolderID = nil
        state = .loading
        loadTask = Task { [repository, identity] in
            let outcome: Result<HomePreview, NoteTitleError>
            do {
                outcome = .success(try await repository.loadHome(for: identity))
            } catch let error as NoteTitleError {
                outcome = .failure(error)
            } catch {
                outcome = .failure(.unavailable)
            }
            self.finish(outcome, request: request)
        }
    }

    private func finish(_ outcome: Result<HomePreview, NoteTitleError>, request: Int) {
        guard request == requestID, !Task.isCancelled else { return }
        switch outcome {
        case .success(let preview):
            folders = preview.folders
            titles = preview.titles
            allNotesCount = preview.titles.count
            state = .loaded(visibleItems())
        case .failure(.sessionChanged):
            // The session this model belongs to is gone; the owner replaces the model.
            state = .idle
            updateSearchQuery("")
        case .failure(.sessionEnded):
            state = .idle
            updateSearchQuery("")
            onSessionEnded(identity)
        case .failure(.unavailable):
            state = .failed
        }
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
