import Foundation
import Testing
@testable import NotesTakingAppiOS

/// Code blocks in the domain: the shared rules, the stored document, the recovery draft and Undo/Redo.
struct NoteEditorCodeBlockTests {
    private static func shared(_ key: String) throws -> [[String: Any]] {
        let scenario = try SharedScenario.load("note-editor-code-blocks.json")
        return try #require(scenario.json[key] as? [[String: Any]])
    }

    private static func body(_ json: [String: Any]) throws -> StyledText {
        let codes = try #require(json["codes"] as? [[String: Any]])
        return StyledText(text: try #require(json["text"] as? String), codes: try codes.map { code in
            CodeRange(id: try #require(code["id"] as? String), start: try #require(code["start"] as? Int),
                      end: try #require(code["end"] as? Int), language: code["language"] as? String)
        })
    }

    private static func selection(_ json: [String: Any]) throws -> TextSelection {
        let range = try #require(json["selection"] as? [Int])
        return TextSelection(start: range[0], end: range[1])
    }

    private static func canonical(_ content: String) throws -> Data {
        let object = try JSONSerialization.jsonObject(with: Data(content.utf8))
        return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    /// code-blocks#AC-025 code-blocks#AC-026 code-blocks#AC-028 code-blocks#AC-030 note-editor#AC-028
    /// note-editor#AC-040 note-editor#AC-041
    @Test func storedBlocksAreReadAndWrittenBackAsTheyWere() throws {
        for entry in try Self.shared("stored") {
            let name = try #require(entry["name"] as? String)
            let content = try #require(entry["content"] as? String)
            let document = try #require(NoteDocument(content: content), "\(name) opens")
            let expected = try Self.body(entry)
            #expect(document.styledText.text == expected.text, "text of \(name)")
            #expect(document.styledText.codes == expected.codes, "blocks of \(name)")
            let saved = try document.saving(document.styledText, newID: { "unexpected" })
            #expect(try Self.canonical(saved) == Self.canonical(content), "saved \(name)")
        }
    }

    /// code-blocks#AC-005 code-blocks#AC-016 code-blocks#AC-019 code-blocks#AC-020 code-blocks#AC-021
    /// code-blocks#AC-022 code-blocks#AC-037 code-blocks#AC-038 code-blocks#AC-039
    @Test func blockOperationsMatchTheSharedScenario() throws {
        for entry in try Self.shared("operations") {
            let name = try #require(entry["name"] as? String)
            let beforeJSON = try #require(entry["before"] as? [String: Any])
            let before = try Self.body(beforeJSON)
            let selection = try Self.selection(beforeJSON)
            let target = entry["target"] as? String ?? ""
            let result: BodyEdit?
            switch entry["operation"] as? String {
            case "insertCode": result = before.insertingCodeBlock(selection, id: "new")
            case "removeCode": result = before.removingCodeBlock(target)
            case "lineBefore": result = before.insertingBodyLine(before: target)
            case "lineAfter": result = before.insertingBodyLine(after: target)
            case "backspace": result = before.backspaceAtPartStart(selection)
            case "forwardDelete": result = before.deletingForwardAtPartEnd(selection)
            default:
                Issue.record("unknown operation in \(name)")
                continue
            }
            guard let afterJSON = entry["after"] as? [String: Any] else {
                #expect(result == nil, "\(name) changes nothing")
                continue
            }
            let after = try Self.body(afterJSON)
            let cursor = try Self.selection(afterJSON)
            #expect(result?.text == after, "body of \(name)")
            #expect(result?.selection == cursor, "cursor of \(name)")
        }
    }

    /// code-blocks#AC-007 code-blocks#AC-036 code-blocks#AC-051
    @Test func committedEditsKeepEveryBlockWhole() throws {
        for entry in try Self.shared("edits") {
            let name = try #require(entry["name"] as? String)
            let beforeJSON = try #require(entry["before"] as? [String: Any])
            let afterJSON = try #require(entry["after"] as? [String: Any])
            let before = try Self.body(beforeJSON)
            let new = try #require(entry["newSelection"] as? [Int])
            let edited = before.applyingEdit(
                newText: try #require(entry["newText"] as? String), oldSelection: try Self.selection(beforeJSON),
                newSelection: TextSelection(start: new[0], end: new[1]), typingOverride: nil
            )
            let after = try Self.body(afterJSON)
            #expect(edited.text == after, "\(name)")
        }
    }

    /// code-blocks#AC-009 code-blocks#AC-010
    @Test func formattingDoesNothingInCode() {
        let body = StyledText(text: "a\nxy", codes: [CodeRange(id: "c1", start: 2, end: 4, language: "kotlin")])
        let inCode = TextSelection(start: 2, end: 4)

        #expect(body.toggling(.bold, selection: inCode, typingOverride: nil).text == body)
        #expect(body.settingBlockType(inCode, to: .quote) == body)
        #expect(!body.canLink(inCode))
    }

    /// code-blocks#AC-014 code-blocks#AC-023
    @Test func addingABlockIsOneUndoStep() {
        var history = EditHistory()
        let plain = StyledText(text: "a")
        let added = plain.insertingCodeBlock(.caret(1), id: "c1")
        history.record(old: plain, before: .caret(1), new: added.text, after: added.selection, pasted: true)

        let undone = history.undo(added.text)
        #expect(undone?.0 == plain)
        let redone = history.redo(plain)
        #expect(redone?.0 == added.text)
        #expect(redone?.0.codes.map(\.id) == ["c1"])
    }

    /// code-blocks#AC-040
    @Test func codeFromAClosedToggleOpensItAndGoesBelowItsLine() {
        let closed = StyledText(text: "Title\nhidden", blocks: [LineBlock(start: 0, type: .toggle, isOpen: false)])

        let edit = closed.insertingCodeBlock(.caret(2), id: "c1")

        #expect(edit.text.text == "Title\n\nhidden")
        #expect(edit.text.codes.map(\.start) == [6])
        #expect(edit.text.blocks.first?.isOpen == true)
    }

    /// code-blocks#AC-026
    @Test func theRecoveryDraftKeepsBlocksAndRefusesRangesThatDoNotFit() throws {
        let code = CodeRange(id: "c1", start: 2, end: 5, language: nil)
        let body = StyledText(text: "a\nx\ny\nz", codes: [code])
        let draft = DraftText(title: "T", styledBody: body)

        let data = try JSONEncoder().encode(draft)
        let read = try JSONDecoder().decode(DraftText.self, from: data)
        #expect(read.styledBody == body)

        let damaged = Data(#"{"title":"T","body":"ab","bodyCodes":[{"id":"c1","start":1,"end":2}]}"#.utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(DraftText.self, from: damaged) }
    }

    /// code-blocks#AC-026
    @Test func aBlockIsWrittenAsOneBlockWithItsLinesJoined() throws {
        let content = #"{"version":1,"blocks":[{"id":"p1","type":"paragraph","children":[{"text":"a","#
            + #""marks":[]}],"checked":false}]}"#
        let document = try #require(NoteDocument(content: content))
        let added = document.styledText.insertingCodeBlock(.caret(1), id: "c1")
        let typed = added.text.applyingEdit(
            newText: "a\nx\ny", oldSelection: added.selection, newSelection: .caret(5), typingOverride: nil
        )

        let saved = try document.saving(typed.text, newID: { "unexpected" })

        #expect(saved.contains(#"{"checked":false,"children":[{"marks":[],"text":"x\ny"}],"id":"c1","#
            + #""language":"plaintext","type":"code"}"#))
    }

    /// code-blocks#AC-030 code-blocks#AC-031
    /// The preview, which search matches, reads the code as ordinary text, without its language.
    @Test func theHomePreviewShowsCodeText() throws {
        let entry = try #require(try Self.shared("stored").first)
        let preview = HomePreviewContentMapper.toPreviewText(try #require(entry["content"] as? String))

        #expect(preview?.contains("val a = 1") == true)
        #expect(preview?.contains("kotlin") == false)
    }
}
