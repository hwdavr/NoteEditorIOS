import Foundation
import Testing
@testable import NotesTakingAppiOS

/// Runs the shared block type rows against this platform's `StyledText` and history.
struct StyledTextBlockTests {
    @Test("note-editor#AC-165 numbers count up and start again after any other line")
    func numbersCountUp() {
        let numbered = [0, 2, 6, 8].map { LineBlock(start: $0, type: .numbered) }
        let styled = StyledText(text: "a\nb\nc\nd\ne", blocks: numbered)

        #expect(styled.lineNumbers() == [0: 1, 2: 2, 6: 1, 8: 2])
    }

    private struct Row {
        let name: String
        let before: StyledText
        let selection: TextSelection
        let after: StyledText
        let afterSelection: TextSelection
        let expected: [String: Any]
    }

    private func rows() throws -> [Row] {
        let scenario = try SharedScenario.load("note-editor-block-model.json")
        try scenario.requireScenarioID("note-editor-block-model")
        return try #require(scenario.json["cases"] as? [[String: Any]]).map(row)
    }

    /// note-editor#AC-004 note-editor#AC-051 note-editor#AC-168 note-editor#AC-169 note-editor#AC-170
    /// note-editor#AC-171 note-editor#AC-172 note-editor#AC-173 note-editor#AC-181 note-editor#AC-182
    /// note-editor#AC-187
    @Test func sharedBlockRowsHold() throws {
        let rows = try rows()
        #expect(rows.count == 32)
        for row in rows {
            let text = try #require(row.expected["text"] as? String)
            #expect(row.after.text == text, "text of \(row.name)")
            #expect(try row.after.blocks == blocks(row.expected["blocks"]), "blocks of \(row.name)")
            #expect(try row.afterSelection == selection(row.expected["selection"]), "selection of \(row.name)")
        }
    }

    /// note-editor#AC-182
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

    /// note-editor#AC-184 note-editor#AC-186
    @Test func draftTextKeepsEveryTypeAndTheStateOfAToggle() throws {
        let names = BlockType.allCases.map(\.rawValue)
        var start = 0
        let typed = BlockType.allCases.map { type in
            defer { start += type.rawValue.utf16.count + 1 }
            return LineBlock(start: start, checked: true, type: type, isOpen: false)
        }
        let body = StyledText(text: names.joined(separator: "\n"), blocks: typed)
        let data = try JSONEncoder().encode(DraftText(title: "T", styledBody: body))

        #expect(try JSONDecoder().decode(DraftText.self, from: data).styledBody == body)
    }

    private func row(_ raw: [String: Any]) throws -> Row {
        let before = StyledText(text: try #require(raw["text"] as? String), blocks: try blocks(raw["blocks"]))
        let start = try selection(raw["selection"])
        let args = try #require(raw["args"] as? [String: Any])
        var after = before
        var afterSelection = start
        switch try #require(raw["op"] as? String) {
        case "setType":
            let type = (args["type"] as? String).flatMap(BlockType.init(storedName:))
            after = before.settingBlockType(start, to: type)
        case "backspaceAtStart":
            after = try #require(before.endingBlockAtStart(start))
        default:
            let text = try #require(args["newText"] as? String)
            let next = try selection(args["newSelection"])
            let pasted = args["pasted"] as? Bool ?? false
            if !pasted, let ended = before.endingBlock(start, newText: text, newSelection: next) {
                after = ended
            } else {
                after = before.applyingEdit(newText: text, oldSelection: start, newSelection: next,
                                            typingOverride: nil, pasted: pasted).text
                afterSelection = next
            }
        }
        // A change that keeps the text leaves the cursor where the row says.
        if after.text == before.text { afterSelection = start }
        return Row(name: try #require(raw["name"] as? String), before: before, selection: start, after: after,
                   afterSelection: afterSelection, expected: try #require(raw["expected"] as? [String: Any]))
    }

    private func selection(_ raw: Any?) throws -> TextSelection {
        let value = try #require(raw as? [String: Int])
        return TextSelection(start: try #require(value["start"]), end: try #require(value["end"]))
    }

    private func blocks(_ raw: Any?) throws -> [LineBlock] {
        try #require(raw as? [[String: Any]]).map {
            LineBlock(
                start: try #require($0["start"] as? Int), checked: $0["checked"] as? Bool ?? false,
                type: try #require(($0["type"] as? String).flatMap(BlockType.init(storedName:))),
                isOpen: $0["open"] as? Bool ?? true
            )
        }
    }
}
