import Foundation
import Observation

/// One read-only title card. `title` is display-ready: a blank note title is already replaced by its label.
struct NoteTitleItem: Equatable, Identifiable {
    let id: String
    let title: String
    var body: String? = nil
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
/// titles stay visible when the user returns to Home; a new session gets a new model and never sees them.
@MainActor
@Observable
final class HomeViewModel {
    private(set) var state: HomeNotesState = .idle
    private(set) var folders: [FolderPreview] = []

    @ObservationIgnored private let identity: SessionIdentity
    @ObservationIgnored private let repository: NoteTitleRepository
    @ObservationIgnored private let onSessionEnded: (SessionIdentity) -> Void
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var requestID = 0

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

    private func startLoad() {
        loadTask?.cancel()
        requestID += 1
        let request = requestID
        folders = []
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
            state = .loaded(Self.items(from: preview.titles))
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

    static func items(from titles: [NoteTitle]) -> [NoteTitleItem] {
        titles.map { NoteTitleItem(id: $0.id, title: $0.title ?? String(localized: "home_untitled_note_label"), body: $0.body) }
    }
}
