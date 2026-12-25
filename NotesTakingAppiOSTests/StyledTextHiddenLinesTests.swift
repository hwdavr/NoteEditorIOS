import Testing
@testable import NotesTakingAppiOS

/// "Past\none\n\nSteps": a closed toggle over a body line and a blank one, then a typed line.
struct StyledTextHiddenLinesTests {
    private let closed = LineBlock(start: 0, type: .toggle, isOpen: false)

    private func text(_ value: String, _ blocks: LineBlock...) -> StyledText {
        StyledText(text: value, spans: [], formulas: [], links: [], blocks: blocks)
    }

    private var note: StyledText { text("Past\none\n\nSteps", closed, LineBlock(start: 10, type: .heading2)) }

    /// note-editor#AC-174 note-editor#AC-175 note-editor#AC-176
    @Test func aClosedToggleHidesTheBodyLinesUpToTheNextTypedLine() {
        #expect(note.hiddenLines == [HiddenLines(toggle: 0, start: 4, end: 9)])
        #expect(note.togglingOpen(at: 0).hiddenLines.isEmpty)
        #expect(note.togglingOpen(at: 0).togglingOpen(at: 0) == note)
        #expect(text("Past", closed).hiddenLines.isEmpty)
        #expect(text("Past\nSteps", closed, LineBlock(start: 5, type: .quote)).hiddenLines.isEmpty)
    }

    /// note-editor#AC-178
    @Test func aChangeThatWouldDeleteOrJoinHiddenTextOpensTheToggleInstead() {
        let opened = note.togglingOpen(at: 0)
        #expect(note.revealingInstead(.caret(10), newText: "Past\none\nSteps", newSelection: .caret(9)) == opened)
        #expect(note.revealingInstead(.caret(4), newText: "Pastone\n\nSteps", newSelection: .caret(4)) == opened)
        #expect(note.revealingInstead(.caret(4), newText: "Pas\none\n\nSteps", newSelection: .caret(3)) == nil)
        #expect(note.revealingInstead(.caret(4), newText: "Pasta\none\n\nSteps", newSelection: .caret(5)) == nil)
    }

    /// note-editor#AC-178
    @Test func theCursorLeavesHiddenLinesAndASelectionOverThemOpensTheToggle() {
        #expect(note.outOfHiddenLines(.caret(7)) == .caret(4))
        #expect(note.outOfHiddenLines(.caret(10)) == .caret(10))
        #expect(note.revealing(.caret(4)) == note)
        #expect(note.revealing(TextSelection(start: 2, end: 6)) == note.togglingOpen(at: 0))
    }
}
