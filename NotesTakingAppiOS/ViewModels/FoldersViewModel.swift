import Foundation
import Observation

enum CollectionsState: Equatable {
    case loading
    case loaded(NoteCollections)
    case failed
}

/// Folders tab state for one signed-in session. Collections are loaded each time the tab is shown and discarded
/// when it is left; a new session gets a new model.
@MainActor
@Observable
final class FoldersViewModel {
    private(set) var state: CollectionsState = .loading
    /// The collection whose list is shown; `nil` shows the tiles.
    private(set) var openCollection: CollectionKind?

    @ObservationIgnored private let identity: SessionIdentity
    @ObservationIgnored private let repository: CollectionsRepository
    @ObservationIgnored private let onSessionEnded: (SessionIdentity) -> Void
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var requestID = 0
    @ObservationIgnored private var visible = false

    init(
        identity: SessionIdentity,
        repository: CollectionsRepository,
        onSessionEnded: @escaping (SessionIdentity) -> Void
    ) {
        self.identity = identity
        self.repository = repository
        self.onSessionEnded = onSessionEnded
    }

    func shown() {
        guard !visible else { return }
        visible = true
        startLoad()
    }

    func hidden() {
        visible = false
        reset()
    }

    func retry() {
        guard state == .failed else { return }
        startLoad()
    }

    /// A collection opens only once its items are loaded.
    func open(_ kind: CollectionKind) {
        guard case .loaded = state else { return }
        openCollection = kind
    }

    func close() {
        openCollection = nil
    }

    private func reset() {
        loadTask?.cancel()
        requestID += 1
        openCollection = nil
        state = .loading
    }

    private func startLoad() {
        reset()
        let request = requestID
        loadTask = Task { [repository, identity] in
            let outcome: Result<NoteCollections, NoteTitleError>
            do {
                outcome = .success(try await repository.loadCollections(for: identity))
            } catch let error as NoteTitleError {
                outcome = .failure(error)
            } catch {
                outcome = .failure(.unavailable)
            }
            self.finish(outcome, request: request)
        }
    }

    private func finish(_ outcome: Result<NoteCollections, NoteTitleError>, request: Int) {
        guard request == requestID, !Task.isCancelled else { return }
        switch outcome {
        case .success(let collections):
            state = .loaded(collections)
        case .failure(.sessionChanged):
            // The owner replaces this model for the new session.
            break
        case .failure(.sessionEnded):
            onSessionEnded(identity)
        case .failure(.unavailable):
            state = .failed
        }
    }
}
