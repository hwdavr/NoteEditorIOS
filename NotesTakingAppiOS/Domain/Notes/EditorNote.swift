import Foundation

/// Stored content the editor can write back without losing anything: empty content, text that is not a JSON object
/// or array, or a version-1 document of unchecked paragraphs whose children carry only text and the five marks.
struct NoteDocument: Equatable, Sendable {
    struct Paragraph: Equatable, Sendable {
        /// `nil` until the text is saved as a document for the first time.
        let id: String?
        let text: String
        /// Marks over `text` (UTF-16 offsets, canonical); empty for an unformatted paragraph.
        let spans: [MarkSpan]

        init(id: String?, text: String, spans: [MarkSpan] = []) {
            self.id = id
            self.text = text
            self.spans = spans.isEmpty ? [] : StyledText(text: text, spans: spans).spans
        }
    }

    let paragraphs: [Paragraph]

    /// The editor text: one line per paragraph.
    var text: String { paragraphs.map(\.text).joined(separator: "\n") }

    /// The editor text with the marks of every paragraph.
    var styledText: StyledText {
        var offset = 0
        var spans: [MarkSpan] = []
        for paragraph in paragraphs {
            spans += paragraph.spans.map {
                MarkSpan(start: $0.start + offset, end: $0.end + offset, marks: $0.marks)
            }
            offset += paragraph.text.utf16.count + 1
        }
        return StyledText(text: text, spans: spans)
    }

    /// `nil` for rich, unknown, malformed or ambiguous content, which must stay read-only.
    init?(content: String) {
        let first = content.trimmingCharacters(in: .whitespacesAndNewlines).first
        guard first == "{" || first == "[" else {
            paragraphs = content.components(separatedBy: "\n").map { Paragraph(id: nil, text: $0) }
            return
        }
        guard let root = try? JSONSerialization.jsonObject(with: Data(content.utf8)) as? [String: Any],
              Set(root.keys) == ["version", "blocks"],
              let version = root["version"] as? NSNumber, !Self.isBoolean(version), version == 1,
              let blocks = root["blocks"] as? [[String: Any]] else { return nil }
        let parsed = blocks.compactMap(Self.paragraph)
        guard parsed.count == blocks.count, Set(parsed.compactMap(\.id)).count == parsed.count else { return nil }
        paragraphs = parsed
    }

    /// The version-1 document holding `text`. A paragraph keeps its id when its line is unchanged, or else when it is
    /// edited in place; added lines get new ids and removed lines drop theirs.
    func saving(_ text: String, newID: () -> String = { UUID().uuidString }) throws -> String {
        try saving(StyledText(text: text), newID: newID)
    }

    /// As `saving(_:newID:)` for formatted text: children are the paragraph's runs with canonical marks, adjacent
    /// equal runs merged and empty runs dropped. A document without marks is written exactly as before.
    func saving(_ styled: StyledText, newID: () -> String = { UUID().uuidString }) throws -> String {
        let formatted = styled.lines()
        let lines = formatted.map(\.text)
        var removed = Set<Int>()
        var inserted = Set<Int>()
        for change in lines.difference(from: paragraphs.map(\.text)) {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }
        var old = 0
        var blocks: [SavedBlock] = []
        for index in lines.indices {
            // Removed lines with no replacement at this position are dropped.
            while removed.contains(old) && !inserted.contains(index) { old += 1 }
            var id: String?
            // Either both sides changed (an edit in place) or neither did (the same line).
            if old < paragraphs.count, removed.contains(old) == inserted.contains(index) {
                id = paragraphs[old].id
                old += 1
            }
            blocks.append(.init(id: id ?? newID(), children: Self.children(of: formatted[index])))
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(SavedDocument(blocks: blocks))
        guard let document = String(bytes: data, encoding: .utf8) else {
            throw CocoaError(.fileWriteInapplicableStringEncoding)
        }
        return document
    }

    private static func paragraph(_ block: [String: Any]) -> Paragraph? {
        guard Set(block.keys).isSubset(of: ["id", "type", "children", "checked"]),
              let id = block["id"] as? String, !id.isEmpty,
              block["type"] as? String == "paragraph",
              isUnchecked(block["checked"]),
              let children = block["children"] as? [[String: Any]] else { return nil }
        let runs = children.compactMap(run)
        guard runs.count == children.count else { return nil }
        var spans: [MarkSpan] = []
        var offset = 0
        for run in runs {
            let length = run.text.utf16.count
            if !run.marks.isEmpty && length > 0 {
                spans.append(MarkSpan(start: offset, end: offset + length, marks: run.marks))
            }
            offset += length
        }
        return Paragraph(id: id, text: runs.map(\.text).joined(), spans: spans)
    }

    /// A child with only `text` and, when present, an array of distinct known mark names; anything else fails closed.
    private static func run(_ child: [String: Any]) -> (text: String, marks: MarkSet)? {
        guard Set(child.keys).isSubset(of: ["text", "marks"]),
              // A line break inside one paragraph would become two paragraphs on save.
              let text = child["text"] as? String, !text.unicodeScalars.contains("\n") else { return nil }
        guard let raw = child["marks"] else { return (text, []) }
        guard let names = raw as? [String], let marks = MarkSet(names: names) else { return nil }
        return (text, marks)
    }

    private static func children(of line: (text: String, spans: [MarkSpan])) -> [SavedChild] {
        guard !line.spans.isEmpty else { return [SavedChild(text: line.text)] }
        let units = Array(line.text.utf16)
        var result: [SavedChild] = []
        var offset = 0
        func add(_ range: Range<Int>, _ marks: MarkSet) {
            guard !range.isEmpty else { return }
            result.append(SavedChild(text: String(decoding: units[range], as: UTF16.self), marks: marks.names))
        }
        for span in line.spans {
            add(offset..<span.start, [])
            add(span.start..<span.end, span.marks)
            offset = span.end
        }
        add(offset..<units.count, [])
        return result
    }

    private static func isUnchecked(_ value: Any?) -> Bool {
        guard let value else { return true }
        guard let number = value as? NSNumber, isBoolean(number) else { return false }
        return !number.boolValue
    }

    private static func isBoolean(_ number: NSNumber) -> Bool {
        CFGetTypeID(number) == CFBooleanGetTypeID()
    }
}

private struct SavedChild: Encodable {
    let text: String
    var marks: [String] = []
}

private struct SavedBlock: Encodable {
    let id: String
    var type = "paragraph"
    let children: [SavedChild]
    var checked = false
}

private struct SavedDocument: Encodable {
    var version = 1
    let blocks: [SavedBlock]
}

/// The note as the service stores it; `rawContent` is never rewritten by opening it.
struct EditorNote: Equatable, Sendable {
    enum Access: Equatable, Sendable {
        case full
        case readOnly
    }

    let id: String
    let title: String?
    let rawContent: String?
    let access: Access
    var version: Int64?
    var isFavorite = false
    var parentId: String?

    /// `nil` when the content cannot be edited as plain text; missing content fails closed.
    var document: NoteDocument? { rawContent.flatMap(NoteDocument.init(content:)) }
}

enum EditorNoteError: Error, Equatable, Sendable {
    case sessionEnded
    case sessionChanged
    case unavailable
    case notFound
}

protocol EditorNoteRepository: Sendable {
    func load(id: String, for identity: SessionIdentity) async throws -> EditorNote
}
