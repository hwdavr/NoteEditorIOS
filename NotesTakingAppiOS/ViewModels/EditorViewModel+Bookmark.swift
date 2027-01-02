import Foundation

/// The address being added or edited. `target` is the bookmark being edited; `focus` is where the body had the cursor
/// when Add was chosen, `nil` when it had none.
struct BookmarkSession: Equatable, Sendable {
    let target: String?
    var draft: String
    var focus: Int?

    /// What Save would store; `nil` while it cannot.
    var address: String? { BookmarkAddress.accepted(draft) }

    var showsError: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && address == nil }
}

enum BookmarkPrompt: Equatable, Sendable {
    case actions(String)
    case confirmDelete(String)
    case browserError
}

extension EditorViewModel {
    /// Nothing is added inside code; a bookmark has no field, so a cursor left at one does not stop Add.
    var addEnabled: Bool {
        guard formatEnabled else { return false }
        guard let range = state.body.code(containing: state.selection.start) else { return true }
        return range.bookmark != nil
    }

    /// The address editor, while the note can still be changed.
    var addressSession: BookmarkSession? { formatEnabled ? state.bookmarkSession : nil }

    func holdBodyFocus(_ focused: Bool) { state.heldFocus = focused ? state.selection.start : nil }

    func addBookmark() {
        guard formatEnabled else { return }
        showBlocksPanel(false)
        state.bookmarkSession = BookmarkSession(target: nil, draft: "", focus: state.heldFocus)
    }

    func setBookmarkDraft(_ draft: String) { state.bookmarkSession?.draft = draft }

    /// The unfinished address is discarded.
    func cancelBookmark() { state.bookmarkSession = nil }

    func saveBookmark() {
        guard formatEnabled, let session = state.bookmarkSession, let address = session.address else { return }
        state.bookmarkSession = nil
        let details = BookmarkDetails.hostOnly(address)
        // An unchanged address keeps its details and makes no step of history.
        let edit = if let target = session.target {
            state.body.settingBookmark(target, address: address, details: details)
        } else {
            state.body.insertingBookmark(at: session.focus, id: UUID().uuidString, address: address, details: details)
        }
        if let edit { applyBlockEdit(edit) }
    }

    func showBookmarkActions(_ id: String) {
        guard canChangeBookmark(id) else { return }
        state.bookmarkPrompt = .actions(id)
    }

    func editBookmark(_ id: String) {
        state.bookmarkPrompt = nil
        guard canChangeBookmark(id), let range = state.body.bookmark(id: id) else { return }
        state.bookmarkSession = BookmarkSession(target: id, draft: state.body.codeText(range))
    }

    func requestDeleteBookmark(_ id: String) {
        state.bookmarkPrompt = canChangeBookmark(id) ? .confirmDelete(id) : nil
    }

    func confirmDeleteBookmark() {
        guard case .confirmDelete(let id) = state.bookmarkPrompt else { return }
        state.bookmarkPrompt = nil
        guard formatEnabled, let edit = state.body.removingCodeBlock(id) else { return }
        applyBlockEdit(edit)
        state.focusedPart = nil
    }

    func dismissBookmarkPrompt() { state.bookmarkPrompt = nil }

    /// What a tap on a card opens, in any note that shows one. The address is checked again at the tap (AC-028).
    func addressToOpen(_ id: String) -> URL? {
        let body = shownBody
        guard let range = body.bookmark(id: id), let address = BookmarkAddress.accepted(body.codeText(range)) else {
            return nil
        }
        return URL(string: address)
    }

    func bookmarkOpenFailed() { state.bookmarkPrompt = .browserError }

    /// An edit session ends with the bookmark it was changing.
    func dropBookmarkSession(missingFrom body: StyledText) {
        if let target = state.bookmarkSession?.target, body.bookmark(id: target) == nil { state.bookmarkSession = nil }
    }

    private func canChangeBookmark(_ id: String) -> Bool { formatEnabled && state.body.bookmark(id: id) != nil }
}
