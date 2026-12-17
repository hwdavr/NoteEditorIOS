import Foundation
import Testing
@testable import NotesTakingAppiOS

/// Plain-text editing of stored content: which documents open editable, and the version-1 document written back.
struct NoteEditorDocumentCoverageTests {
    /// A stored document from raw values, so each malformed case differs from a valid one in a single field.
    private func storedDocument(version: Any = 1, blocks: Any, extra: [String: Any] = [:]) -> String {
        var root: [String: Any] = ["version": version, "blocks": blocks]
        root.merge(extra) { current, _ in current }
        guard let data = try? JSONSerialization.data(withJSONObject: root, options: [.sortedKeys]) else {
            preconditionFailure("fixture document encodes")
        }
        guard let text = String(data: data, encoding: .utf8) else { preconditionFailure("fixture is UTF-8") }
    return text
    }

    private func block(
        id: String = "b",
        children: [[String: Any]] = [["text": "x", "marks": [Any]()]],
        checked: Any = false,
        extra: [String: Any] = [:]
    ) -> [String: Any] {
        var block: [String: Any] = ["id": id, "type": "paragraph", "children": children, "checked": checked]
        block.merge(extra) { current, _ in current }
        return block
    }

    /// note-editor#AC-040
    @Test func storedContentClassificationMatchesTheSharedScenario() throws {
        let scenario = try SharedScenario.load("note-editor-content-classification.json")
        let cases = try #require(scenario.json["cases"] as? [[String: Any]])
        #expect(!cases.isEmpty)
        for entry in cases {
            let name = try #require(entry["name"] as? String)
            let content = try #require(entry["content"] as? String)
            let editable = try #require(entry["editable"] as? Bool)
            let parsed = NoteDocument(content: content)
            #expect((parsed != nil) == editable, "classification of \(name)")
            if let lines = entry["lines"] as? [String] {
                #expect(parsed?.paragraphs.map(\.text) == lines, "lines of \(name)")
            }
        }
    }

    /// note-editor#AC-040
    @Test func documentParagraphsCarryTheirIdentityAndTheirText() throws {
        let document = try #require(NoteDocument(content: necovDocument(["First", "", "Third"])))
        #expect(document.paragraphs.map(\.id) == ["block-1", "block-2", "block-3"])
        #expect(document.text == "First\n\nThird")
    }

    /// note-editor#AC-040
    @Test func documentWithNoBlocksOpensWithNoParagraphs() throws {
        let document = try #require(NoteDocument(content: #"{"version":1,"blocks":[]}"#))
        #expect(document.paragraphs.isEmpty)
        #expect(document.text == "")
    }

    /// note-editor#AC-040
    @Test func anythingWithFormattingOrAmbiguityStaysReadOnly() {
        let text: [String: Any] = ["text": "x", "marks": [Any]()]
        let readOnly = [
            storedDocument(version: true, blocks: [Any]()),
            storedDocument(blocks: [String: Any]()),
            storedDocument(blocks: [Any](), extra: ["extra": 1]),
            storedDocument(blocks: [block(id: "")]),
            storedDocument(blocks: [block(id: "b"), block(id: "b")]),
            storedDocument(blocks: [block(children: [["text": "a\nb", "marks": [Any]()]])]),
            storedDocument(blocks: [block(children: [["text": "x", "marks": [Any](), "link": "u"]])]),
            storedDocument(blocks: [block(checked: 0)]),
            storedDocument(blocks: [block(extra: ["indent": 1])]),
            storedDocument(blocks: [block(children: [text, ["text": "y", "marks": ["bold"]]])])
        ]
        for content in readOnly {
            #expect(NoteDocument(content: content) == nil, "\(content)")
        }
        #expect(NoteDocument(content: storedDocument(blocks: [Any]()))?.paragraphs.isEmpty == true)
    }

    /// note-editor#AC-041
    @Test func savingKeepsTheIdentityOfUnchangedAndEditedParagraphs() throws {
        let document = try #require(NoteDocument(content: necovDocument(["First", "Second"])))
        let saved = try document.saving("First\nChanged")
        let reread = try #require(NoteDocument(content: saved))
        #expect(reread.paragraphs.map(\.id) == ["block-1", "block-2"])
        #expect(reread.paragraphs.map(\.text) == ["First", "Changed"])
    }

    /// note-editor#AC-041
    @Test func savingGivesAddedParagraphsNewIdentityAndDropsRemovedOnes() throws {
        let document = try #require(NoteDocument(content: necovDocument(["A", "C"])))
        let inserted = try #require(NoteDocument(content: try document.saving("A\nB\nC", newID: { "new-1" })))
        #expect(inserted.paragraphs.map(\.id) == ["block-1", "new-1", "block-2"])
        #expect(inserted.paragraphs.map(\.text) == ["A", "B", "C"])

        let removed = try #require(NoteDocument(content: try document.saving("C", newID: { "new-2" })))
        #expect(removed.paragraphs.map(\.id) == ["block-2"])
        #expect(removed.paragraphs.map(\.text) == ["C"])
    }

    /// note-editor#AC-041
    @Test func plainTextSavesAsVersionOneWithoutEscapingSlashes() throws {
        let empty = try #require(NoteDocument(content: ""))
        let saved = try empty.saving("a/b", newID: { "new-1" })
        #expect(saved.contains(#""version":1"#))
        #expect(saved.contains("a/b"))
        #expect(!saved.contains(#"a\/b"#))
        let reread = try #require(NoteDocument(content: saved))
        #expect(reread.paragraphs.map(\.id) == ["new-1"])
        #expect(reread.text == "a/b")
    }

    /// note-editor#AC-040
    @Test func missingContentFailsClosedAndOpeningNeverChangesRawContent() {
        let missing = EditorNote(id: "note-1", title: "Plan", rawContent: nil, access: .full)
        #expect(missing.document == nil)

        let plain = EditorNote(id: "note-1", title: "Plan", rawContent: "Body", access: .full, version: 2)
        #expect(plain.document?.text == "Body")
        #expect(plain.rawContent == "Body")
        #expect(plain.version == 2)
    }
}
