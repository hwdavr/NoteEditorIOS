import Foundation
import Testing
@testable import NotesTakingAppiOS

struct EditorNoteLinkModelTests {
    private let body = StyledText(text: "See Roadmap today", links: [LinkSpan(start: 4, end: 11, targetId: "n-1")])

    private func typed(_ old: TextSelection, _ text: String, _ caret: Int) -> StyledText {
        body.applyingEdit(newText: text, oldSelection: old, newSelection: .caret(caret), typingOverride: nil).text
    }

    private func labels(_ text: StyledText) -> [String] {
        let units = Array(text.text.utf16)
        return text.links.map { String(decoding: units[$0.start..<$0.end], as: UTF16.self) }
    }

    /// note-editor#AC-129
    @Test func editingInsideALabelKeepsTheLinkAndRemovingTheLabelDropsIt() {
        #expect(labels(typed(.caret(8), "See Road map today", 9)) == ["Road map"])
        #expect(labels(typed(.caret(11), "See Roadma today", 10)) == ["Roadma"])
        #expect(typed(TextSelection(start: 4, end: 11), "See  today", 4).links.isEmpty)
    }

    /// note-editor#AC-130
    @Test func typingAgainstEitherEdgeOfALabelStaysOutsideTheLink() {
        #expect(labels(typed(.caret(4), "See xRoadmap today", 5)) == ["Roadmap"])
        #expect(labels(typed(.caret(11), "See Roadmaps today", 12)) == ["Roadmap"])
    }

    /// note-editor#AC-007
    @Test func linkingASelectionKeepsItsTextAndMarks() {
        let bold = StyledText(text: "See the plan", spans: [MarkSpan(start: 8, end: 12, marks: MarkSet(.bold))])
        let (linked, caret) = bold.insertingLink(
            selection: TextSelection(start: 8, end: 12), title: "Release plan", targetId: "n-2"
        )
        #expect(linked.text == "See the plan")
        #expect(labels(linked) == ["plan"])
        #expect(linked.spans == bold.spans)
        #expect(caret == .caret(12))
    }

    /// note-editor#AC-008
    @Test func linkingAtACursorInsertsTheTitle() {
        let (linked, caret) = StyledText(text: "See ").insertingLink(
            selection: .caret(4), title: "Release plan", targetId: "n-2"
        )
        #expect(linked.text == "See Release plan")
        #expect(labels(linked) == ["Release plan"])
        #expect(caret == .caret(16))
    }

    /// note-editor#AC-128
    @Test func aLinkNeedsOneLineWithoutAFormulaOrAnotherLink() {
        let lines = StyledText(text: "ab\ncd")
        #expect(lines.canLink(TextSelection(start: 0, end: 2)))
        #expect(!lines.canLink(TextSelection(start: 1, end: 4)))
        #expect(!body.canLink(TextSelection(start: 0, end: 5)))
        #expect(!body.canLink(.caret(6)))
        #expect(body.canLink(.caret(11)))
        let (formula, _) = StyledText(text: "x y").insertingFormula(
            selection: TextSelection(start: 2, end: 3), source: "a", payload: "{}"
        )
        #expect(!formula.canLink(TextSelection(start: 0, end: 3)))
    }

    /// note-editor#AC-132
    @Test func insertingAndRemovingALinkAreEachOneHistoryStep() throws {
        var history = EditHistory()
        let start = StyledText(text: "See ")
        let (linked, caret) = start.insertingLink(selection: .caret(4), title: "Plan", targetId: "n-2")
        history.record(old: start, before: .caret(4), new: linked, after: caret, pasted: true)
        let removed = linked.removingLink(at: 4)
        history.record(old: linked, before: caret, new: removed, after: caret)

        let afterUndo = history.undo(removed)
        let restored = try #require(afterUndo).0
        #expect(restored == linked)
        let afterSecondUndo = history.undo(restored)
        let original = try #require(afterSecondUndo).0
        #expect(original == start)
        let afterRedo = history.redo(original)
        #expect(try #require(afterRedo).0 == linked)
    }

    /// note-editor#AC-135
    @Test func onlyACursorInsideALabelBelongsToIt() {
        #expect(body.link(at: 6)?.targetId == "n-1")
        #expect(body.link(at: 4) == nil)
        #expect(body.link(at: 11) == nil)
    }

    /// note-editor#AC-134
    @Test func draftTextKeepsItsLinks() throws {
        let kept = DraftText(title: "T", styledBody: body)

        let restored = try JSONDecoder().decode(DraftText.self, from: JSONEncoder().encode(kept))

        #expect(restored.styledBody == body)
        #expect(EditorDraft(title: "T", styledBody: body, generation: 1).styledBody == body)
    }
}
