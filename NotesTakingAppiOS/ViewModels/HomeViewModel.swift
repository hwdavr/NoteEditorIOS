import Foundation
import Observation

/// One read-only title card. `title` is display-ready: a blank note title is already replaced by its label.
struct NoteTitleItem: Equatable, Identifiable {
    let id: String
    let title: String
    var body: String?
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

    @ObservationIgnored private let identity: SessionIdentity
    @ObservationIgnored private let repository: NoteTitleRepository
    @ObservationIgnored private let onSessionEnded: (SessionIdentity) -> Void
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var requestID = 0
    @ObservationIgnored private var titles: [NoteTitle] = []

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
        case .failure(.sessionEnded):
            state = .idle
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
        })
    }

    static func items(from titles: [NoteTitle]) -> [NoteTitleItem] {
        titles.map {
            NoteTitleItem(id: $0.id, title: $0.title ?? String(localized: "home_untitled_note_label"), body: $0.body)
        }
    }
}
