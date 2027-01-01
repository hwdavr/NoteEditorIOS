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

    /// note-editor#AC-040 note-editor#AC-133 note-editor#AC-183 note-editor#AC-185 code-blocks#AC-029
    /// mermaid-diagrams#AC-010 mermaid-diagrams#AC-036 mermaid-diagrams#AC-037 note-editor#AC-028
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
            if entry["checked"] != nil || entry["types"] != nil {
                let expected = Self.expectedBlocks(entry, lines: parsed?.paragraphs.count ?? 0)
                #expect(parsed?.paragraphs.map(\.block) == expected, "types of \(name)")
                let document = try #require(parsed)
                let reread = NoteDocument(content: try document.saving(document.styledText))
                #expect(reread?.paragraphs.map(\.block) == expected, "saved types of \(name)")
            }
            if let diagrams = entry["diagrams"] as? [Int] {
                let document = try #require(parsed)
                #expect(Self.diagrams(document) == diagrams, "diagrams of \(name)")
                let reread = try #require(NoteDocument(content: try document.saving(document.styledText)))
                #expect(Self.diagrams(reread) == diagrams, "saved diagrams of \(name)")
                #expect(reread.paragraphs.map(\.id) == document.paragraphs.map(\.id), "identities of \(name)")
                #expect(reread.paragraphs.map(\.text) == document.paragraphs.map(\.text), "source of \(name)")
            }
            if let links = entry["links"] as? [[[String: String]]] {
                #expect(parsed?.paragraphs.map(Self.links) == links.map(Self.expectedLinks), "links of \(name)")
                let document = try #require(parsed)
                let reread = NoteDocument(content: try document.saving(document.styledText))
                #expect(reread?.paragraphs.map(Self.links) == links.map(Self.expectedLinks), "saved \(name)")
            }
            if let runs = entry["runs"] as? [[[String: Any]]] {
                #expect(parsed?.paragraphs.map(Self.runs) == runs.map(Self.expectedRuns), "runs of \(name)")
            } else if let parsed {
                #expect(parsed.paragraphs.allSatisfy { $0.spans.isEmpty }, "unmarked \(name)")
            }
        }
    }

    private static func diagrams(_ document: NoteDocument) -> [Int] {
        document.paragraphs.indices.filter { document.paragraphs[$0].code?.diagram == true }
    }

    /// `types` lists each line's stored type, null for body text; without it a listed tick still means a to-do.
    private static func expectedBlocks(_ entry: [String: Any], lines: Int) -> [LineBlock?] {
        let checked = entry["checked"] as? [Any] ?? []
        let types = entry["types"] as? [Any] ?? []
        let closed = entry["closed"] as? [Int] ?? []
        return (0..<lines).map { line in
            let tick = line < checked.count ? checked[line] as? Bool : nil
            let name = line < types.count ? types[line] as? String : nil
            let type = name.flatMap(BlockType.init(storedName:)) ?? (tick == nil ? nil : .todo)
            return type.map { LineBlock(start: 0, checked: tick ?? false, type: $0, isOpen: !closed.contains(line)) }
        }
    }

    /// The paragraph's links as `label>target`.
    private static func links(_ paragraph: NoteDocument.Paragraph) -> [String] {
        let units = Array(paragraph.text.utf16)
        return paragraph.links.map {
            "\(String(decoding: units[$0.start..<$0.end], as: UTF16.self))>\($0.targetId)"
        }
    }

    private static func expectedLinks(_ raw: [[String: String]]) -> [String] {
        raw.map { "\($0["text"] ?? "")>\($0["target"] ?? "")" }
    }

    /// The paragraph as `(text, marks)` runs: canonical order, adjacent equal runs merged, no empty run.
    private static func runs(_ paragraph: NoteDocument.Paragraph) -> [ExpectedRun] {
        let units = Array(paragraph.text.utf16)
        var result: [ExpectedRun] = []
        var offset = 0
        func add(_ range: Range<Int>, _ marks: [String]) {
            guard !range.isEmpty else { return }
            result.append(ExpectedRun(text: String(decoding: units[range], as: UTF16.self), marks: marks))
        }
        for span in paragraph.spans {
            add(offset..<span.start, [])
            add(span.start..<span.end, span.marks.names)
            offset = span.end
        }
        add(offset..<units.count, [])
        return result
    }

    private static func expectedRuns(_ raw: [[String: Any]]) -> [ExpectedRun] {
        raw.compactMap { entry in
            guard let text = entry["text"] as? String, let marks = entry["marks"] as? [String] else { return nil }
            return ExpectedRun(text: text, marks: marks)
        }
    }

    private struct ExpectedRun: Equatable {
        let text: String
        let marks: [String]
    }

    /// The editor text for runs as the editor holds them: paragraphs joined by a line break, marks by offset.
    private func styled(_ paragraphs: [[ExpectedRun]]) throws -> StyledText {
        var text = ""
        var spans: [MarkSpan] = []
        for (index, paragraph) in paragraphs.enumerated() {
            if index > 0 { text += "\n" }
            for run in paragraph {
                let start = text.utf16.count
                text += run.text
                let marks = try #require(MarkSet(names: run.marks))
                spans.append(MarkSpan(start: start, end: text.utf16.count, marks: marks))
            }
        }
        return StyledText(text: text, spans: spans)
    }

    /// note-editor#AC-068 note-editor#AC-069 note-editor#AC-070 note-editor#AC-071
    @Test func savedRunsMatchTheSharedWriteCases() throws {
        let scenario = try SharedScenario.load("note-editor-content-classification.json")
        let cases = try #require(scenario.json["writeCases"] as? [[String: Any]])
        #expect(!cases.isEmpty)
        for entry in cases {
            let name = try #require(entry["name"] as? String)
            let input = try #require(entry["paragraphs"] as? [[[String: Any]]]).map(Self.expectedRuns)
            let expected = try #require(entry["expectedRuns"] as? [[[String: Any]]]).map(Self.expectedRuns)
            var counter = 0
            let saved = try #require(NoteDocument(content: "")).saving(try styled(input)) {
                counter += 1
                return "id\(counter)"
            }
            let reread = try #require(NoteDocument(content: saved), "\(name) reads back editable")
            #expect(reread.paragraphs.map(Self.runs) == expected, "runs of \(name)")
            if entry["legacyEncoding"] as? Bool == true {
                let blocks = reread.paragraphs.enumerated().map { index, paragraph in
                    let child = #"{"marks":[],"text":"\#(paragraph.text)"}"#
                    return #"{"checked":false,"children":[\#(child)],"id":"id\#(index + 1)","type":"paragraph"}"#
                }
                #expect(saved == #"{"blocks":[\#(blocks.joined(separator: ","))],"version":1}"#, "bytes of \(name)")
            }
        }
    }

    /// note-editor#AC-070 note-editor#AC-071
    @Test func anUnmarkedDocumentIsWrittenExactlyAsBefore() throws {
        let stored = #"{"version":1,"blocks":[{"id":"a","type":"paragraph","#
            + #""children":[{"text":"x","marks":["bold"]}]}]}"#
        let document = try #require(NoteDocument(content: stored))
        let cleared = document.styledText.clearing(selection: TextSelection(start: 0, end: 1)).text
        #expect(cleared.spans.isEmpty)
        let saved = try document.saving(cleared)
        let legacy = #"{"blocks":[{"checked":false,"children":[{"marks":[],"text":"x"}],"id":"a","type":"paragraph"}],"#
        #expect(saved == legacy + #""version":1}"#)
        #expect(saved == (try document.saving("x")))
    }

    /// note-editor#AC-069
    @Test func markedTextKeepsItsParagraphIdentityWhenOnlyTheFormattingChanges() throws {
        let document = try #require(NoteDocument(content: necovDocument(["First", "Second"])))
        let formatted = document.styledText.toggling(
            .bold, selection: TextSelection(start: 0, end: 5), typingOverride: nil
        )
        let saved = try document.saving(formatted.text, newID: { "new" })
        let reread = try #require(NoteDocument(content: saved))
        #expect(reread.paragraphs.map(\.id) == ["block-1", "block-2"])
        #expect(reread.paragraphs.map(\.spans) == [[MarkSpan(start: 0, end: 5, marks: .bold)], []])
        #expect(reread.styledText == formatted.text)
    }

    /// note-editor#AC-056 note-editor#AC-028 code-blocks#AC-029
    @Test func contentThatStaysReadOnlyIsKeptByteForByte() throws {
        let scenario = try SharedScenario.load("note-editor-content-classification.json")
        let cases = try #require(scenario.json["cases"] as? [[String: Any]])
        for entry in cases where entry["editable"] as? Bool == false {
            let content = try #require(entry["content"] as? String)
            let note = EditorNote(id: "n", title: "T", rawContent: content, access: .full, version: 1)
            #expect(note.document == nil)
            #expect(note.rawContent == content)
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
    @Test func anythingBeyondTheFiveMarksOrAmbiguousStaysReadOnly() {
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
            storedDocument(blocks: [block(children: [text, ["text": "y", "marks": ["Bold"]]])]),
            storedDocument(blocks: [block(children: [["text": "y", "marks": ["bold", "bold"]]])]),
            storedDocument(blocks: [block(children: [["text": "y", "marks": NSNull()]])])
        ]
        for content in readOnly {
            #expect(NoteDocument(content: content) == nil, "\(content)")
        }
        #expect(NoteDocument(content: storedDocument(blocks: [Any]()))?.paragraphs.isEmpty == true)
    }

    /// note-editor#AC-041
    @Test func savingKeepsTheIdentityOfUnchangedAndEditedParagraphs() throws {
        let scenario = try SharedScenario.load("note-editor-content-classification.json")
        let cases = try #require(scenario.json["cases"] as? [[String: Any]])
        let stored = try #require(cases.first { $0["name"] as? String == "plain document" }?["content"] as? String)
        let document = try #require(NoteDocument(content: stored))
        let saved = try document.saving("First\nChanged")
        #expect(saved.contains(#""version":1"#))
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
