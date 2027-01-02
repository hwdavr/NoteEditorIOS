import Foundation

/// One protected block, code, a Mermaid diagram or a bookmark: a range of whole lines, `end` excluding the line break
/// after its last line. A bookmark's text is its address. `language` is `nil` except for code that stores one.
struct CodeRange: Codable, Equatable, Sendable {
    let id: String
    var start: Int
    var end: Int
    var language: String?
    /// A Mermaid diagram rather than code; it has no language.
    var diagram = false
    var bookmark: BookmarkDetails?

    /// A code block proper, with a language and colored lines.
    var isCode: Bool { !diagram && bookmark == nil }

    /// Neither `diagram` nor `bookmark` is a key: a stored draft keeps each in a list of its own.
    private enum CodingKeys: String, CodingKey { case id, start, end, language }

    /// The language a new block stores.
    static let plainText = "plaintext"

    func shifted(by delta: Int) -> CodeRange {
        CodeRange(id: id, start: start + delta, end: end + delta, language: language, diagram: diagram,
                  bookmark: bookmark)
    }

    func holds(_ offset: Int) -> Bool { offset >= start && offset <= end }
}

/// A part of the body that has its own field: one run of text lines between blocks, or one code block. The cursor and
/// a selection stay inside one part. The line breaks between parts belong to none.
struct BodyPart: Equatable, Sendable, Identifiable {
    /// Stays the same while the part is edited: a block's identity, or the block that the text run follows.
    let id: String
    let start: Int
    let end: Int
    var code: CodeRange?

    var range: Range<Int> { start..<end }
    func holds(_ offset: Int) -> Bool { offset >= start && offset <= end }
}

/// A changed body with the cursor that goes with it.
struct BodyEdit: Equatable, Sendable {
    let text: StyledText
    let selection: TextSelection
}

extension StyledText {
    private static let newLine = UInt16(0x0A)

    /// Sorted, not overlapping and each covering whole lines.
    static func normalizedCodes(_ input: [CodeRange], units: [UInt16]) -> [CodeRange] {
        var covered = -1
        var seen = Set<String>()
        return input.sorted { $0.start < $1.start }.filter { code in
            guard code.start > covered, code.start >= 0, code.end >= code.start, code.end <= units.count,
                  code.start == 0 || units[code.start - 1] == newLine,
                  code.end == units.count || units[code.end] == newLine,
                  seen.insert(code.id).inserted else { return false }
            covered = code.end
            return true
        }
    }

    /// Strict check of stored code ranges.
    static func codesAreValid(_ codes: [CodeRange], text: String) -> Bool {
        normalizedCodes(codes, units: Array(text.utf16)).count == codes.count && codes.allSatisfy { !$0.id.isEmpty }
    }

    func code(containing offset: Int) -> CodeRange? { codes.first { $0.holds(offset) } }

    func code(id: String) -> CodeRange? { codes.first { $0.id == id } }

    func codeText(_ code: CodeRange) -> String {
        (text as NSString).substring(with: NSRange(location: code.start, length: code.end - code.start))
    }

    var parts: [BodyPart] {
        var result: [BodyPart] = []
        var cursor = 0
        var previous = "head"
        for code in codes {
            if code.start > cursor {
                result.append(BodyPart(id: "text:\(previous)", start: cursor, end: code.start - 1))
            }
            result.append(BodyPart(id: code.id, start: code.start, end: code.end, code: code))
            cursor = code.end + 1
            previous = code.id
        }
        if cursor <= length { result.append(BodyPart(id: "text:\(previous)", start: cursor, end: length)) }
        return result
    }

    func part(containing offset: Int) -> BodyPart? { parts.first { $0.holds(offset) } }

    /// The selection, cut to the part it starts in.
    func inOnePart(_ selection: TextSelection) -> TextSelection {
        guard !codes.isEmpty else { return selection }
        let range = selection.clamped(to: length)
        guard let part = part(containing: range.start), range.end > part.end else { return range }
        return TextSelection(start: range.start, end: part.end)
    }

    /// Where the cursor goes on a newly shown body: the end of its last run of text.
    var endOfText: TextSelection { .caret(parts.last { $0.code == nil }?.end ?? length) }

    /// Code ranges after a change that stayed inside one part. A range the change crosses is dropped, which keeps its
    /// lines as text.
    func shiftedCodes(by change: Change) -> [CodeRange] {
        let removedEnd = change.start + change.removedCount
        let delta = change.insertedCount - change.removedCount
        return codes.compactMap { code in
            if code.holds(change.start) && removedEnd <= code.end {
                var grown = code
                grown.end += delta
                return grown
            }
            if code.end < change.start { return code }
            if code.start >= removedEnd { return code.shifted(by: delta) }
            return nil
        }
    }

    // MARK: Block operations

    /// Replaces `removed` units at `location`, a line boundary, moving everything after it; `codes` are given as they
    /// stand afterwards.
    func splicing(
        at location: Int, removing removed: Int, inserting inserted: String, codes newCodes: [CodeRange]
    ) -> StyledText {
        let delta = inserted.utf16.count - removed
        let after = location + removed
        let newText = (text as NSString).replacingCharacters(
            in: NSRange(location: location, length: removed), with: inserted
        )
        return StyledText(
            text: newText,
            spans: spans.compactMap { span in
                if span.end <= location { return span }
                guard span.start >= after else { return nil }
                return MarkSpan(start: span.start + delta, end: span.end + delta, marks: span.marks)
            },
            formulas: formulas.compactMap {
                if $0.offset < location { return $0 }
                return $0.offset >= after ? $0.shifted(by: delta) : nil
            },
            links: links.compactMap {
                if $0.end <= location { return $0 }
                return $0.start >= after ? $0.shifted(by: delta) : nil
            },
            blocks: blocks.compactMap {
                if $0.start < location { return $0 }
                return $0.start >= after ? $0.shifted(by: delta) : nil
            },
            codes: newCodes
        )
    }

    /// An empty code block for the Code tile, or an empty diagram for the Mermaid tile: in place of a blank line, else after the last line the cursor or
    /// selection touches, opening it first when it is a closed toggle. A cursor in code puts the block after that one.
    func insertingCodeBlock(_ selection: TextSelection, id: String, diagram: Bool = false) -> BodyEdit {
        let range = selection.clamped(to: length)
        let last = range.isCollapsed ? range.start : max(range.end - 1, range.start)
        let inside = code(containing: last)
        let start = lineStart(of: last)
        let end = inside?.end ?? lineRange(from: start).upperBound
        if range.isCollapsed && inside == nil && start == end {
            let new = newBlock(id, at: start, diagram: diagram)
            let body = StyledText(text: text, spans: spans, formulas: formulas, links: links, blocks: blocks,
                                  codes: codes + [new])
            return BodyEdit(text: body, selection: .caret(start))
        }
        let closed = blocks.contains { $0.start == start && $0.type == .toggle && !$0.isOpen }
        let open = closed ? togglingOpen(at: start) : self
        let new = newBlock(id, at: end + 1, diagram: diagram)
        let moved = codes.map { $0.start > end ? $0.shifted(by: 1) : $0 }
        return BodyEdit(text: open.splicing(at: end, removing: 0, inserting: "\n", codes: moved + [new]),
                        selection: .caret(end + 1))
    }

    private func newBlock(_ id: String, at offset: Int, diagram: Bool) -> CodeRange {
        CodeRange(id: id, start: offset, end: offset, language: diagram ? nil : CodeRange.plainText, diagram: diagram)
    }

    /// The block with all of its text replaced and the cursor after it; `nil` when there is no such block or it
    /// already holds that text.
    func replacingBlockSource(_ id: String, with source: String) -> BodyEdit? {
        guard let block = code(id: id), codeText(block) != source else { return nil }
        let end = block.start + source.utf16.count
        let delta = end - block.end
        let changed = codes.map { code in
            if code.id == id {
                var grown = code
                grown.end = end
                return grown
            }
            return code.start > block.end ? code.shifted(by: delta) : code
        }
        let text = splicing(at: block.start, removing: block.end - block.start, inserting: source, codes: changed)
        return BodyEdit(text: text, selection: .caret(end))
    }

    /// The block in another language; `nil` when there is no such block or it already stores that name.
    func settingCodeLanguage(_ id: String, _ language: String) -> StyledText? {
        guard let block = code(id: id), block.isCode, block.language != language else { return nil }
        let changed = codes.map { code in
            var code = code
            if code.id == id { code.language = language }
            return code
        }
        return splicing(at: block.start, removing: 0, inserting: "", codes: changed)
    }

    /// Deletes a block with its lines; `nil` when there is no such block.
    func removingCodeBlock(_ id: String) -> BodyEdit? {
        guard let code = code(id: id) else { return nil }
        let location: Int
        let removed: Int
        if code.end < length {
            (location, removed) = (code.start, code.end - code.start + 1)
        } else if code.start > 0 {
            (location, removed) = (code.start - 1, code.end - code.start + 1)
        } else {
            (location, removed) = (0, length)
        }
        let others = codes.filter { $0.id != id }.map { $0.start > code.end ? $0.shifted(by: -removed) : $0 }
        let body = splicing(at: location, removing: removed, inserting: "", codes: others)
        return BodyEdit(text: body, selection: .caret(body.textPosition(location)))
    }

    /// A blank Body line with the cursor in the empty space above a block, where no text line is.
    func insertingBodyLine(before id: String) -> BodyEdit? {
        guard let code = code(id: id), code.start == 0 || self.code(containing: code.start - 1) != nil else {
            return nil
        }
        let moved = codes.map { $0.start >= code.start ? $0.shifted(by: 1) : $0 }
        return BodyEdit(text: splicing(at: code.start, removing: 0, inserting: "\n", codes: moved),
                        selection: .caret(code.start))
    }

    /// As above, in the empty space below a block.
    func insertingBodyLine(after id: String) -> BodyEdit? {
        guard let code = code(id: id), code.end == length || self.code(containing: code.end + 1) != nil else {
            return nil
        }
        let moved = codes.map { $0.start > code.end ? $0.shifted(by: 1) : $0 }
        return BodyEdit(text: splicing(at: code.end, removing: 0, inserting: "\n", codes: moved),
                        selection: .caret(code.end + 1))
    }

    /// Backspace before the first character of a part, which changes no text in its field. A typed line loses its
    /// type; a blank Body line after a block is removed and the cursor goes to the end of the code. `nil` otherwise:
    /// a block is never removed and text is never joined to code.
    func backspaceAtPartStart(_ selection: TextSelection) -> BodyEdit? {
        guard selection.isCollapsed, let part = part(containing: selection.start), part.code == nil,
              part.start == selection.start else { return nil }
        if blocks.contains(where: { $0.start == part.start }) {
            return BodyEdit(text: with(blocks: blocks.filter { $0.start != part.start }), selection: selection)
        }
        guard part.start > 0, lineRange(from: part.start).isEmpty else { return nil }
        let above = part.start - 1
        let moved = codes.map { $0.start > above ? $0.shifted(by: -1) : $0 }
        let body = splicing(at: above, removing: 1, inserting: "", codes: moved)
        // Below a card, the cursor stays in the lines that follow the removed one, if any.
        let belowCard = part.end > part.start && code(containing: above)?.bookmark != nil
        return BodyEdit(text: body, selection: .caret(belowCard ? part.start : body.textPosition(above)))
    }

    /// Forward Delete at the end of a part: only a blank Body line directly before a block is removed.
    func deletingForwardAtPartEnd(_ selection: TextSelection) -> BodyEdit? {
        guard selection.isCollapsed, let part = part(containing: selection.start), part.code == nil,
              part.end == selection.start, part.end < length, lineRange(from: lineStart(of: part.end)).isEmpty,
              !blocks.contains(where: { $0.start == part.end }) else { return nil }
        let moved = codes.map { $0.start > part.end ? $0.shifted(by: -1) : $0 }
        let body = splicing(at: part.end, removing: 1, inserting: "", codes: moved)
        return BodyEdit(text: body, selection: body.textSelection(selection))
    }
}

/// The four starters of a diagram (mermaid-diagrams#AC-002).
enum MermaidTemplate: CaseIterable, Sendable {
    case flowchart, sequence, classDiagram, state

    var source: String {
        switch self {
        case .flowchart: "flowchart TD\nA[Start]\nB[Finish]\nA --> B"
        case .sequence: "sequenceDiagram\nparticipant A\nparticipant B\nA->>B: Hello"
        case .classDiagram: "classDiagram\nclass A\nclass B\nA --> B"
        case .state: "stateDiagram-v2\nstate A\nstate B\n[*] --> A\nA --> B"
        }
    }

    /// A starter replaces nothing the user wrote: the source is empty or is still one of the starters.
    static func replaceableWithoutAsking(_ source: String) -> Bool {
        source.isEmpty || allCases.contains { $0.source.utf16.elementsEqual(source.utf16) }
    }
}
