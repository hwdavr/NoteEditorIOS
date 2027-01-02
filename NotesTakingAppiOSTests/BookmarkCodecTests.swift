import Foundation
import Testing
@testable import NotesTakingAppiOS

/// Stored bookmark blocks, over the documents both apps share.
struct BookmarkCodecTests {
    private struct Stored {
        let name: String
        let content: String
        let editable: Bool
        let bookmarks: [[String: String]]
        let placeholder: Bool
    }

    private func stored(_ file: String) throws -> [Stored] {
        let cases = try #require(try SharedScenario.load(file).json["stored"] as? [[String: Any]])
        return try cases.map { entry in
            let content: String
            if let text = entry["content"] as? String {
                content = text
            } else {
                let object = try #require(entry["content"] as? [String: Any])
                let data = try JSONSerialization.data(withJSONObject: object)
                content = try #require(String(bytes: data, encoding: .utf8))
            }
            return Stored(
                name: try #require(entry["name"] as? String), content: content,
                editable: try #require(entry["editable"] as? Bool),
                bookmarks: entry["bookmarks"] as? [[String: String]] ?? [],
                placeholder: entry["placeholder"] as? Bool ?? false
            )
        }
    }

    private func described(_ body: StyledText) -> [[String: String]] {
        body.codes.compactMap { range in
            guard let details = range.bookmark, details.isAvailable else { return nil }
            var entry = ["id": range.id, "url": body.codeText(range), "title": details.title]
            entry["description"] = details.description
            return entry
        }
    }

    /// TC-US-1-03. web-bookmarks#AC-033 note-editor#AC-040
    @Test func aStoredBookmarkIsReadAndWrittenBackWithoutLoss() throws {
        let cases = try stored("web-bookmarks.json").filter(\.editable)
        #expect(!cases.isEmpty)
        for entry in cases {
            let document = try #require(NoteDocument(content: entry.content), "\(entry.name)")
            #expect(described(document.styledText) == entry.bookmarks, "\(entry.name)")
            let written = try document.saving(document.styledText)
            let reopened = try #require(NoteDocument(content: written), "\(entry.name)")
            #expect(described(reopened.styledText) == entry.bookmarks, "\(entry.name)")
        }
    }

    /// TC-US-1-03. web-bookmarks#AC-024 web-bookmarks#AC-034 note-editor#AC-040
    @Test func aBookmarkThatCannotBeKeptLeavesTheNoteReadOnlyAndUnwritten() throws {
        let cases = try stored("web-bookmarks.json").filter { !$0.editable }
        #expect(!cases.isEmpty)
        for entry in cases {
            #expect(NoteDocument(content: entry.content) == nil, "\(entry.name)")
            let protected = NoteDocument(protecting: entry.content)
            #expect((protected != nil) == entry.placeholder, "\(entry.name)")
            guard let protected else { continue }
            let body = protected.styledText
            #expect(body.codes.contains { $0.bookmark?.isAvailable == false }, "\(entry.name)")
            #expect(throws: (any Error).self) { try protected.saving(body) }
        }
    }

    /// web-bookmarks#AC-033
    @Test func aFormulaNoteWritesItsBookmarkToo() throws {
        let content = #"{"version":1,"blocks":[{"id":"p1","type":"paragraph","children":[{"type":"formula","#
            + #""source":"x^2","inlineId":"f1"}],"checked":false},{"id":"b1","type":"web_bookmark","#
            + #""url":"https://example.com","children":[{"text":"Guide"}],"checked":false}]}"#
        let document = try #require(NoteDocument(content: content))
        let written = try document.saving(document.styledText)
        let reopened = try #require(NoteDocument(content: written))
        #expect(described(reopened.styledText) == [["id": "b1", "url": "https://example.com", "title": "Guide"]])
    }
}
