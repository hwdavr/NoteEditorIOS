import Foundation

/// Stored content the plain-text editor can write back without losing anything: empty content, text that is not a
/// JSON object or array, or a version-1 document of unchecked, unmarked paragraphs without unknown keys.
struct NoteDocument: Equatable, Sendable {
    struct Paragraph: Equatable, Sendable {
        /// `nil` until the text is saved as a document for the first time.
        let id: String?
        let text: String
    }

    let paragraphs: [Paragraph]

    /// The editor text: one line per paragraph.
    var text: String { paragraphs.map(\.text).joined(separator: "\n") }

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
        let lines = text.components(separatedBy: "\n")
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
        for (index, line) in lines.enumerated() {
            // Removed lines with no replacement at this position are dropped.
            while removed.contains(old) && !inserted.contains(index) { old += 1 }
            var id: String?
            // Either both sides changed (an edit in place) or neither did (the same line).
            if old < paragraphs.count, removed.contains(old) == inserted.contains(index) {
                id = paragraphs[old].id
                old += 1
            }
            blocks.append(.init(id: id ?? newID(), children: [.init(text: line)]))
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
        let texts = children.compactMap(plainText)
        guard texts.count == children.count else { return nil }
        return Paragraph(id: id, text: texts.joined())
    }

    private static func plainText(_ child: [String: Any]) -> String? {
        guard Set(child.keys).isSubset(of: ["text", "marks"]),
              child["marks"] == nil || (child["marks"] as? [Any])?.isEmpty == true,
              // A line break inside one paragraph would become two paragraphs on save.
              let text = child["text"] as? String, !text.unicodeScalars.contains("\n") else { return nil }
        return text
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
