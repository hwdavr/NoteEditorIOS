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
        if formatEnabled { applyItems(state.body.settingBlockType(state.selection, to: type)) }
        showBlocksPanel(false)
    }

    /// The touched lines become items, or plain lines when all of them are items.
    func toggleChecklist() {
        guard formatEnabled else { return }
        applyItems(state.body.togglingChecklist(state.selection))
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

    /// Enter in a blank item, or Backspace at an item's start: the item ends, and the field shows the model's text
    /// again because the typed change is not made. `false` for any other change.
    func endItem(text: String, selection: TextSelection) -> Bool {
        guard let body = state.body.endingBlock(state.selection, newText: text, newSelection: selection) else {
            return false
        }
        state.replaceToken += 1
        applyItems(body)
        return true
    }

    /// The text and the selection stay as they are.
    private func applyItems(_ body: StyledText) {
        guard body != state.body else { return }
        history.record(old: state.body, before: state.selection, new: body, after: state.selection)
        let change = BodyChange(selection: state.selection, typingOverride: state.typingOverride)
        edit(title: state.title, body: body, change: change)
    }
}
