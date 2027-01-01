import Foundation

/// Code blocks. A note that holds one is edited one part at a time: each text run and each block has its own field.
extension EditorViewModel {
    /// Whether the cursor is in code, where only Undo and Redo work.
    var selectionInCode: Bool { state.body.code(containing: state.selection.start) != nil }

    /// The tools that format text or add to it.
    var textToolsEnabled: Bool { formatEnabled && !selectionInCode }

    /// The field of `partID` reports its own cursor or selection.
    func partSelectionChanged(_ partID: String, _ selection: TextSelection) {
        guard let part = state.body.parts.first(where: { $0.id == partID }) else { return }
        state.focusedPart = partID
        selectionChanged(shifted(selection, into: part))
    }

    /// The field of `partID` committed `text`; the rest of the body is as it was.
    func partChanged(_ partID: String, text: String, selection: TextSelection, pasted: Bool = false) {
        guard bodyEditingEnabled, let part = state.body.parts.first(where: { $0.id == partID }) else { return }
        state.focusedPart = partID
        let whole = (state.body.text as NSString).replacingCharacters(
            in: NSRange(location: part.start, length: part.end - part.start), with: text
        )
        // An edit can arrive before the field has reported where its cursor was.
        if !part.holds(state.selection.start) || state.selection.end > part.end {
            state.selection = .caret(min(part.start + selection.start, part.end))
        }
        let length = whole.utf16.count
        let moved = TextSelection(start: part.start + selection.start, end: part.start + selection.end)
        bodyChanged(text: whole, selection: moved.clamped(to: length), pasted: pasted)
    }

    private func shifted(_ selection: TextSelection, into part: BodyPart) -> TextSelection {
        let local = selection.clamped(to: part.end - part.start)
        return TextSelection(start: part.start + local.start, end: part.start + local.end)
    }

    /// The cursor or selection as the field of `part` has it; `nil` when it is in another part.
    func selection(in part: BodyPart) -> TextSelection? {
        guard part.holds(state.selection.start), state.selection.end <= part.end else { return nil }
        return TextSelection(start: state.selection.start - part.start, end: state.selection.end - part.start)
    }

    /// The Code or Mermaid tile: the panel closes and the new block takes the cursor, with the keyboard shown.
    func insertCode(diagram: Bool = false) {
        defer { showBlocksPanel(false) }
        guard formatEnabled else { return }
        let edit = state.body.insertingCodeBlock(state.selection, id: UUID().uuidString, diagram: diagram)
        applyBlockEdit(edit)
        requestKeyboard()
    }

    /// A starter chosen for a diagram. Source the user wrote is replaced only after they confirm it.
    func chooseTemplate(_ template: MermaidTemplate, for id: String) {
        guard formatEnabled, let block = state.body.code(id: id), block.diagram else { return }
        if MermaidTemplate.replaceableWithoutAsking(state.body.codeText(block)) {
            replaceSource(id, with: template.source)
        } else {
            state.pendingTemplate = PendingTemplate(block: id, template: template)
        }
    }

    func confirmTemplate() {
        guard let pending = state.pendingTemplate else { return }
        state.pendingTemplate = nil
        if formatEnabled { replaceSource(pending.block, with: pending.template.source) }
    }

    func cancelTemplate() { state.pendingTemplate = nil }

    /// One undo step of its own.
    private func replaceSource(_ id: String, with source: String) {
        guard let edit = state.body.replacingBlockSource(id, with: source) else { return }
        applyBlockEdit(edit)
    }

    func removeCode(_ id: String) {
        state.codeSheet = nil
        guard formatEnabled, let edit = state.body.removingCodeBlock(id) else { return }
        applyBlockEdit(edit)
        state.focusedPart = nil
    }

    /// A tap on the empty space above or below a block where no text line is.
    func startBodyLine(before id: String) { startBodyLine(state.body.insertingBodyLine(before: id)) }

    func startBodyLine(after id: String) { startBodyLine(state.body.insertingBodyLine(after: id)) }

    private func startBodyLine(_ edit: BodyEdit?) {
        guard formatEnabled, let edit else { return }
        applyBlockEdit(edit)
        requestKeyboard()
    }

    /// Backspace before a part's first character. `true` when it did something in place of the field.
    func backspaceAtPartStart(_ partID: String) -> Bool {
        guard bodyEditingEnabled, let part = state.body.parts.first(where: { $0.id == partID }),
              let edit = state.body.backspaceAtPartStart(state.selection), part.holds(state.selection.start) else {
            return false
        }
        applyBlockEdit(edit)
        return true
    }

    /// Forward Delete at a part's end. `true` when it did something in place of the field.
    func deleteForwardAtPartEnd(_ partID: String) -> Bool {
        guard bodyEditingEnabled, let part = state.body.parts.first(where: { $0.id == partID }),
              part.holds(state.selection.start),
              let edit = state.body.deletingForwardAtPartEnd(state.selection) else { return false }
        applyBlockEdit(edit)
        return true
    }

    /// Opening the sheet closes the keyboard, and it stays closed afterwards.
    func showCodeLanguages(_ id: String) {
        guard formatEnabled else { return }
        state.languageSheet = id
    }

    func dismissCodeLanguages() { state.languageSheet = nil }

    /// The language the user picked for a block; choosing the one it has changes nothing.
    func chooseLanguage(_ language: CodeLanguage, for id: String) {
        state.languageSheet = nil
        guard formatEnabled, let text = state.body.settingCodeLanguage(id, language.rawValue) else { return }
        applyBlockEdit(BodyEdit(text: text, selection: state.selection))
    }

    /// Opening the sheet closes the keyboard, and it stays closed afterwards.
    func showCodeOptions(_ id: String) { state.codeSheet = id }

    func dismissCodeOptions() { state.codeSheet = nil }

    /// The body the code cards on screen come from: the kept draft while it is shown.
    var shownBody: StyledText {
        state.conflict == .draft ? state.draftText?.styledBody ?? .empty : state.body
    }

    func codeText(_ id: String) -> String? { shownBody.code(id: id).map(shownBody.codeText) }

    /// The text reached the pasteboard: the card says so for a moment and it is announced once.
    func codeCopied(_ id: String, showingFor duration: Duration = .seconds(2)) {
        state.codeSheet = nil
        state.copiedBlock = id
        onAnnouncement?(.codeCopied)
        copiedDelay?.cancel()
        copiedDelay = Task {
            try? await Task.sleep(for: duration)
            if !Task.isCancelled { state.copiedBlock = nil }
        }
    }

    /// Keeps the colors of the shown code blocks up to date, without typing ever waiting for it: while a block is
    /// being colored, later changes are picked up by the same pass when it gets to them.
    func highlightShownCode() {
        guard highlighting == nil, staleRange() != nil else { return }
        highlighting = Task {
            while let range = staleRange() {
                let code = shownBody.codeText(range)
                let language = CodeLanguage(stored: range.language)
                // Code that cannot be colored is kept with no ranges, so it is shown plain and not tried again.
                let tokens = await highlighter.highlight(code, language: language) ?? []
                state.highlights[range.id] = CodeHighlight(code: code, language: language, tokens: tokens)
            }
            highlighting = nil
        }
    }

    /// The first shown block whose colors do not match its code and language.
    private func staleRange() -> CodeRange? {
        let body = shownBody
        return body.codes.first { range in
            if range.diagram { return false }
            let known = state.highlights[range.id]
            return known?.language != CodeLanguage(stored: range.language)
                || known?.code.utf16.elementsEqual(body.codeText(range).utf16) != true
        }
    }

    /// The ranges to draw over a block's code.
    func codeTokens(_ id: String, over code: String) -> [CodeToken] {
        state.highlights[id]?.tokens(for: code) ?? []
    }

    /// Asks the screen to open the keyboard on the part that holds the cursor.
    private func requestKeyboard() {
        state.focusedPart = state.body.part(containing: state.selection.start)?.id
        // A cursor that moves into a diagram shows its source, which is where the field is.
        if let id = state.focusedPart { state.diagrams.chosen[id] = nil }
        state.keyboardRequest += 1
    }

    /// One undo step that adds or removes a block or a line beside one.
    private func applyBlockEdit(_ edit: BodyEdit) {
        guard edit.text != state.body else {
            selectionChanged(edit.selection)
            return
        }
        history.record(old: state.body, before: state.selection, new: edit.text, after: edit.selection, pasted: true)
        history.breakTypingRun()
        self.edit(title: state.title, body: edit.text,
                  change: BodyChange(selection: edit.selection, typingOverride: nil))
        if state.focusedPart != nil {
            state.focusedPart = state.body.part(containing: state.selection.start)?.id
        }
    }
}
