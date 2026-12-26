/// What the top bar shows between Back and More; one at a time.
enum EditorStatus: Equatable, Sendable {
    case none, saving, pendingSync, readOnly, editingUnavailable

    /// A settled status is announced once; Saving… and no status are not.
    var isSettled: Bool { self != .none && self != .saving }
}

/// A one-off spoken message; the view posts it with the platform's accessibility API.
enum EditorAnnouncement: Equatable, Sendable {
    case status(EditorStatus)
    case draftBanner
    case codeCopied
}

/// Everything the presentation of the status and the draft banner depends on.
struct EditorPresentationInput: Equatable, Sendable {
    var phase: EditorState.Phase
    var access: EditorInitialNote.Access
    var saveStatus: EditorState.SaveStatus
    var conflict: EditorState.Conflict?
    var keptDraft: Bool
    var leaveError: Bool
    var saveError: Bool
    var sheetOpen: Bool
}

struct EditorPresentation: Equatable, Sendable {
    var status = EditorStatus.none
    var showsBanner = false

    init() {}

    /// The first matching row wins: nothing while loading, failing, recovering or behind a dialog or sheet; then
    /// the access statuses; then the draft-not-saved banner; then the write progress.
    init(_ input: EditorPresentationInput) {
        guard input.phase == .ready, input.conflict == nil, !input.keptDraft, !input.leaveError,
              !input.saveError, !input.sheetOpen else { return }
        switch input.access {
        case .readOnly: status = .readOnly
        case .unsupported: status = .editingUnavailable
        case .editable:
            switch input.saveStatus {
            case .error: showsBanner = true
            case .writing: status = .saving
            case .saved: status = .pendingSync
            case .none: break
            }
        }
    }
}

extension EditorViewModel {
    var presentation: EditorPresentation { presentation(sheetOpen: state.more || actionRunning) }

    private func presentation(sheetOpen: Bool) -> EditorPresentation {
        EditorPresentation(EditorPresentationInput(
            phase: state.phase, access: note.access, saveStatus: state.status, conflict: state.conflict,
            keptDraft: sync.kept != nil, leaveError: state.leaveError, saveError: state.saveError,
            sheetOpen: sheetOpen
        ))
    }

    var topBarStatus: EditorStatus { presentation.status }
    var showsDraftBanner: Bool { presentation.showsBanner }

    /// Emits the one-off announcement for what just became visible; called after every state change. Opening a
    /// sheet hides the status without ending it, so closing the sheet does not announce it again.
    func presentationChanged() {
        let current = presentation(sheetOpen: false)
        defer { announced = current }
        guard current != announced else { return }
        if current.showsBanner, !announced.showsBanner {
            onAnnouncement?(.draftBanner)
        } else if current.status != announced.status, current.status.isSettled {
            onAnnouncement?(.status(current.status))
        }
    }
}
