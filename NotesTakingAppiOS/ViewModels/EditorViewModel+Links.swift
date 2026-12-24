/// Note links: the picker opens over the editor, and the picked note becomes a link in one undo step.
extension EditorViewModel {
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
        history.record(old: state.body, before: state.selection, new: body, after: selection, pasted: true)
        history.breakTypingRun()
        state.replaceToken += 1
        edit(title: state.title, body: body, change: BodyChange(selection: selection, typingOverride: nil))
    }
}
