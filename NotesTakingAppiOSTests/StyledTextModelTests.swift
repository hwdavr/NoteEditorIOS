import Foundation
import Testing
@testable import NotesTakingAppiOS

/// The framework-free styled-text model: the shared formatting-model scenario plus the invariants the scenario
/// cannot state (normalisation, operation counts, surrogate pairs).
struct StyledTextModelTests {
    /// note-editor#AC-119
    @Test func sharedExcludedFormulaCommandsUseWholeControlWords() throws {
        let scenario = try SharedScenario.load("note-editor-formula-excluded-commands.json")
        let rows = try #require(scenario.json["cases"] as? [[String: Any]])
        #expect(!rows.isEmpty)
        for row in rows {
            let name = try #require(row["name"] as? String)
            let source = try #require(row["source"] as? String)
            let excluded = try #require(row["excluded"] as? Bool)
            #expect(containsExcludedFormulaCommand(source) == excluded, "\(name)")
        }
    }
    private func spans(_ raw: Any?) throws -> [MarkSpan] {
        let items = try #require(raw as? [[String: Any]])
        return try items.map { item in
            let names = try #require(item["marks"] as? [String])
            let start = try #require(item["start"] as? Int)
            let end = try #require(item["end"] as? Int)
            let marks = try #require(MarkSet(names: names))
            return MarkSpan(start: start, end: end, marks: marks)
        }
    }

    private func selection(_ raw: Any?) throws -> TextSelection {
        let item = try #require(raw as? [String: Any])
        let start = try #require(item["start"] as? Int)
        let end = try #require(item["end"] as? Int)
        return TextSelection(start: start, end: end)
    }

    private func override(_ raw: Any?) throws -> MarkSet? {
        guard let raw, !(raw is NSNull) else { return nil }
        let names = try #require(raw as? [String])
        return try #require(MarkSet(names: names))
    }

    /// note-editor#AC-001 note-editor#AC-003 note-editor#AC-004 note-editor#AC-043 note-editor#AC-044
    /// note-editor#AC-045 note-editor#AC-047 note-editor#AC-051 note-editor#AC-063 note-editor#AC-064
    @Test func everyRowOfTheSharedFormattingModelScenarioHolds() throws {
        let scenario = try SharedScenario.load("note-editor-formatting-model.json")
        let rows = try #require(scenario.json["cases"] as? [[String: Any]])
        #expect(rows.count == 87)
        for row in rows {
            let name = try #require(row["name"] as? String)
            let text = try #require(row["text"] as? String)
            let styled = StyledText(text: text, spans: try spans(row["spans"]))
            let selected = try selection(row["selection"])
            let current = try override(row["typingOverride"])
            let args = row["args"] as? [String: Any] ?? [:]
            let expected = try #require(row["expected"] as? [String: Any])
            let operation = try #require(row["op"] as? String)
            switch operation {
            case "activeMarks":
                let marks = styled.activeMarks(selection: selected, typingOverride: current)
                #expect(marks.names == expected["marks"] as? [String], "\(name)")
                continue
            case "toggle":
                let markName = try #require(args["mark"] as? String)
                let mark = try #require(Mark(rawValue: markName))
                try check(styled.toggling(mark, selection: selected, typingOverride: current), expected, name)
            case "clear":
                try check(styled.clearing(selection: selected), expected, name)
            case "applyEdit":
                let newText = try #require(args["newText"] as? String)
                let result = styled.applyingEdit(
                    newText: newText, oldSelection: selected,
                    newSelection: try selection(args["newSelection"]), typingOverride: current
                )
                try check(result, expected, name)
            default:
                Issue.record("unknown op \(operation) in \(name)")
            }
        }
    }

    /// note-editor#AC-080 note-editor#AC-081
    @Test func sharedHistoryGroupsTypingAndKeepsOnlyTheLatestSteps() throws {
        let scenario = try SharedScenario.load("note-editor-formatting-model.json")
        let config = try #require(scenario.json["history"] as? [String: Any])
        let mergeInterval = try #require(config["typingIntervalMilliseconds"] as? Int)
        let separateInterval = try #require(config["separateIntervalMilliseconds"] as? Int)
        let steps = try #require(config["recordedSteps"] as? Int)
        let undoSteps = try #require(config["expectedUndoSteps"] as? Int)
        var time = Duration.zero
        var history = EditHistory { time }

        history.record(old: "", before: .caret(0), new: "a", after: .caret(1))
        time += .milliseconds(mergeInterval)
        history.record(old: "a", before: .caret(1), new: "ab", after: .caret(2))
        history.record(old: "ab", before: .caret(2), new: "abc", after: .caret(3), pasted: true)
        let range = TextSelection(start: 0, end: 3)
        let formatted = StyledText(text: "abc", spans: [MarkSpan(start: 0, end: 3, marks: .bold)])
        history.record(old: "abc", before: range, new: formatted, after: range)
        let undoFormat = history.undo(formatted)
        #expect(undoFormat?.0 == "abc")
        let undoPaste = history.undo("abc")
        #expect(undoPaste?.0 == "ab")
        let undoTyping = history.undo("ab")
        #expect(undoTyping?.0 == "")
        #expect(!history.canUndo)

        history.clear()
        history.record(old: "", before: .caret(0), new: "x", after: .caret(1))
        history.record(old: "x", before: .caret(1), new: "", after: .caret(0))
        let undoDelete = history.undo("")
        #expect(undoDelete?.0 == "x")
        let undoInsert = history.undo("x")
        #expect(undoInsert?.0 == "")
        #expect(!history.canUndo)

        history.clear()
        var body = StyledText.empty
        for index in 0..<steps {
            let next = StyledText(text: String(repeating: "x", count: index + 1))
            history.record(old: body, before: .caret(index), new: next, after: .caret(index + 1))
            time += .milliseconds(separateInterval)
            body = next
        }
        for _ in 0..<undoSteps {
            let result = history.undo(body)
            let undone = try #require(result)
            body = undone.0
        }
        #expect(body.text == config["expectedRemainingText"] as? String)
        #expect(!history.canUndo)
    }

    private func check(_ result: StyledEdit, _ expected: [String: Any], _ name: String) throws {
        #expect(result.text.text == expected["text"] as? String, "text of \(name)")
        #expect(result.text.spans == (try spans(expected["spans"])), "spans of \(name)")
        #expect(result.typingOverride == (try override(expected["typingOverride"])), "override of \(name)")
    }

    /// note-editor#AC-046
    @Test func togglingTwiceAtACursorReturnsToTheOriginalMarks() {
        let styled = StyledText(text: "abc", spans: [MarkSpan(start: 0, end: 3, marks: .italic)])
        let first = styled.toggling(.bold, selection: .caret(1), typingOverride: nil)
        let second = styled.toggling(.bold, selection: .caret(1), typingOverride: first.typingOverride)
        #expect(first.typingOverride == [.italic, .bold])
        #expect(second.typingOverride == nil)
        #expect(second.text == styled)
    }

    /// note-editor#AC-001
    @Test func constructionRestoresEveryInvariant() {
        let styled = StyledText(text: "ab\ncd", spans: [
            MarkSpan(start: 3, end: 9, marks: .bold), MarkSpan(start: 0, end: 4, marks: [.bold, .italic]),
            MarkSpan(start: 2, end: 2, marks: .code), MarkSpan(start: 0, end: 1, marks: [])
        ])
        // Overlap is cut back to the earlier span, the line break is never covered, ranges are clamped.
        #expect(styled.spans == [
            MarkSpan(start: 0, end: 2, marks: [.bold, .italic]), MarkSpan(start: 3, end: 4, marks: [.bold, .italic]),
            MarkSpan(start: 4, end: 5, marks: .bold)
        ])
        #expect(StyledText(text: "x").spans.isEmpty)
    }

    /// note-editor#AC-001
    @Test func spansStoredForAnotherTextAreValidatedStrictly() {
        #expect(StyledText.isValid([MarkSpan(start: 0, end: 2, marks: .bold)], length: 2))
        #expect(!StyledText.isValid([MarkSpan(start: 0, end: 3, marks: .bold)], length: 2))
        #expect(!StyledText.isValid([MarkSpan(start: 1, end: 1, marks: .bold)], length: 2))
        #expect(!StyledText.isValid([MarkSpan(start: 0, end: 1, marks: [])], length: 2))
        let unsorted = [MarkSpan(start: 1, end: 2, marks: .bold), MarkSpan(start: 0, end: 1, marks: .bold)]
        #expect(!StyledText.isValid(unsorted, length: 2))
        #expect(!StyledText.isValid([
            MarkSpan(start: 0, end: 1, marks: .bold), MarkSpan(start: 1, end: 2, marks: .italic),
            MarkSpan(start: 2, end: 3, marks: .bold)
        ], length: 2))
    }

    /// note-editor#AC-001
    @Test func appendingShiftsTheSecondTextsMarks() {
        let first = StyledText(text: "ab", spans: [MarkSpan(start: 0, end: 1, marks: .bold)])
        let second = StyledText(text: "cd", spans: [MarkSpan(start: 1, end: 2, marks: .code)])
        let joined = first.appending(second, separator: "\n\n")
        #expect(joined.text == "ab\n\ncd")
        #expect(joined.spans == [MarkSpan(start: 0, end: 1, marks: .bold), MarkSpan(start: 5, end: 6, marks: .code)])
    }

    /// note-editor#AC-049
    @Test func plainTextReplacementKeepsTheMarksOutsideTheChange() {
        let styled = StyledText(text: "hello world", spans: [MarkSpan(start: 6, end: 11, marks: .bold)])
        let result = styled.applyingTextOnlyEdit(newText: "hello brave world", typingOverride: nil)
        #expect(result.edit.text.text == "hello brave world")
        #expect(result.edit.text.spans == [MarkSpan(start: 12, end: 17, marks: .bold)])
        #expect(result.selection == .caret(12))
    }

    /// note-editor#AC-049
    @Test func replacingAnEmojiNeverSplitsItsSurrogatePair() {
        let styled = StyledText(text: "a😀b", spans: [MarkSpan(start: 1, end: 3, marks: .bold)])
        // Same high surrogate, different low one: the whole pair is the changed part.
        let result = styled.applyingTextOnlyEdit(newText: "a😁b", typingOverride: nil)
        #expect(result.edit.text.spans == [MarkSpan(start: 1, end: 3, marks: .bold)])
    }

    /// note-editor#AC-001
    @Test func editsWorkOnlyOnTheSpansAroundTheChange() {
        let count = 20_000
        let text = String(repeating: "ab", count: count)
        let alternating = (0..<count).map { MarkSpan(start: $0 * 2, end: $0 * 2 + 1, marks: .bold) }
        let styled = StyledText(text: text, spans: alternating)
        #expect(styled.spans.count == count)

        // Typing at the end visits a handful of spans, not all of them.
        let atEnd = styled.applyingEdit(
            newText: text + "x", oldSelection: .caret(count * 2), newSelection: .caret(count * 2 + 1),
            typingOverride: nil
        )
        #expect(atEnd.touchedSpans <= 4)

        // Typing at the start shifts every later span once and nothing more.
        let atStart = styled.applyingEdit(
            newText: "x" + text, oldSelection: .caret(0), newSelection: .caret(1), typingOverride: nil
        )
        #expect(atStart.touchedSpans <= count + 4)

        // A format change over a few characters in the middle visits only the spans it overlaps.
        let toggled = styled.toggling(.italic, selection: TextSelection(start: 1000, end: 1006), typingOverride: nil)
        #expect(toggled.touchedSpans <= 12)
    }

    /// note-editor#AC-001
    @Test func randomEditsKeepTheInvariantsAndTheText() {
        var generator = SeededGenerator(seed: 7)
        var styled = StyledText(text: "one two\nthree 😀 four", spans: [MarkSpan(start: 0, end: 3, marks: .bold)])
        var current = styled.text
        for _ in 0..<400 {
            let units = Array(current.utf16)
            let point = Int(generator.next() % UInt64(units.count + 1))
            let length = Int(generator.next() % 4)
            let end = min(units.count, point + (generator.next() % 2 == 0 ? 0 : length))
            let pool = ["x", "yz", "\n", "😀", "", "a\nb"]
            let insert = pool[Int(generator.next() % UInt64(pool.count))]
            var next = Array(units[..<point]) + Array(insert.utf16) + Array(units[end...])
            if Array(insert.utf16).isEmpty && end == point { next = units + [UInt16(0x7A)] }
            let nextText = String(decoding: next, as: UTF16.self)
            guard nextText.utf16.count == next.count else { continue }
            let edit = styled.applyingEdit(
                newText: nextText, oldSelection: TextSelection(start: point, end: end),
                newSelection: .caret(point + insert.utf16.count), typingOverride: nil
            )
            #expect(edit.text.text == nextText)
            #expect(edit.text == StyledText(text: edit.text.text, spans: edit.text.spans), "invariants hold")
            styled = edit.text
            current = nextText
            let marked = styled.toggling(
                .italic, selection: TextSelection(start: point, end: min(point + 3, styled.length)),
                typingOverride: nil
            )
            #expect(marked.text == StyledText(text: marked.text.text, spans: marked.text.spans))
            styled = marked.text
        }
    }
}

/// Deterministic numbers, so a failing random run can be repeated.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state >> 11
    }
}
