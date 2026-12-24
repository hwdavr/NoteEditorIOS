import Observation
import OSLog

enum LinkCandidates: Equatable {
    case loading
    case failed
    /// `matches` are the candidates the query keeps; `none` is true when there is no note to link to at all.
    case ready(matches: [NoteTitle], none: Bool)
}

/// The notes offered by the link picker. The query is held in memory only: it is never saved, logged or sent.
@MainActor @Observable
final class LinkPickerViewModel {
    private(set) var candidates = LinkCandidates.loading
    private(set) var query = ""
    /// Names the note that will hold the link.
    let currentTitle: String
    @ObservationIgnored private let currentNoteId: String
    @ObservationIgnored private let loadCandidates: LoadLinkCandidates
    @ObservationIgnored private let onSessionEnded: () -> Void
    @ObservationIgnored private var loaded: [NoteTitle]?
    private static let logger = Logger(subsystem: "NotesTakingAppiOS", category: "LinkPicker")

    init(currentNoteId: String, currentTitle: String, loadCandidates: LoadLinkCandidates,
         onSessionEnded: @escaping () -> Void = {}) {
        self.currentNoteId = currentNoteId
        self.currentTitle = currentTitle
        self.loadCandidates = loadCandidates
        self.onSessionEnded = onSessionEnded
    }

    func load() async {
        loaded = nil
        candidates = .loading
        do {
            loaded = try await loadCandidates.execute(excluding: currentNoteId)
            publish()
        } catch NoteTitleError.sessionEnded {
            onSessionEnded()
        } catch {
            // A picker that was closed while loading has nothing to report.
            guard !Task.isCancelled else { return }
            Self.logger.warning("Unable to load the notes to link to")
            candidates = .failed
        }
    }

    func search(_ text: String) {
        query = text
        publish()
    }

    /// Title and text are matched by the Home search rules.
    private func publish() {
        guard let loaded else { return }
        let search = SearchQuery(query)
        let matches = search.isBlank ? loaded : loaded.filter {
            search.matches(foldedFields: [$0.title, $0.body].compactMap { $0 }.map(SearchQuery.fold))
        }
        candidates = .ready(matches: matches, none: loaded.isEmpty)
    }
}
