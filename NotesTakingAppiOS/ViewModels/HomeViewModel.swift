import Foundation
import Observation

/// One read-only title card. `title` is display-ready: a blank note title is already replaced by its label.
struct NoteTitleItem: Equatable, Identifiable {
    let id: String
    let title: String
    var body: String?
    /// False for a read-only note: its options open, but Archive is disabled.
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

/// The note options sheet and the archive request it starts. `nil` on the model means no note action is active.
enum HomeNoteAction: Equatable {
    /// The options sheet for a visible note; Archive is enabled only for an editable note.
    case options(NoteTitleItem)
    /// The sheet stays open while the archive request is in flight; Archive shows progress.
    case archiving(NoteTitleItem)
    /// The archive was not applied; the error is shown over Home and the note is unchanged.
    case archiveFailed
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
    /// The active note action; `nil` when the options sheet and the error are both closed.
    private(set) var noteAction: HomeNoteAction?

    @ObservationIgnored private let identity: SessionIdentity
    @ObservationIgnored private let repository: NoteTitleRepository
    @ObservationIgnored private let archiver: NoteArchiving
    @ObservationIgnored private let onSessionEnded: (SessionIdentity) -> Void
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var archiveTask: Task<Void, Never>?
    @ObservationIgnored private var requestID = 0
    @ObservationIgnored private var titles: [NoteTitle] = []

    init(
        identity: SessionIdentity,
        repository: NoteTitleRepository,
        archiver: NoteArchiving,
        onSessionEnded: @escaping (SessionIdentity) -> Void
    ) {
        self.identity = identity
        self.repository = repository
        self.archiver = archiver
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

    /// Opens the options sheet for a visible note. Nothing opens while another note action is active.
    func openNoteOptions(_ noteID: String) {
        guard noteAction == nil, case .loaded(let items) = state,
              let item = items.first(where: { $0.id == noteID }) else { return }
        noteAction = .options(item)
    }

    /// Scrim and back dismiss the sheet, except while its archive request is in flight. A sheet that closes because
    /// the archive failed also reports a dismissal; that must leave the error in place.
    func dismissNoteOptions() {
        guard case .options = noteAction else { return }
        noteAction = nil
    }

    func dismissArchiveFailure() {
        if noteAction == .archiveFailed { noteAction = nil }
    }

    /// Sends one archive request for the open note. The note leaves Home only when the server merges it.
    func archiveNote() {
        guard case .options(let item) = noteAction, item.editable,
              let note = titles.first(where: { $0.id == item.id }), note.editable else { return }
        noteAction = .archiving(item)
        let request = requestID
        archiveTask?.cancel()
        archiveTask = Task { [archiver, identity] in
            let outcome: Result<NoteArchiveOutcome, NoteTitleError>
            do {
                outcome = .success(try await archiver.archive(note, for: identity))
            } catch let error as NoteTitleError {
                outcome = .failure(error)
            } catch {
                outcome = .failure(.unavailable)
            }
            self.finishArchive(outcome, request: request)
        }
    }

    private func startLoad() {
        loadTask?.cancel()
        archiveTask?.cancel()
        requestID += 1
        let request = requestID
        folders = []
        titles = []
        allNotesCount = 0
        selectedFolderID = nil
        noteAction = nil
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

    private func finishArchive(_ outcome: Result<NoteArchiveOutcome, NoteTitleError>, request: Int) {
        guard request == requestID, !Task.isCancelled else { return }
        switch outcome {
        case .success(.archived(let noteID)):
            removeNote(noteID)
            noteAction = nil
        case .success(.failed), .failure(.unavailable):
            noteAction = .archiveFailed
        case .failure(.sessionChanged):
            // The owner replaces this model for the new session.
            noteAction = nil
        case .failure(.sessionEnded):
            noteAction = nil
            onSessionEnded(identity)
        }
    }

    /// Drops the archived note and lowers the counts of the folders that held it, so Home matches the server.
    private func removeNote(_ noteID: String) {
        guard let removed = titles.first(where: { $0.id == noteID }) else { return }
        titles.removeAll { $0.id == noteID }
        folders = folders.map { folder in
            guard removed.folderIds.contains(folder.id) else { return folder }
            return FolderPreview(
                id: folder.id,
                name: folder.name,
                updatedAt: folder.updatedAt,
                noteCount: folder.noteCount - 1
            )
        }
        allNotesCount = titles.count
        state = .loaded(visibleItems())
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
            NoteTitleItem(
                id: $0.id,
                title: $0.title ?? String(localized: "home_untitled_note_label"),
                body: $0.body,
                editable: $0.editable
            )
        }
    }
}
