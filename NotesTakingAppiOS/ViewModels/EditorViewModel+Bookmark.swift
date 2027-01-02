import Foundation

/// The address being added or edited. `target` is the bookmark being edited; `focus` is where the body had the cursor
/// when Add was chosen, `nil` when it had none.
struct BookmarkSession: Equatable, Sendable {
    let target: String?
    var draft: String
    var focus: Int?
    /// The submission whose page is being looked up; the address is locked until it ends.
    var lookup: UUID?

    var isLookingUp: Bool { lookup != nil }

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

    func setBookmarkDraft(_ draft: String) {
        if state.bookmarkSession?.isLookingUp == false { state.bookmarkSession?.draft = draft }
    }

    /// The unfinished address is discarded, and a lookup for it ends.
    func cancelBookmark() {
        bookmarkLookup?.cancel()
        state.bookmarkSession = nil
    }

    /// The unfinished address stays; a lookup for it ends and is not started again.
    func retireBookmarkLookup() {
        bookmarkLookup?.cancel()
        state.bookmarkSession?.lookup = nil
    }

    func endSession() {
        retireBookmarkLookup()
        onSessionEnded()
    }

    /// One submission makes at most one edit. A new or changed HTTPS address waits for its page first.
    func saveBookmark() {
        guard formatEnabled, let session = state.bookmarkSession, !session.isLookingUp,
              let address = session.address else { return }
        // An unchanged address keeps its details, runs no lookup and makes no step of history.
        if let target = session.target, let range = state.body.bookmark(id: target),
           state.body.codeText(range) == address {
            state.bookmarkSession = nil
            return
        }
        guard let pageDetails, pageDetails.canLookUp(address) else {
            commitBookmark(session, address: address, details: .hostOnly(address))
            return
        }
        let submission = UUID()
        state.bookmarkSession?.lookup = submission
        bookmarkLookup = Task { [weak self] in
            let page = await pageDetails(address)
            self?.finishBookmarkLookup(submission, address: address, page: page)
        }
    }

    /// A result counts only while its submission is still waiting and the note can still be changed.
    private func finishBookmarkLookup(_ submission: UUID, address: String, page: PageDetails?) {
        guard !Task.isCancelled, let session = state.bookmarkSession, session.lookup == submission else { return }
        guard formatEnabled else {
            retireBookmarkLookup()
            return
        }
        let host = BookmarkDetails.hostOnly(address)
        commitBookmark(session, address: address, details: BookmarkDetails(
            title: page?.title ?? host.title, description: page?.description ?? host.description
        ))
    }

    private func commitBookmark(_ session: BookmarkSession, address: String, details: BookmarkDetails) {
        state.bookmarkSession = nil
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
