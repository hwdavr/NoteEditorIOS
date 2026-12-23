import Foundation
import Testing
@testable import NotesTakingAppiOS

extension StyledTextModelTests {
    @Test func formulaInsertionReplacementAndSourceEditsAreAtomicHistorySteps() {
        let original = StyledText(text: "A😀Z")
        let selection = TextSelection(start: 1, end: 3)
        let (inserted, cursor) = original.insertingFormula(selection: selection, source: "x^2", payload: "first")
        #expect(inserted.text == "A\u{FFFC}Z")
        #expect(cursor == .caret(2))
        #expect(inserted.formulas == [FormulaElement(offset: 1, source: "x^2", originalPayload: "first")])
        var history = EditHistory()
        history.record(old: original, before: selection, new: inserted, after: cursor)
        #expect(history.undo(inserted)?.0 == original)
        #expect(history.redo(original)?.0 == inserted)
        let revised = inserted.updatingFormula(offset: 1, source: "y", payload: "second")
        #expect(revised.text == inserted.text)
        #expect(revised.formulas == [FormulaElement(offset: 1, source: "y", originalPayload: "second")])
    }

    /// note-editor#AC-005 note-editor#AC-116
    @Test func insertingOverSelectedFormulasReplacesThemWithOne() {
        let first = FormulaElement(offset: 1, source: "x", originalPayload: "first")
        let second = FormulaElement(offset: 3, source: "z", originalPayload: "second")
        let text = StyledText(text: "a\u{FFFC}b\u{FFFC}", spans: [], formulas: [first, second])

        let (alone, _) = text.insertingFormula(
            selection: TextSelection(start: 1, end: 2), source: "y", payload: "new"
        )
        #expect(alone.text == "a\u{FFFC}b\u{FFFC}")
        #expect(alone.formulas == [FormulaElement(offset: 1, source: "y", originalPayload: "new"), second])

        let (leading, _) = text.insertingFormula(
            selection: TextSelection(start: 1, end: 3), source: "y", payload: "new"
        )
        #expect(leading.text == "a\u{FFFC}\u{FFFC}")
        #expect(leading.formulas.map(\.offset) == [1, 2])
        #expect(leading.formulas.map(\.source) == ["y", "z"])

        let (before, _) = text.insertingFormula(selection: .caret(1), source: "y", payload: "new")
        #expect(before.formulas.map(\.source) == ["y", "x", "z"])
    }

    @Test func sharedNativeFormulaParserCorpusMatchesAndroid() async throws {
        let scenario = try SharedScenario.load("note-editor-formula-validation.json")
        let cases = try #require(scenario.json["cases"] as? [[String: Any]])
        #expect(!cases.isEmpty)
        for row in cases {
            let source = try #require(row["source"] as? String)
            let expected = try #require(row["supported"] as? Bool)
            #expect(await NativeFormulaValidator.supports(source) == expected)
        }
    }

    @Test func editingFormulaSourcePreservesUnknownJSONExactly() throws {
        let original = #"{"type":"formula","source":"x","unknown":{"n":12345678901234567890,"v":null}}"#
        let updated = try NativeFormulaValidator.payload(source: "y^2", original: original)
        #expect(updated.contains(#""source":"y^2""#))
        #expect(updated.contains(#""unknown":{"n":12345678901234567890,"v":null}"#))
        let created = try NativeFormulaValidator.payload(source: "x", original: nil)
        let object = try #require(JSONSerialization.jsonObject(with: Data(created.utf8)) as? [String: Any])
        #expect(object["type"] as? String == "formula")
    }

    @Test func nativeFormulaValidatorAcceptsExamplesAndRejectsUnsupportedInput() async {
        #expect(await NativeFormulaValidator.supports("x^2"))
        #expect(await NativeFormulaValidator.supports(#"\frac{a}{b}"#))
        #expect(await NativeFormulaValidator.supports(#"a \diamond b"#))
        #expect(await NativeFormulaValidator.supports(#"\therefore x"#))
        #expect(!(await NativeFormulaValidator.supports("")))
        #expect(!(await NativeFormulaValidator.supports(#"\frac{"#)))
        #expect(!(await NativeFormulaValidator.supports(#"a \ll b"#)))
        #expect(!(await NativeFormulaValidator.supports(#"a \gg b"#)))
        #expect(!(await NativeFormulaValidator.supports(String(repeating: "x", count: 4097))))
        let nested = String(repeating: #"\sqrt{"#, count: 65) + "x" + String(repeating: "}", count: 65)
        #expect(!(await NativeFormulaValidator.supports(nested)))
    }

    @Test func sharedFormulaNestingLimitCountsGroupsAndRespectsEscapes() throws {
        let scenario = try SharedScenario.load("note-editor-formula-excluded-commands.json")
        let rows = try #require(scenario.json["nestingCases"] as? [[String: Any]])
        #expect(!rows.isEmpty)
        for row in rows {
            let name = try #require(row["name"] as? String)
            let source = try #require(row["source"] as? String)
            let exceeds = try #require(row["exceeds"] as? Bool)
            #expect(formulaExceedsNestingLimit(source) == exceeds, "\(name)")
        }
    }

    @Test func formulaMovesWithSurroundingEditsAndSurvivesUndo() {
        let formula = FormulaElement(offset: 1, source: "x^2", originalPayload: "private payload")
        let original = StyledText(text: "a\u{FFFC}b", formulas: [formula])
        let inserted = original.applyingEdit(
            newText: "xya\u{FFFC}b", oldSelection: .caret(0), newSelection: .caret(2), typingOverride: nil
        ).text
        #expect(inserted.formulas == [formula.shifted(by: 2)])
        let selection = TextSelection(start: 3, end: 4)
        let deleted = inserted.applyingEdit(
            newText: "xyab", oldSelection: selection, newSelection: .caret(3), typingOverride: nil
        ).text
        #expect(deleted.formulas.isEmpty)
        var history = EditHistory()
        history.record(old: inserted, before: selection, new: deleted, after: .caret(3))
        #expect(history.undo(deleted)?.0 == inserted)
        #expect(history.redo(inserted)?.0 == deleted)
        #expect(!formula.description.contains("private"))
    }

    @Test func formulaSourceChangeIsUndoableEvenWhenTextIsUnchanged() {
        let original = StyledText(text: "a\u{FFFC}b", formulas: [
            FormulaElement(offset: 1, source: "x", originalPayload: "first")
        ])
        let changed = StyledText(text: "a\u{FFFC}b", formulas: [
            FormulaElement(offset: 1, source: "y", originalPayload: "second")
        ])
        var history = EditHistory()
        history.record(old: original, before: .caret(2), new: changed, after: .caret(2))
        #expect(history.undo(changed)?.0 == original)
        #expect(history.redo(original)?.0 == changed)
    }

    @Test func openedFormulaPreservesUnknownJSONThroughSurroundingEdits() throws {
        let payload = #"{"type":"formula","source":"a \\ll b","unknown":{"n":12345678901234567890,"v":null}}"#
        let content = #"{"version":1,"blocks":[{"id":"a","type":"paragraph","children":[{"text":"Before "},"#
            + payload + #",{"text":" after"}],"checked":false}]}"#
        let document = try #require(NoteDocument(content: content))
        let opened = document.styledText
        #expect(opened.text == "Before \u{FFFC} after")
        #expect(opened.formulas.first?.originalPayload == payload)
        let edited = opened.applyingEdit(
            newText: "Revised " + opened.text, oldSelection: .caret(0),
            newSelection: .caret(8), typingOverride: nil
        ).text
        let saved = try document.saving(edited)
        #expect(saved.contains(payload))
        #expect(NoteDocument(content: saved)?.styledText == edited)
    }

    @Test func savedFormulaRetainsOriginalJSONAndNeverWritesThePlaceholder() throws {
        let payload = #"{"type":"formula","source":"x^2","extra":12345678901234567890}"#
        let formula = FormulaElement(offset: 1, source: "x^2", originalPayload: payload)
        let text = StyledText(text: "a\u{FFFC}b", formulas: [formula])
        let document = try #require(NoteDocument(content: "old"))
        let saved = try document.saving(text, newID: { "block" })
        #expect(saved.contains(payload))
        #expect(!saved.contains("\u{FFFC}"))
        let invalid = StyledText(text: "a\u{FFFC}b", formulas: [
            FormulaElement(offset: 1, source: "x", originalPayload: payload)
        ])
        #expect(throws: (any Error).self) { try document.saving(invalid) }
    }

}
