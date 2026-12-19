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

    /// The marks the format row shows as on: those new typing would take, or those every selected character carries.
    var activeMarks: MarkSet {
        state.body.activeMarks(selection: state.selection, typingOverride: state.typingOverride)
    }

    /// The text of the conflicting draft; copied without marks.
    var draftPlainText: String { state.draftText?.body ?? "" }

    /// Puts `body` on screen as the new baseline: the field resets to it and the cursor moves to its end.
    func replaceBody(_ body: StyledText) {
        state.body = body
        state.selection = .caret(body.length)
        state.typingOverride = nil
        state.replaceToken += 1
    }

    /// The text field committed `text` with `selection` after a change; the marks follow the edit.
    func bodyChanged(text: String, selection: TextSelection) {
        let result = state.body.applyingEdit(
            newText: text, oldSelection: state.selection, newSelection: selection,
            typingOverride: state.typingOverride
        )
        edit(title: state.title, body: result.text,
             change: BodyChange(selection: selection, typingOverride: result.typingOverride))
    }

    /// A body given as plain text only, with no selection to go by.
    func setBody(_ value: String) {
        let result = state.body.applyingTextOnlyEdit(newText: value, typingOverride: state.typingOverride)
        edit(title: state.title, body: result.edit.text,
             change: BodyChange(selection: result.selection, typingOverride: result.edit.typingOverride))
    }

    /// Moving the selection without changing the text drops the marks set for new typing.
    func selectionChanged(_ selection: TextSelection) {
        guard selection != state.selection else { return }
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
            edit(title: state.title, body: result.text,
                 change: BodyChange(selection: state.selection, typingOverride: nil))
        }
    }

    func openFormatRow() {
        guard formatEnabled else { return }
        state.formatRowOpen = true
    }

    func collapseFormatRow() { state.formatRowOpen = false }
}
