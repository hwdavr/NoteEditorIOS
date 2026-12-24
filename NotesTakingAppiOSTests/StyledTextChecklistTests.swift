import Foundation
import Testing
@testable import NotesTakingAppiOS

/// Runs the shared checklist rows against this platform's `StyledText` and history.
struct StyledTextChecklistTests {
    private struct Row {
        let name: String
        let before: StyledText
        let selection: TextSelection
        let after: StyledText
        let afterSelection: TextSelection
        let replacesField: Bool?
        let expected: [String: Any]
    }

    private func rows() throws -> [Row] {
        let scenario = try SharedScenario.load("note-editor-checklist-model.json")
        try scenario.requireScenarioID("note-editor-checklist-model")
        return try #require(scenario.json["cases"] as? [[String: Any]]).map(row)
    }

    /// note-editor#AC-142 note-editor#AC-143 note-editor#AC-145 note-editor#AC-146 note-editor#AC-150
    /// note-editor#AC-151 note-editor#AC-152 note-editor#AC-153 note-editor#AC-154
    @Test func sharedChecklistRowsHold() throws {
        let rows = try rows()
        #expect(rows.count == 27)
        for row in rows {
            let text = try #require(row.expected["text"] as? String)
            #expect(row.after.text == text, "text of \(row.name)")
            #expect(try row.after.items == items(row.expected["items"]), "items of \(row.name)")
            #expect(try row.afterSelection == selection(row.expected["selection"]), "selection of \(row.name)")
            if let replaces = row.expected["replacesField"] as? Bool {
                #expect(row.replacesField == replaces, "field of \(row.name)")
            }
        }
    }

    /// note-editor#AC-155
    @Test func everySharedChangeIsUndoneAndRedoneInOneStep() throws {
        for row in try rows() where row.before != row.after {
            var history = EditHistory()
            history.record(old: row.before, before: row.selection, new: row.after, after: row.afterSelection)
            let undoStep = history.undo(row.after)
            let undone = try #require(undoStep)
            #expect(undone.0 == row.before, "undo of \(row.name)")
            #expect(undone.1 == row.selection, "undo selection of \(row.name)")
            #expect(!history.canUndo)
            let redoStep = history.redo(row.before)
            #expect(redoStep?.0 == row.after, "redo of \(row.name)")
        }
    }

    /// note-editor#AC-155
    @Test func typedLineBreaksInOneRunRestoreEveryTick() throws {
        var history = EditHistory()
        let first = StyledText(text: "abc", items: [ChecklistItem(start: 0, checked: true)])
        let second = typed(first, at: 0, "\nabc")
        let third = typed(second, at: 1, "\n\nabc")
        history.record(old: first, before: .caret(0), new: second, after: .caret(1))
        history.record(old: second, before: .caret(1), new: third, after: .caret(2))

        #expect(third.items.map(\.checked) == [false, false, true])
        var undone = third
        while let step = history.undo(undone) { undone = step.0 }
        #expect(undone == first)
        while let step = history.redo(undone) { undone = step.0 }
        #expect(undone == third)
    }

    /// note-editor#AC-142 note-editor#AC-143 note-editor#AC-147
    @Test func convertingAndTickingLeaveMarksLinksAndFormulasAlone() {
        let body = StyledText(
            text: "ab\u{FFFC}", spans: [MarkSpan(start: 0, end: 1, marks: .strikethrough)],
            formulas: [FormulaElement(offset: 2, source: "x", originalPayload: "{}")],
            links: [LinkSpan(start: 0, end: 2, targetId: "n")]
        )
        let ticked = body.togglingChecklist(.caret(1)).togglingTick(at: 0)

        #expect(ticked.items == [ChecklistItem(start: 0, checked: true)])
        #expect(ticked.spans == body.spans)
        #expect(ticked.links == body.links)
        #expect(ticked.formulas == body.formulas)
        #expect(ticked.activeMarks(selection: .caret(2), typingOverride: nil) == [])
        #expect(ticked.togglingChecklist(.caret(1)) == body)
    }

    /// note-editor#AC-157
    @Test func formulaAndLinkChangesKeepItems() {
        let item = [ChecklistItem(start: 0, checked: true)]
        let body = StyledText(text: "ab", items: item)
        let formula = body.insertingFormula(selection: .caret(2), source: "x", payload: "{}").0

        #expect(formula.items == item)
        #expect(formula.updatingFormula(offset: 2, source: "y", payload: "{}").items == item)
        let toggled = body.toggling(.bold, selection: TextSelection(start: 0, end: 2), typingOverride: nil).text
        #expect(toggled.items == item)
    }

    /// note-editor#AC-144
    @Test func aChecklistIsActiveOnlyWhenEveryTouchedLineIsAnItem() {
        let body = StyledText(
            text: "a\nb\nc", items: [ChecklistItem(start: 0, checked: true), ChecklistItem(start: 2, checked: false)]
        )

        #expect(body.isChecklist(TextSelection(start: 0, end: 3)))
        #expect(body.isChecklist(TextSelection(start: 0, end: 4)))
        #expect(!body.isChecklist(TextSelection(start: 0, end: 5)))
        #expect(!body.isChecklist(.caret(4)))
    }

    /// note-editor#AC-145 note-editor#AC-146
    @Test func onlyTheLineWhoseTickChangedIsRedrawn() {
        let body = StyledText(
            text: "one\ntwo", items: [ChecklistItem(start: 0, checked: false), ChecklistItem(start: 4, checked: false)]
        )
        let ticked = body.togglingTick(at: 4)

        #expect(ticked.changedRanges(from: body) == [4..<7])
        #expect(body.changedRanges(from: ticked) == [4..<7])
    }

    /// note-editor#AC-041 note-editor#AC-157 note-editor#AC-159
    @Test func aLineKeepsItsIdentityWhenItBecomesAnItem() throws {
        let plain = #"{"id":"a","type":"paragraph","children":[{"text":"one","marks":[]}],"checked":false}"#
        let item = #"{"id":"b","type":"checkbox","children":[{"text":"two","marks":[]}],"checked":true}"#
        let document = try #require(NoteDocument(content: #"{"version":1,"blocks":[\#(plain),\#(item)]}"#))
        #expect(document.styledText.items == [ChecklistItem(start: 4, checked: true)])

        let saved = try document.saving(document.styledText.togglingChecklist(.caret(0)))
        let reread = try #require(NoteDocument(content: saved))

        #expect(reread.paragraphs.map(\.id) == ["a", "b"])
        #expect(reread.paragraphs.map(\.checked) == [false, true])
        let undone = try reread.saving(document.styledText)
        #expect(try json(undone) == json(#"{"version":1,"blocks":[\#(plain),\#(item)]}"#))
    }

    /// note-editor#AC-157
    @Test func itemsWithFormulasAreSavedAsItems() throws {
        let body = StyledText(
            text: "a\u{FFFC}\nb", formulas: [
                FormulaElement(offset: 1, source: "x", originalPayload: #"{"type":"formula","source":"x"}"#)
            ], items: [ChecklistItem(start: 0, checked: true)]
        )
        let empty = try #require(NoteDocument(content: ""))
        let reread = try #require(NoteDocument(content: try empty.saving(body)))
        #expect(reread.paragraphs.map(\.checked) == [true, nil])
        #expect(reread.styledText.items == body.items)
        #expect(reread.styledText.formulas.map(\.source) == ["x"])
    }

    /// note-editor#AC-158
    @Test func draftTextKeepsItemsAndRefusesInvalidOnes() throws {
        let body = StyledText(text: "a\nb", items: [ChecklistItem(start: 2, checked: true)])
        let data = try JSONEncoder().encode(DraftText(title: "T", styledBody: body))
        #expect(try JSONDecoder().decode(DraftText.self, from: data).styledBody == body)

        let earlier = Data(#"{"title":"T","body":"a\nb"}"#.utf8)
        #expect(try JSONDecoder().decode(DraftText.self, from: earlier).styledBody.items.isEmpty)
        for start in [-1, 1, 4] {
            let broken = Data(#"{"title":"T","body":"a\nb","bodyItems":[{"start":\#(start),"checked":true}]}"#.utf8)
            #expect(throws: DecodingError.self) { try JSONDecoder().decode(DraftText.self, from: broken) }
        }
    }

    /// note-editor#AC-149
    @Test func anItemIsReadWithItsFormulasAsSource() {
        let body = StyledText(
            text: "a\nb\u{FFFC}c", formulas: [FormulaElement(offset: 3, source: "x^2", originalPayload: "{}")],
            items: [ChecklistItem(start: 2, checked: false)]
        )
        #expect(body.spokenLine(from: 2) == "bx^2c")
    }

    private func typed(_ body: StyledText, at cursor: Int, _ text: String) -> StyledText {
        body.applyingEdit(newText: text, oldSelection: .caret(cursor), newSelection: .caret(cursor + 1),
                          typingOverride: nil).text
    }

    private func json(_ text: String) throws -> NSDictionary {
        try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? NSDictionary)
    }

    private func row(_ raw: [String: Any]) throws -> Row {
        let before = StyledText(text: try #require(raw["text"] as? String), items: try items(raw["items"]))
        let start = try selection(raw["selection"])
        let args = try #require(raw["args"] as? [String: Any])
        var after = before
        var afterSelection = start
        var replacesField: Bool?
        switch try #require(raw["op"] as? String) {
        case "toggle": after = before.togglingChecklist(start)
        case "tick": after = before.togglingTick(at: try #require(args["start"] as? Int))
        case "backspaceAtStart":
            let ended = before.endingItemAtStart(start)
            replacesField = ended != nil
            after = ended ?? before
        default:
            let text = try #require(args["newText"] as? String)
            let next = try selection(args["newSelection"])
            let pasted = try #require(args["pasted"] as? Bool)
            let ended = pasted ? nil : before.endingItem(start, newText: text, newSelection: next)
            replacesField = ended != nil
            after = ended ?? before.applyingEdit(newText: text, oldSelection: start, newSelection: next,
                                                 typingOverride: nil, pasted: pasted).text
            afterSelection = ended == nil ? next : start
        }
        return Row(name: try #require(raw["name"] as? String), before: before, selection: start, after: after,
                   afterSelection: afterSelection, replacesField: replacesField,
                   expected: try #require(raw["expected"] as? [String: Any]))
    }

    private func selection(_ raw: Any?) throws -> TextSelection {
        let value = try #require(raw as? [String: Int])
        return TextSelection(start: try #require(value["start"]), end: try #require(value["end"]))
    }

    private func items(_ raw: Any?) throws -> [ChecklistItem] {
        try #require(raw as? [[String: Any]]).map {
            ChecklistItem(start: try #require($0["start"] as? Int), checked: try #require($0["checked"] as? Bool))
        }
    }
}
