import Foundation

/// Stored content the editor can write back without losing anything: empty content, text that is not a JSON object
/// or array, or a version-1 document of paragraphs and basic blocks whose children carry only text and
/// the five marks.
struct NoteDocument: Equatable, Sendable {
    struct Paragraph: Equatable, Sendable {
        /// `nil` until the text is saved as a document for the first time.
        let id: String?
        let text: String
        /// Marks over `text` (UTF-16 offsets, canonical); empty for an unformatted paragraph.
        let spans: [MarkSpan]
        let formulas: [FormulaElement]
        let links: [LinkSpan]
        /// The type of a line that is not body text, with its start at 0; `nil` for body text.
        let block: LineBlock?
        /// Set for a code block, whose `text` keeps its line breaks and whose ranges are those of this paragraph.
        let code: Code?

        struct Code: Equatable, Sendable {
            /// `nil` for a block stored without a language, and for a diagram.
            let language: String?
            var diagram = false
            /// Set for a bookmark, whose `text` is its address.
            var bookmark: BookmarkDetails?
        }

        init(
            id: String?, text: String, spans: [MarkSpan] = [], formulas: [FormulaElement] = [],
            links: [LinkSpan] = [], block: LineBlock? = nil, code: Code? = nil
        ) {
            self.id = id
            self.text = text
            let styled = StyledText(text: text, spans: spans, formulas: formulas, links: links)
            self.spans = styled.spans
            self.formulas = styled.formulas
            self.links = styled.links
            self.block = block
            self.code = code
        }
    }

    let paragraphs: [Paragraph]

    /// The editor text: one line per paragraph.
    var text: String { paragraphs.map(\.text).joined(separator: "\n") }

    /// The editor text with the marks of every paragraph.
    var styledText: StyledText {
        var offset = 0
        var spans: [MarkSpan] = []
        var formulas: [FormulaElement] = []
        var links: [LinkSpan] = []
        var blocks: [LineBlock] = []
        var codes: [CodeRange] = []
        for paragraph in paragraphs {
            if let code = paragraph.code, let id = paragraph.id {
                codes.append(CodeRange(id: id, start: offset, end: offset + paragraph.text.utf16.count,
                                       language: code.language, diagram: code.diagram, bookmark: code.bookmark))
            }
            if let block = paragraph.block { blocks.append(block.moved(to: offset)) }
            links += paragraph.links.map { $0.shifted(by: offset) }
            spans += paragraph.spans.map {
                MarkSpan(start: $0.start + offset, end: $0.end + offset, marks: $0.marks)
            }
            formulas += paragraph.formulas.map { $0.shifted(by: offset) }
            offset += paragraph.text.utf16.count + 1
        }
        return StyledText(text: text, spans: spans, formulas: formulas, links: links, blocks: blocks, codes: codes)
    }

    /// `nil` for rich, unknown, malformed or ambiguous content, which must stay read-only.
    init?(content: String) { self.init(content: content, standIns: false) }

    /// A read-only view of a document that only bookmarks make unreadable: each such bookmark is a stand-in, which is
    /// shown and never written. `nil` when anything else cannot be kept.
    init?(protecting content: String) { self.init(content: content, standIns: true) }

    private init?(content: String, standIns: Bool) {
        let first = content.trimmingCharacters(in: .whitespacesAndNewlines).first
        guard first == "{" || first == "[" else {
            paragraphs = content.components(separatedBy: "\n").map { Paragraph(id: nil, text: $0) }
            return
        }
        guard let root = try? JSONSerialization.jsonObject(with: Data(content.utf8)) as? [String: Any],
              Set(root.keys) == ["version", "blocks"],
              let version = root["version"] as? NSNumber, !Self.isBoolean(version), version == 1,
              let blocks = root["blocks"] as? [[String: Any]],
              let rawBlocks = RawJSON.arrayProperty(content, key: "blocks"), rawBlocks.count == blocks.count else {
            return nil
        }
        var seen = Set<String>()
        let parsed = zip(blocks, rawBlocks).compactMap { block, raw -> Paragraph? in
            let read = Self.paragraph(block, raw: raw)
            guard standIns else { return read }
            if let read, let id = read.id, seen.insert(id).inserted { return read }
            return block["type"] as? String == SavedBlock.bookmark ? Self.standIn() : nil
        }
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
        // A stand-in would replace the stored bookmark it stands for.
        guard styled.codes.allSatisfy({ $0.bookmark?.isAvailable != false }) else {
            throw CocoaError(.fileWriteInapplicableStringEncoding)
        }
        if !styled.formulas.isEmpty { return try savingFormulas(styled, newID: newID) }
        let formatted = styled.lines()
        // A code block keeps its own identity, so only text lines are matched with stored text lines.
        let textLines = formatted.filter { $0.code == nil }.map(\.text)
        let stored = paragraphs.filter { $0.code == nil }
        var removed = Set<Int>()
        var inserted = Set<Int>()
        for change in textLines.difference(from: stored.map(\.text)) {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }
        var old = 0
        var blocks: [SavedBlock] = []
        var index = 0
        for line in formatted {
            if let code = line.code {
                blocks.append(.init(id: code.id, line: line))
                continue
            }
            // Removed lines with no replacement at this position are dropped.
            while removed.contains(old) && !inserted.contains(index) { old += 1 }
            var id: String?
            // Either both sides changed (an edit in place) or neither did (the same line).
            if old < stored.count, removed.contains(old) == inserted.contains(index) {
                id = stored[old].id
                old += 1
            }
            blocks.append(.init(id: id ?? newID(), line: line))
            index += 1
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(SavedDocument(blocks: blocks))
        guard let document = String(bytes: data, encoding: .utf8) else {
            throw CocoaError(.fileWriteInapplicableStringEncoding)
        }
        return document
    }

    /// Preserve original formula JSON verbatim, including unknown fields and numeric precision.
    private func savingFormulas(_ styled: StyledText, newID: () -> String) throws -> String {
        let ordinary = StyledText(text: styled.text, spans: styled.spans, links: styled.links, blocks: styled.blocks,
                                  codes: styled.codes)
        let template = try saving(ordinary, newID: newID)
        guard let root = try JSONSerialization.jsonObject(with: Data(template.utf8)) as? [String: Any],
              let blocks = root["blocks"] as? [[String: Any]] else {
            throw CocoaError(.fileWriteInapplicableStringEncoding)
        }
        let lines = styled.lines()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var offset = 0
        var result: [String] = []
        for index in lines.indices {
            let line = lines[index]
            let units = Array(line.text.utf16)
            if let code = line.code {
                result.append(try Self.encodedString(SavedBlock(id: code.id, line: line), using: encoder))
                offset += units.count + 1
                continue
            }
            let formulas = styled.formulas.filter { $0.offset >= offset && $0.offset < offset + units.count }
            var children: [String] = []
            var start = 0
            func appendText(_ end: Int) throws {
                guard start < end else { return }
                let text = String(decoding: units[start..<end], as: UTF16.self)
                let spans = line.spans.compactMap { span -> MarkSpan? in
                    let left = max(start, span.start)
                    let right = min(end, span.end)
                    return left < right ? MarkSpan(start: left - start, end: right - start, marks: span.marks) : nil
                }
                let links = line.links.compactMap { $0.clipped(to: start..<end)?.shifted(by: -start) }
                for child in Self.children(of: StyledLine(text: text, spans: spans, links: links)) {
                    children.append(try Self.encodedString(child, using: encoder))
                }
            }
            for formula in formulas {
                let position = formula.offset - offset
                try appendText(position)
                guard let payload = try? JSONSerialization.jsonObject(with: Data(formula.originalPayload.utf8))
                    as? [String: Any], payload["type"] as? String == "formula",
                    payload["source"] as? String == formula.source else {
                    throw CocoaError(.fileWriteInapplicableStringEncoding)
                }
                children.append(formula.originalPayload)
                start = position + 1
            }
            try appendText(units.count)
            if children.isEmpty { children.append(try Self.encodedString(SavedChild(text: ""), using: encoder)) }
            let encodedID = try Self.encodedBlockID(blocks[index], using: encoder)
            result.append("{\"id\":\(encodedID),\"type\":\"\(SavedBlock.type(of: line))\",\"children\":["
                + children.joined(separator: ",") + "],\"checked\":\(line.block?.checked ?? false)"
                + (SavedBlock.expanded(of: line).map { ",\"expanded\":\($0)" } ?? "") + "}")
            offset += units.count + 1
        }
        return "{\"version\":1,\"blocks\":[" + result.joined(separator: ",") + "]}"
    }

    private static func encodedString<T: Encodable>(_ value: T, using encoder: JSONEncoder) throws -> String {
        guard let text = String(bytes: try encoder.encode(value), encoding: .utf8) else {
            throw CocoaError(.fileWriteInapplicableStringEncoding)
        }
        return text
    }

    private static func encodedBlockID(_ block: [String: Any], using encoder: JSONEncoder) throws -> String {
        guard let id = block["id"] as? String else { throw CocoaError(.fileWriteInapplicableStringEncoding) }
        return try encodedString(id, using: encoder)
    }

    /// A code block or diagram of one run of unmarked text; anything else that saving would lose fails closed. A
    /// diagram has no language.
    private static func codeParagraph(_ block: [String: Any], diagram: Bool) -> Paragraph? {
        let keys: Set = ["id", "type", "children", "checked"]
        guard Set(block.keys).isSubset(of: diagram ? keys : keys.union(["language"])),
              let id = block["id"] as? String, !id.isEmpty,
              flag(block, "checked", default: false) == false,
              block["language"] == nil || block["language"] is String,
              let text = unmarkedText(block) else { return nil }
        return Paragraph(id: id, text: text, code: .init(language: block["language"] as? String, diagram: diagram))
    }

    /// A bookmark is editable only with a valid address stored as it is, and one unmarked run of text as its title.
    private static func bookmarkParagraph(_ block: [String: Any]) -> Paragraph? {
        guard Set(block.keys).isSubset(of: ["id", "type", "children", "checked", "url", "description"]),
              let id = block["id"] as? String, !id.isEmpty,
              flag(block, "checked", default: false) == false,
              block["description"] == nil || block["description"] is String,
              let url = block["url"] as? String,
              BookmarkAddress.accepted(url)?.utf16.elementsEqual(url.utf16) == true,
              let title = unmarkedText(block) else { return nil }
        let details = BookmarkDetails(title: title, description: block["description"] as? String)
        return Paragraph(id: id, text: url, code: .init(language: nil, bookmark: details))
    }

    private static func standIn() -> Paragraph {
        Paragraph(id: UUID().uuidString, text: "", code: .init(language: nil, bookmark: .unavailable))
    }

    /// The text of a block's one child when that child is a run without marks.
    private static func unmarkedText(_ block: [String: Any]) -> String? {
        guard let children = block["children"] as? [[String: Any]], children.count == 1,
              Set(children[0].keys).isSubset(of: ["text", "marks"]),
              children[0]["marks"] == nil || (children[0]["marks"] as? [Any])?.isEmpty == true else { return nil }
        return children[0]["text"] as? String
    }

    private static func paragraph(_ block: [String: Any], raw: String) -> Paragraph? {
        let type = block["type"] as? String
        if type == SavedBlock.bookmark { return bookmarkParagraph(block) }
        if type == SavedBlock.code || type == SavedBlock.mermaid {
            return codeParagraph(block, diagram: type == SavedBlock.mermaid)
        }
        guard Set(block.keys).isSubset(of: ["id", "type", "children", "checked", "expanded"]),
              let id = block["id"] as? String, !id.isEmpty,
              let kind = lineKind(block),
              let children = block["children"] as? [[String: Any]],
              let rawChildren = RawJSON.arrayProperty(raw, key: "children"), rawChildren.count == children.count else {
            return nil
        }
        var spans: [MarkSpan] = []
        var formulas: [FormulaElement] = []
        var links: [LinkSpan] = []
        var text = ""
        var offset = 0
        for (index, child) in children.enumerated() {
            if child["type"] as? String == "formula" {
                guard let source = child["source"] as? String else { return nil }
                formulas.append(FormulaElement(offset: offset, source: source, originalPayload: rawChildren[index]))
                text.append("\u{FFFC}")
                offset += 1
            } else {
                guard let run = run(child) else { return nil }
                let length = run.text.utf16.count
                if !run.marks.isEmpty && length > 0 {
                    spans.append(MarkSpan(start: offset, end: offset + length, marks: run.marks))
                }
                if let target = run.target, length > 0 {
                    links.append(LinkSpan(start: offset, end: offset + length, targetId: target))
                }
                text.append(run.text)
                offset += length
            }
        }
        return Paragraph(id: id, text: text, spans: spans, formulas: formulas, links: links, block: kind.block)
    }

    /// A child with `text`, an optional array of distinct known mark names and an optional note link; anything else
    /// fails closed.
    private static func run(_ child: [String: Any]) -> ParsedRun? {
        guard Set(child.keys).isSubset(of: ["text", "marks", "linkTargetId", "inlineId"]),
              // A line break inside one paragraph would become two paragraphs on save.
              let text = child["text"] as? String, !text.unicodeScalars.contains("\n"),
              let link = linkTarget(of: child) else { return nil }
        guard let raw = child["marks"] else { return ParsedRun(text: text, marks: [], target: link.target) }
        guard let names = raw as? [String], let marks = MarkSet(names: names) else { return nil }
        return ParsedRun(text: text, marks: marks, target: link.target)
    }

    /// `nil` when the link fields are unsupported: a link names one non-blank target, and an inline id, when
    /// present, repeats it.
    private static func linkTarget(of child: [String: Any]) -> (target: String?, Void)? {
        guard child["linkTargetId"] != nil || child["inlineId"] != nil else { return (nil, ()) }
        guard let target = child["linkTargetId"] as? String,
              !target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              child["inlineId"] == nil || child["inlineId"] as? String == target else { return nil }
        return (target, ())
    }

    /// The runs of a line: stretches of equal marks and link; an empty line keeps one.
    fileprivate static func children(of line: StyledLine) -> [SavedChild] {
        guard !line.spans.isEmpty || !line.links.isEmpty else { return [SavedChild(text: line.text)] }
        let units = Array(line.text.utf16)
        let edges = Set([0, units.count] + line.spans.flatMap { [$0.start, $0.end] }
            + line.links.flatMap { [$0.start, $0.end] }).sorted()
        return zip(edges, edges.dropFirst()).map { lower, upper in
            let marks = line.spans.first { $0.start <= lower && $0.end >= upper }?.marks ?? []
            let target = line.links.first { $0.start <= lower && $0.end >= upper }?.targetId
            return SavedChild(text: String(decoding: units[lower..<upper], as: UTF16.self), marks: marks.names,
                              linkTargetId: target, inlineId: target)
        }
    }

    /// A line is body text or a basic block. Only a to-do is ticked, and only a toggle says whether it is open.
    /// `nil` for any other block.
    private static func lineKind(_ block: [String: Any]) -> (block: LineBlock?, Void)? {
        guard let name = block["type"] as? String,
              let ticked = flag(block, "checked", default: false),
              let open = flag(block, "expanded", default: true) else { return nil }
        let type = BlockType(storedName: name)
        guard type != nil || name == SavedBlock.paragraph, type == .todo || !ticked,
              type == .toggle || block["expanded"] == nil else { return nil }
        return (type.map { LineBlock(start: 0, checked: ticked, type: $0, isOpen: open) }, ())
    }

    /// The boolean under `key`, or `missing` when there is none; `nil` when the value is not a boolean.
    private static func flag(_ block: [String: Any], _ key: String, default missing: Bool) -> Bool? {
        guard let value = block[key] else { return missing }
        guard let number = value as? NSNumber, isBoolean(number) else { return nil }
        return number.boolValue
    }

    private static func isBoolean(_ number: NSNumber) -> Bool {
        CFGetTypeID(number) == CFBooleanGetTypeID()
    }
}

private struct ParsedRun {
    let text: String
    let marks: MarkSet
    let target: String?
}

private struct SavedChild: Encodable {
    let text: String
    var marks: [String] = []
    var linkTargetId: String?
    var inlineId: String?
}

private struct SavedBlock: Encodable {
    static let paragraph = "paragraph"
    static let code = "code"
    static let mermaid = "mermaid"
    static let bookmark = "web_bookmark"
    let id: String
    let type: String
    /// Written for a code block that has one.
    let language: String?
    let children: [SavedChild]
    let checked: Bool
    /// Written for a toggle only.
    let expanded: Bool?
    /// The address and description of a bookmark, whose one child is its title.
    let url: String?
    let description: String?

    init(id: String, line: StyledLine) {
        self.id = id
        let bookmarked = line.code?.bookmark
        type = line.code.map { $0.diagram ? Self.mermaid : bookmarked == nil ? Self.code : Self.bookmark }
            ?? Self.type(of: line)
        language = line.code?.language
        url = bookmarked == nil ? nil : line.text
        description = bookmarked?.description
        children = bookmarked.map { [SavedChild(text: $0.title)] } ?? NoteDocument.children(of: line)
        checked = line.block?.checked ?? false
        expanded = Self.expanded(of: line)
    }

    static func expanded(of line: StyledLine) -> Bool? {
        line.block.flatMap { $0.type == .toggle ? $0.isOpen : nil }
    }

    static func type(of line: StyledLine) -> String { line.block?.type.rawValue ?? paragraph }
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

    /// What the editor shows: the document, the protected view of it, or else the content as text.
    var shownBody: StyledText {
        (document ?? rawContent.flatMap(NoteDocument.init(protecting:)))?.styledText
            ?? StyledText(text: rawContent ?? "")
    }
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
