/// Why a link's target did not open: it can no longer be opened, or it could not be checked.
enum LinkNotice { case unavailable, unreachable }

/// Note links: the picker opens over the editor, the picked note becomes a link, and a link can be opened or removed.
/// A change of links is one undo step.
extension EditorViewModel {
    /// The link the cursor is in, offered for Open and Remove while the note can be changed.
    var linkAtCursor: LinkSpan? {
        guard formatEnabled, state.selection.isCollapsed else { return nil }
        return state.body.link(at: state.selection.start)
    }

    /// Link needs an editable note and a place a link can go: one line, no formula or other link in the range.
    var linkEnabled: Bool { formatEnabled && state.body.canLink(state.selection) }

    func openLinkPicker() {
        guard linkEnabled, state.linkPicker == nil, let linkCandidates else { return }
        state.linkPicker = LinkPickerViewModel(
            currentNoteId: note.id, currentTitle: state.title, loadCandidates: linkCandidates,
            onSessionEnded: onSessionEnded
        )
    }

    func closeLinkPicker() {
        state.linkPicker = nil
    }

    /// The selected text becomes the link, or `title` is inserted at the cursor as one.
    func insertLink(targetId: String, title: String) {
        state.linkPicker = nil
        guard linkEnabled else { return }
        let (body, selection) = state.body.insertingLink(selection: state.selection, title: title, targetId: targetId)
        applyLinks(body, selection: selection)
    }

    /// The label and its marks stay; only the link goes.
    func removeLink() {
        guard let link = linkAtCursor else { return }
        applyLinks(state.body.removingLink(at: link.start), selection: state.selection)
    }

    /// A target is checked before leaving the note, so a lost one is reported where the link is.
    func openLink(_ targetId: String) async {
        guard let loader, !openingLink else { return }
        openingLink = true
        defer { openingLink = false }
        do {
            _ = try await loader(id: targetId)
            guard !leaving else { return }
            onOpenNote(targetId)
        } catch EditorNoteError.notFound {
            state.linkNotice = .unavailable
        } catch EditorNoteError.sessionEnded {
            onSessionEnded()
        } catch EditorNoteError.sessionChanged {
            // The app is already leaving this account's screens.
        } catch {
            state.linkNotice = .unreachable
        }
    }

    func dismissLinkNotice() {
        state.linkNotice = nil
    }

    private func applyLinks(_ body: StyledText, selection: TextSelection) {
        let body = body.revealing(selection)
        history.record(old: state.body, before: state.selection, new: body, after: selection, pasted: true)
        history.breakTypingRun()
        state.replaceToken += 1
        edit(title: state.title, body: body, change: BodyChange(selection: selection, typingOverride: nil))
    }
}
