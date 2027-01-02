import Foundation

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
    var bodyEditingEnabled: Bool {
        editable && state.phase == .ready && (state.conflict == nil || state.conflict == .latest) && !leaving
    }

    /// The marks the format row shows as on: those new typing would take, or those every selected character carries.
    var activeMarks: MarkSet {
        state.body.activeMarks(selection: state.selection, typingOverride: state.typingOverride)
    }

    /// The text of the conflicting draft; copied without marks.
    var draftPlainText: String { state.draftText?.copyText ?? "" }

    /// Puts `body` on screen as the new baseline: the field resets to it and the cursor moves to its end.
    func replaceBody(_ body: StyledText) {
        history.clear()
        state.body = body
        // Not inside a block, where the toolbar would offer nothing.
        state.selection = body.textSelection(body.endOfText)
        dropBookmarkSession(missingFrom: body)
        state.focusedPart = nil
        state.codeSheet = nil
        state.languageSheet = nil
        state.typingOverride = nil
        state.replaceToken += 1
        prepareFormulaRendering(body)
    }

    /// The sources this app can draw.
    func supportedFormulas(among sources: [String]) async -> Set<String> {
        var supported: Set<String> = []
        for source in sources where await formulaService.supports(source) {
            supported.insert(source)
        }
        return supported
    }

    func preparedFormulaRenderModel(_ source: String) -> AnyObject? {
        formulaRenderModels[source]
    }

    func prepareFormulaRendering(_ body: StyledText) {
        guard !body.formulas.isEmpty else {
            formulaRenderModels = [:]
            return
        }
        Task {
            var models: [String: AnyObject] = [:]
            for formula in body.formulas {
                let preparation = await formulaService.prepareForRendering(formula.source)
                if preparation.isSupported, let model = preparation.renderModel {
                    models[formula.source] = model
                }
            }
            guard state.body.formulas == body.formulas else { return }
            formulaRenderModels = models
            state.formulaRenderRevision += 1
        }
    }

    /// The text field committed `text` with `selection` after a change; the marks follow the edit.
    func bodyChanged(text: String, selection: TextSelection, pasted: Bool = false) {
        guard bodyEditingEnabled, !revealInstead(text: text, selection: selection),
              pasted || !endItem(text: text, selection: selection) else { return }
        let result = state.body.applyingEdit(
            newText: text, oldSelection: state.selection, newSelection: selection,
            typingOverride: state.typingOverride, pasted: pasted
        )
        applyBody(result.text, selection: selection, typingOverride: result.typingOverride, pasted: pasted)
    }

    func openFormula(editingOffset: Int? = nil) {
        guard formatEnabled, editingOffset != nil || !selectionInCode, state.formulaSheet == nil else { return }
        guard let editingOffset else {
            state.formulaSheet = FormulaSheetState(source: "", selection: state.selection, editingOffset: nil)
            return
        }
        guard let formula = state.body.formulas.first(where: { $0.offset == editingOffset }) else { return }
        formulaValidationGeneration &+= 1
        let generation = formulaValidationGeneration
        Task {
            let preparation = await formulaService.prepareForRendering(formula.source)
            guard preparation.isSupported, formatEnabled, state.formulaSheet == nil,
                  generation == formulaValidationGeneration, state.body.formulas.contains(formula) else { return }
            state.formulaSheet = FormulaSheetState(
                source: formula.source, selection: state.selection, editingOffset: editingOffset, validation: .valid,
                preview: FormulaPreview(preparation, source: formula.source)
            )
        }
    }

    func formulaSourceChanged(_ source: String) {
        guard var sheet = state.formulaSheet else { return }
        formulaValidationGeneration &+= 1
        let generation = formulaValidationGeneration
        sheet.source = source
        sheet.validation = source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .empty : .checking
        // While the check runs the last preview stays, so typing does not make it flicker.
        if sheet.validation == .empty {
            sheet.preview = .empty
        } else if case .empty = sheet.preview {
            sheet.preview = .pending
        }
        state.formulaSheet = sheet
        guard sheet.validation != .empty else { return }
        Task {
            let preparation = await formulaService.prepareForRendering(source)
            guard generation == formulaValidationGeneration, var current = state.formulaSheet,
                  current.source == source else { return }
            current.validation = preparation.isSupported ? .valid : .invalid
            current.preview = FormulaPreview(preparation, source: source)
            state.formulaSheet = current
        }
    }

    func cancelFormula() {
        formulaValidationGeneration &+= 1
        state.formulaSheet = nil
    }

    func confirmFormula() {
        guard formatEnabled, let sheet = state.formulaSheet, sheet.validation == .valid else { return }
        let original = sheet.editingOffset.flatMap { offset in state.body.formulas.first { $0.offset == offset } }
        guard sheet.editingOffset == nil || original != nil else { return }
        let payload: String
        do { payload = try formulaService.payload(source: sheet.source, original: original?.originalPayload) }
        catch {
            state.formulaSheet?.validation = .invalid
            state.formulaSheet?.preview = .source(sheet.source)
            return
        }
        let result: (StyledText, TextSelection)
        if let original {
            result = (state.body.updatingFormula(offset: original.offset, source: sheet.source, payload: payload),
                      sheet.selection)
        } else {
            result = state.body.insertingFormula(selection: sheet.selection, source: sheet.source, payload: payload)
        }
        formulaValidationGeneration &+= 1
        state.formulaSheet = nil
        if result.0 != state.body {
            applyBody(result.0, selection: result.1, typingOverride: nil)
            state.replaceToken += 1
        }
    }

    /// A body given as plain text only, with no selection to go by.
    func setBody(_ value: String) {
        let result = state.body.applyingTextOnlyEdit(newText: value, typingOverride: state.typingOverride)
        applyBody(result.edit.text, selection: result.selection, typingOverride: result.edit.typingOverride)
    }

    /// Moving the selection without changing the text drops the marks set for new typing.
    func selectionChanged(_ selection: TextSelection) {
        let selection = state.body.inOnePart(selection)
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
        let body = body == state.body ? body : body.revealing(selection)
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
        let cursor = result.textSelection(selection)
        edit(title: state.title, body: result, change: BodyChange(selection: cursor, typingOverride: nil))
        if state.focusedPart != nil {
            state.focusedPart = result.part(containing: selection.start)?.id
            if let id = state.focusedPart { state.diagrams.chosen[id] = nil }
        }
    }

    func openFormatRow() {
        guard formatEnabled else { return }
        state.formatRowOpen = true
    }

    func collapseFormatRow() { state.formatRowOpen = false }
}
