import SwiftUI
import Testing
import UIKit
@testable import NotesTakingAppiOS

/// Checklist items through the production `EditorViewModel` and the real text view.
extension NoteEditorFormattingViewModelTests {
    private func checklist(
        _ body: String = "One\nTwo", items: [LineBlock] = [], access: EditorInitialNote.Access = .editable,
        drafts: NECovDraftRepository = NECovDraftRepository(), repo: NECovSyncRepository? = nil
    ) -> EditorViewModel {
        makeModel(note: EditorInitialNote(
            id: "note-1", title: "Plan", body: body, access: access, isNew: false, isFavorite: false,
            version: 1, content: "", bodyBlocks: items
        ), drafts: drafts, repo: repo)
    }

    private func item(_ start: Int, _ checked: Bool = false) -> LineBlock {
        LineBlock(start: start, checked: checked)
    }

    /// note-editor#AC-142 note-editor#AC-143 note-editor#AC-144 note-editor#AC-155
    @Test func checklistToolConvertsTheLineAndBackAsHistorySteps() async {
        let model = checklist()
        await model.load()
        model.selectionChanged(.caret(5))
        #expect(!model.checklistActive)
        model.toggleChecklist()
        #expect(model.state.body.blocks == [item(4)])
        #expect(model.state.selection == .caret(5))
        #expect(model.checklistActive)
        model.toggleChecklist()
        #expect(model.state.body.blocks.isEmpty)
        model.undo()
        #expect(model.state.body.blocks == [item(4)])
        model.undo()
        #expect(model.state.body.blocks.isEmpty)
        #expect(!model.canUndo)
    }

    /// note-editor#AC-161 note-editor#AC-162 document-blocks#AC-002
    @Test func aPanelTileChangesTheTouchedLinesAndClosesThePanel() async {
        let model = checklist()
        await model.load()
        model.selectionChanged(.caret(5))
        model.showBlocksPanel(true)
        #expect(model.blocksPanelShown)
        model.setBlockType(.heading2)
        #expect(!model.blocksPanelShown)
        #expect(model.state.body.blockType(.caret(5)) == .heading2)
        model.setBlockType(nil)
        #expect(model.state.body.blocks.isEmpty)
        model.undo()
        #expect(model.state.body.blocks.count == 1)
    }

    /// note-editor#AC-163
    @Test func aReadOnlyNoteShowsNoPanelAndKeepsItsLines() async {
        let model = checklist(items: [item(0)], access: .readOnly)
        await model.load()
        model.showBlocksPanel(true)
        #expect(!model.blocksPanelShown)
        model.setBlockType(.quote)
        #expect(model.state.body.blocks == [item(0)])
    }

    private func toggle(isOpen: Bool = true) -> LineBlock { LineBlock(start: 0, type: .toggle, isOpen: isOpen) }

    /// note-editor#AC-174 note-editor#AC-180 note-editor#AC-181 note-editor#AC-182
    @Test func closingAToggleIsASavedStepThatMovesTheCursorOut() async {
        let drafts = NECovDraftRepository()
        let model = checklist(items: [toggle()], drafts: drafts)
        await model.load()
        model.selectionChanged(.caret(6))
        model.toggleOpen(at: 0)
        #expect(model.state.body.blocks == [toggle(isOpen: false)])
        #expect(model.state.selection == .caret(3))
        #expect(await settle { await drafts.entries["note-1"]?.bodyBlocks == [self.toggle(isOpen: false)] })
        model.undo()
        #expect(model.state.body.blocks == [toggle()])
        model.redo()
        #expect(model.state.body.blocks == [toggle(isOpen: false)])
    }

    /// note-editor#AC-177
    @Test func enterOnAClosedToggleOpensItAndAddsABodyLine() async {
        let model = checklist(items: [toggle(isOpen: false)])
        await model.load()
        model.selectionChanged(.caret(3))
        model.bodyChanged(text: "One\n\nTwo", selection: .caret(4))
        #expect(model.state.body.text == "One\n\nTwo")
        #expect(model.state.body.blocks == [toggle()])
    }

    /// note-editor#AC-178
    @Test func aDeleteThatReachesHiddenTextOnlyOpensTheToggle() async {
        let model = checklist(items: [toggle(isOpen: false)])
        await model.load()
        model.selectionChanged(.caret(3))
        let token = model.state.replaceToken
        model.bodyChanged(text: "OneTwo", selection: .caret(3))
        #expect(model.state.body.text == "One\nTwo")
        #expect(model.state.body.blocks == [toggle()])
        #expect(model.state.replaceToken > token)
    }

    /// note-editor#AC-179
    @Test func aReadOnlyToggleOpensOnScreenOnly() async {
        let drafts = NECovDraftRepository()
        let model = checklist(items: [toggle(isOpen: false)], access: .readOnly, drafts: drafts)
        await model.load()
        model.toggleOpen(at: 0)
        #expect(model.state.body.blocks == [toggle()])
        #expect(!model.canUndo)
        #expect(await drafts.entries["note-1"] == nil)
    }

    /// note-editor#AC-145 note-editor#AC-156
    @Test func aTickAloneIsStoredInTheDraftAndKeepsTheCursor() async {
        let drafts = NECovDraftRepository()
        let model = checklist(items: [item(0)], drafts: drafts)
        await model.load()
        model.selectionChanged(.caret(6))
        model.toggleTick(at: 0)
        #expect(model.state.selection == .caret(6))
        #expect(await settle { await drafts.entries["note-1"]?.bodyBlocks == [self.item(0, true)] })
    }

    /// note-editor#AC-148
    @Test func aReadOnlyChecklistCannotChange() async {
        let model = checklist(items: [item(0, true)], access: .readOnly)
        await model.load()
        model.toggleTick(at: 0)
        model.toggleChecklist()
        #expect(!model.backspaceAtStart())
        #expect(model.state.body.blocks == [item(0, true)])
        #expect(!model.checklistActive)
    }

    /// note-editor#AC-158
    @Test func aConflictingDraftKeepsItsItems() async {
        let model = checklist(items: [item(0)], repo: NECovSyncRepository(replies: [.conflict]))
        await model.load()
        model.toggleTick(at: 0)
        #expect(await settle { model.state.draftText?.styledBody.blocks == [self.item(0, true)] })
    }

    /// note-editor#AC-174 note-editor#AC-175
    @Test func theRealTextViewGivesHiddenLinesNoRoom() async {
        let model = checklist("One\nTwo\nThree\nEnd", items: [
            toggle(), LineBlock(start: 14, type: .quote)
        ])
        await model.load()
        let field = await LiveField.open(model)
        defer { field.close() }
        func top(of offset: Int) -> CGFloat {
            let view = field.view
            view.layoutIfNeeded()
            let position = view.position(from: view.beginningOfDocument, offset: offset)
            return position.map { view.caretRect(for: $0).minY } ?? 0
        }
        let open = top(of: 14)
        let arrow = field.arrows.first
        #expect(arrow?.frame.size == CGSize(width: 44, height: 32))
        #expect(arrow?.accessibilityValue == "open")
        #expect(arrow?.accessibilityActivate() == true)
        #expect(model.state.body.blocks.first?.isOpen == false)
        await field.update()
        #expect(field.arrows.first?.accessibilityValue == "closed")
        #expect(top(of: 14) < open - 40, "closed \(top(of: 14)), open \(open)")
        #expect(field.view.text == "One\nTwo\nThree\nEnd")
        model.toggleOpen(at: 0)
        await field.update()
        #expect(abs(top(of: 14) - open) < 1)
    }

    /// note-editor#AC-150 note-editor#AC-151 note-editor#AC-152
    @Test func theRealTextViewContinuesAndEndsItems() async {
        let model = checklist("One", items: [item(0, true)])
        await model.load()
        let field = await LiveField.open(model)
        defer { field.close() }
        await field.select(3)

        field.view.insertText("\n")
        await field.update()
        #expect(model.state.body.blocks == [item(0, true), item(4)])

        field.view.insertText("\n")
        await field.update()
        #expect(model.state.body.text == "One\n")
        #expect(field.view.text == "One\n")
        #expect(model.state.body.blocks == [item(0, true)])
        #expect(field.view.selectedRange == NSRange(location: 4, length: 0))

        await field.select(0)
        field.view.deleteBackward()
        await field.update()
        #expect(model.state.body.text == "One\n")
        #expect(model.state.body.blocks.isEmpty)
    }

    /// note-editor#AC-154
    @Test func pastedLinesBecomeItems() async {
        let model = checklist("One", items: [item(0, true)])
        await model.load()
        model.selectionChanged(.caret(3))
        model.bodyChanged(text: "One a\nb", selection: .caret(7), pasted: true)
        #expect(model.state.body.blocks == [item(0, true), item(6)])
    }

    /// note-editor#AC-145 note-editor#AC-149
    @Test func checkboxesSitBesideTheirLinesAndTickWithoutFocus() async throws {
        let model = checklist("Top\nOne\n", items: [item(4), item(8, true)])
        await model.load()
        let field = await LiveField.open(model)
        defer { field.close() }

        let boxes = field.boxes
        #expect(boxes.map(\.accessibilityLabel) == ["One", ""])
        #expect(boxes.map(\.accessibilityValue) == [
            ChecklistBox.accessibilityValue(checked: false), ChecklistBox.accessibilityValue(checked: true)
        ])
        for (box, start) in zip(boxes, [4, 8]) {
            #expect(box.bounds.size == CGSize(width: 44, height: 32))
            let position = try #require(field.view.position(from: field.view.beginningOfDocument, offset: start))
            let caret = field.view.convert(field.view.caretRect(for: position), to: nil)
            let frame = box.convert(box.bounds, to: nil)
            if start == 4 { #expect(abs(frame.midY - caret.midY) < 1, "centre of item \(start)") }
            #expect(abs(caret.minX - frame.maxX) < 2, "text of item \(start) starts at the target's edge")
        }
        #expect(boxes[1].frame.minY - boxes[0].frame.minY >= 31.5)

        #expect(boxes[0].accessibilityActivate())
        await field.update()
        #expect(model.state.body.blocks == [item(4, true), item(8, true)])
        #expect(!field.view.isFirstResponder)
        let drawn = field.view.textStorage.attributes(at: 4, effectiveRange: nil)
        #expect(drawn[.strikethroughStyle] as? Int == NSUnderlineStyle.single.rawValue)
        #expect(model.activeMarks.isEmpty)
    }

    /// note-editor#AC-151
    @Test(arguments: ["", "Top\n", "Top\nOne\n"], ["", "\nEnd"])
    func aBlankItemsCheckboxStaysPutWhenTextIsTyped(_ above: String, _ below: String) async {
        let start = above.utf16.count
        let items = above == "Top\nOne\n" ? [item(4), item(start)] : [item(start)]
        let model = checklist(above + below, items: items)
        await model.load()
        let field = await LiveField.open(model)
        defer { field.close() }
        await field.select(start)
        let blank = field.boxes.last?.frame.minY ?? -1

        field.view.insertText("x")
        await field.update()

        #expect(abs((field.boxes.last?.frame.minY ?? -100) - blank) < 1)
    }

    /// note-editor#AC-148 note-editor#AC-149
    @Test func readOnlyCheckboxesAreDisabled() async throws {
        let model = checklist(items: [item(0, true)], access: .readOnly)
        await model.load()
        let field = await LiveField.open(model)
        defer { field.close() }

        let box = try #require(field.boxes.first)
        #expect(!box.isEnabled)
        #expect(box.accessibilityTraits.contains(.notEnabled))
        #expect(!box.accessibilityActivate())
        #expect(model.state.body.blocks == [item(0, true)])
    }
}

/// The body field on a window, updated by hand from the model as SwiftUI would.
@MainActor
private final class LiveField {
    private let model: EditorViewModel
    private let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
    private let host: UIHostingController<AnyView>

    private init(model: EditorViewModel) {
        self.model = model
        host = UIHostingController(rootView: AnyView(EmptyView()))
        window.rootViewController = host
        window.isHidden = false
    }

    static func open(_ model: EditorViewModel) async -> LiveField {
        let field = LiveField(model: model)
        await field.update()
        return field
    }

    var view: PlainTextView {
        guard let found = find(PlainTextView.self, in: window).first else { preconditionFailure("body field exists") }
        return found
    }

    /// The visible toggle arrows.
    var arrows: [ToggleArrowControl] {
        find(ToggleArrowControl.self, in: window).filter { !$0.isHidden }
    }

    /// The visible checkboxes from top to bottom.
    var boxes: [ChecklistBoxControl] {
        find(ChecklistBoxControl.self, in: window).filter { !$0.isHidden }.sorted { $0.frame.minY < $1.frame.minY }
    }

    func select(_ offset: Int) async {
        view.selectedRange = NSRange(location: offset, length: 0)
        await update()
    }

    /// SwiftUI applies a new root view on a later turn of the run loop.
    func update() async {
        host.rootView = AnyView(FormattedTextView(
            body: model.state.body, selection: model.state.selection, typingMarks: model.activeMarks,
            replaceToken: model.state.replaceToken, editable: model.editable, size: 14, lineSpacing: 4,
            formulaRenderRevision: 0, formulaModelForSource: { _ in nil }, focused: .constant(false),
            onEdit: model.bodyChanged, onSelection: model.selectionChanged, onFormulaTap: { _ in },
            canUndo: false, canRedo: false, onUndo: {}, onRedo: {},
            onTick: model.formatEnabled ? { [model] in model.toggleTick(at: $0) } : nil,
            onToggle: model.toggleOpen,
            onBackspaceAtStart: model.backspaceAtStart
        ).padding(16))
        window.layoutIfNeeded()
        try? await Task.sleep(for: .milliseconds(50))
        window.layoutIfNeeded()
        find(EditorBodyView.self, in: window).forEach { $0.setNeedsLayout(); $0.layoutIfNeeded() }
    }

    func close() { window.isHidden = true }

    private func find<Found: UIView>(_ type: Found.Type, in root: UIView) -> [Found] {
        ((root as? Found).map { [$0] } ?? []) + root.subviews.flatMap { find(type, in: $0) }
    }
}
