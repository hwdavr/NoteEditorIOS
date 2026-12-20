/// The caret and typing marks that go with a changed body.
struct BodyChange: Equatable, Sendable {
    let selection: TextSelection
    let typingOverride: MarkSet?
}

/// Inline formatting: text edits derive their marks from the domain model, and a format change is an ordinary edit
/// (autosave, draft, status) except a toggle at a cursor, which only sets the marks for the next typing.
extension EditorViewModel {
    /// Marks may change only in a note that can be edited and is not being recovered from a conflict.
    var formatEnabled: Bool {
        editable && state.phase == .ready && state.conflict == nil && !leaving
    }

    /// Text may still be typed over the shown latest version after a conflict; the first edit adopts it.
    private var bodyEditingEnabled: Bool {
        editable && state.phase == .ready && (state.conflict == nil || state.conflict == .latest) && !leaving
    }

    /// The marks the format row shows as on: those new typing would take, or those every selected character carries.
    var activeMarks: MarkSet {
        state.body.activeMarks(selection: state.selection, typingOverride: state.typingOverride)
    }

    /// The text of the conflicting draft; copied without marks.
    var draftPlainText: String { state.draftText?.body ?? "" }

    /// Puts `body` on screen as the new baseline: the field resets to it and the cursor moves to its end.
    func replaceBody(_ body: StyledText) {
        history.clear()
        state.body = body
        state.selection = .caret(body.length)
        state.typingOverride = nil
        state.replaceToken += 1
    }

    /// The text field committed `text` with `selection` after a change; the marks follow the edit.
    func bodyChanged(text: String, selection: TextSelection, pasted: Bool = false) {
        guard bodyEditingEnabled else { return }
        let result = state.body.applyingEdit(
            newText: text, oldSelection: state.selection, newSelection: selection,
            typingOverride: state.typingOverride
        )
        applyBody(result.text, selection: selection, typingOverride: result.typingOverride, pasted: pasted)
    }

    /// A body given as plain text only, with no selection to go by.
    func setBody(_ value: String) {
        let result = state.body.applyingTextOnlyEdit(newText: value, typingOverride: state.typingOverride)
        applyBody(result.edit.text, selection: result.selection, typingOverride: result.edit.typingOverride)
    }

    /// Moving the selection without changing the text drops the marks set for new typing.
    func selectionChanged(_ selection: TextSelection) {
        guard selection != state.selection else { return }
        history.breakTypingRun()
        state.selection = selection
        state.typingOverride = nil
    }

    func toggle(_ mark: Mark) {
        guard formatEnabled else { return }
        let result = state.body.toggling(mark, selection: state.selection, typingOverride: state.typingOverride)
        applyFormat(result)
    }

    /// Body: removes the marks of the selection, or makes new typing at a cursor plain.
    func clearFormatting() {
        guard formatEnabled else { return }
        applyFormat(state.body.clearing(selection: state.selection))
    }

    private func applyFormat(_ result: StyledEdit) {
        if state.selection.isCollapsed {
            state.typingOverride = result.typingOverride
        } else {
            applyBody(result.text, selection: state.selection, typingOverride: nil)
        }
    }

    private func applyBody(
        _ body: StyledText, selection: TextSelection, typingOverride: MarkSet?, pasted: Bool = false
    ) {
        guard bodyEditingEnabled else { return }
        guard body != state.body else {
            selectionChanged(selection)
            return
        }
        history.record(old: state.body, before: state.selection, new: body, after: selection, pasted: pasted)
        edit(title: state.title, body: body, change: BodyChange(selection: selection, typingOverride: typingOverride))
    }

    var canUndo: Bool { formatEnabled && history.canUndo }
    var canRedo: Bool { formatEnabled && history.canRedo }

    func undo() { replayHistory(forward: false) }
    func redo() { replayHistory(forward: true) }

    private func replayHistory(forward: Bool) {
        guard formatEnabled else { return }
        let body = state.body
        guard let (result, selection) = forward ? history.redo(body) : history.undo(body) else { return }
        edit(title: state.title, body: result, change: BodyChange(selection: selection, typingOverride: nil))
    }

    func openFormatRow() {
        guard formatEnabled else { return }
        state.formatRowOpen = true
    }

    func collapseFormatRow() { state.formatRowOpen = false }
}
