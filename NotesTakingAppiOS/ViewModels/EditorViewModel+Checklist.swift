/// Checklist items: the tool converts lines, a checkbox ticks, and Enter or Backspace can end an item. Each change is
/// one undo step.
extension EditorViewModel {
    /// The Checklist tool shows as active while every line the cursor or selection touches is an item.
    var checklistActive: Bool { formatEnabled && state.body.isChecklist(state.selection) }

    /// A note that stops being changeable has no panel to offer.
    var blocksPanelShown: Bool { state.blocksPanelOpen && formatEnabled }

    func showBlocksPanel(_ shown: Bool) { state.blocksPanelOpen = shown }

    /// A tile of the blocks panel: every touched line takes the type, or becomes body text, and the panel closes.
    func setBlockType(_ type: BlockType?) {
        if textToolsEnabled { applyItems(state.body.settingBlockType(state.selection, to: type)) }
        showBlocksPanel(false)
    }

    /// The touched lines become items, or plain lines when all of them are items.
    func toggleChecklist() {
        guard textToolsEnabled else { return }
        applyItems(state.body.togglingChecklist(state.selection))
    }

    /// A toggle's arrow. A note that cannot be changed opens and closes on screen only. The cursor leaves lines that
    /// are about to be hidden.
    func toggleOpen(at lineStart: Int) {
        let body = state.body.togglingOpen(at: lineStart)
        let selection = body.outOfHiddenLines(state.selection)
        guard formatEnabled else {
            state.body = body
            state.selection = selection
            return
        }
        applyItems(body, selection: selection)
    }

    /// An edit that would delete or join hidden text opens the toggle and is not made.
    func revealInstead(text: String, selection: TextSelection) -> Bool {
        showInstead(state.body.revealingInstead(state.selection, newText: text, newSelection: selection))
    }

    func toggleTick(at lineStart: Int) {
        guard formatEnabled else { return }
        applyItems(state.body.togglingTick(at: lineStart))
    }

    /// Backspace before the note's first character, which changes no text. `false` when there was no item to end.
    func backspaceAtStart() -> Bool {
        guard bodyEditingEnabled, let body = state.body.endingBlockAtStart(state.selection) else { return false }
        applyItems(body)
        return true
    }

    /// Enter in a blank item, or Backspace at an item's start: the item ends and the typed change is not made. `false`
    /// for any other change.
    func endItem(text: String, selection: TextSelection) -> Bool {
        showInstead(state.body.endingBlock(state.selection, newText: text, newSelection: selection))
    }

    /// Shows `body` in place of a typed change, so the field shows the model's text again. `false` when there is none.
    private func showInstead(_ body: StyledText?) -> Bool {
        guard let body else { return false }
        state.replaceToken += 1
        applyItems(body)
        return true
    }

    /// The text stays as it is, and so does the selection unless one is given. A change never leaves the cursor in
    /// hidden lines.
    private func applyItems(_ changed: StyledText, selection: TextSelection? = nil) {
        let after = selection ?? state.selection
        let body = changed.revealing(after)
        guard body != state.body else { return }
        history.record(old: state.body, before: state.selection, new: body, after: after)
        let change = BodyChange(selection: after, typingOverride: state.typingOverride)
        edit(title: state.title, body: body, change: change)
    }
}
