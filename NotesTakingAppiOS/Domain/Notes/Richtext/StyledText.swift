import Foundation

/// Returns whether a LaTeX expression contains an excluded whole control word.
func containsExcludedFormulaCommand(_ source: String) -> Bool {
    let bytes = Array(source.utf8)
    var position = 0
    while position < bytes.count {
        guard bytes[position] == 92 else { position += 1; continue }
        position += 1
        guard position < bytes.count else { break }
        let start = position
        while position < bytes.count && ((65...90).contains(bytes[position]) || (97...122).contains(bytes[position])) {
            position += 1
        }
        if start == position {
            position += 1
        } else {
            let command = bytes[start..<position]
            if command.elementsEqual([108, 108]) || command.elementsEqual([103, 103]) { return true }
        }
    }
    return false
}

/// Reject literals AndroidMath silently drops or interprets differently from iosMath.
func formulaContainsUnsupportedLiteral(_ source: String) -> Bool {
    let units = Array(source.utf16)
    var index = 0
    while index < units.count {
        let unit = units[index]
        index += 1
        if unit == 92, index < units.count {
            if units[index] > 127 { return true }
            index += 1
        } else if unit > 127 || [36, 37, 35, 126, 39, 127].contains(unit) ||
                    (unit < 32 && ![9, 10, 13].contains(unit)) {
            return true
        }
    }
    return false
}

/// Bound explicit grouping before passing untrusted source to either native renderer.
func formulaExceedsNestingLimit(_ source: String) -> Bool {
    let bytes = Array(source.utf8)
    var depth = 0
    var index = 0
    while index < bytes.count {
        let current = bytes[index]
        index += 1
        if current == 92, index < bytes.count,
           !(65...90).contains(bytes[index]), !(97...122).contains(bytes[index]) {
            index += 1
        } else if current == 123 {
            depth += 1
            if depth > 64 { return true }
        } else if current == 125, depth > 0 {
            depth -= 1
        }
    }
    return false
}

protocol FormulaService: Sendable {
    func supports(_ source: String) async -> Bool
    func prepareForRendering(_ source: String) async -> FormulaRenderPreparation
    func preparedRenderModel(_ source: String) -> AnyObject?
    func payload(source: String, original: String?) throws -> String
}

/// A validated native render model owned by one active editor document.
/// iosMath's model is immutable after parsing, so passing its reference across the detached validation task is safe.
struct FormulaRenderPreparation: @unchecked Sendable {
    let isSupported: Bool
    let renderModel: AnyObject?
}

extension FormulaService {
    func prepareForRendering(_ source: String) async -> FormulaRenderPreparation {
        let isSupported = await supports(source)
        return FormulaRenderPreparation(
            isSupported: isSupported,
            renderModel: isSupported ? preparedRenderModel(source) : nil
        )
    }

    func preparedRenderModel(_ source: String) -> AnyObject? {
        // Optional for a service: without a model, only the supported answer is prepared.
        nil
    }
}

/// Editor text and its marks. Offsets are UTF-16 code units. The invariants hold after every construction: spans are
/// sorted, do not overlap, are not empty, carry marks, are merged with an equal neighbour and never cover a line break.
struct FormulaElement: Codable, Equatable, Sendable, CustomStringConvertible {
    let offset: Int
    let source: String
    let originalPayload: String

    var description: String { "FormulaElement(offset=\(offset))" }

    func shifted(by delta: Int) -> FormulaElement {
        FormulaElement(offset: offset + delta, source: source, originalPayload: originalPayload)
    }
}

/// One line of a `StyledText`, with offsets relative to the line.
struct StyledLine: Sendable {
    let text: String
    let spans: [MarkSpan]
    let links: [LinkSpan]
    /// The type of a line that is not body text, with its start at 0; `nil` for body text.
    var block: LineBlock?
    /// Set when the line stands for a whole code block, whose text keeps its line breaks.
    var code: CodeRange?
}

struct StyledText: Equatable, Sendable, ExpressibleByStringLiteral {
    let text: String
    let spans: [MarkSpan]
    let formulas: [FormulaElement]
    let links: [LinkSpan]
    let blocks: [LineBlock]
    let codes: [CodeRange]
    /// UTF-16 length of `text`.
    let length: Int

    static let empty = StyledText(text: "")

    init(stringLiteral value: String) { self.init(text: value) }

    /// Restores the invariants for any input: ranges are clamped, empty or unmarked spans dropped, overlaps cut
    /// back to the earlier span, equal neighbours merged and line breaks removed from spans.
    init(
        text: String, spans: [MarkSpan] = [], formulas: [FormulaElement] = [], links: [LinkSpan] = [],
        blocks: [LineBlock] = [], codes: [CodeRange] = []
    ) {
        self.text = text
        let units = Array(text.utf16)
        length = units.count
        precondition(Self.formulasAreValid(formulas, text: text))
        let ranges = codes.isEmpty ? [] : Self.normalizedCodes(codes, units: units)
        self.codes = ranges
        // Code holds no marks, formulas, links or line types.
        func outside(_ offset: Int) -> Bool { !ranges.contains { $0.holds(offset) } }
        self.spans = (spans.isEmpty ? [] : Self.normalized(spans, units: units)).filter { outside($0.start) }
        self.formulas = formulas.sorted { $0.offset < $1.offset }.filter { outside($0.offset) }
        self.links = (links.isEmpty ? [] : Self.normalizedLinks(links, units: units)).filter { outside($0.start) }
        self.blocks = (blocks.isEmpty ? [] : Self.normalizedBlocks(blocks, units: units)).filter { outside($0.start) }
    }

    /// Callers guarantee that `spans` already satisfy the invariants.
    private init(
        trusted text: String, length: Int, spans: [MarkSpan], formulas: [FormulaElement], links: [LinkSpan],
        blocks: [LineBlock], codes: [CodeRange]
    ) {
        self.text = text
        self.codes = codes
        self.length = length
        self.spans = spans
        self.formulas = formulas
        self.links = links
        self.blocks = blocks
    }

    private static let lineBreak = UInt16(0x0A)

    private static func normalized(_ input: [MarkSpan], units: [UInt16]) -> [MarkSpan] {
        let sorted = input.sorted { $0.start < $1.start || ($0.start == $1.start && $0.end < $1.end) }
        var result: [MarkSpan] = []
        var covered = 0
        for span in sorted where !span.marks.isEmpty {
            var start = max(span.start, covered, 0)
            let end = min(span.end, units.count)
            while start < end {
                if units[start] == lineBreak { start += 1; continue }
                var stop = start
                while stop < end && units[stop] != lineBreak { stop += 1 }
                append(MarkSpan(start: start, end: stop, marks: span.marks), to: &result)
                start = stop
            }
            covered = max(covered, end)
        }
        return result
    }

    private static func append(_ span: MarkSpan, to result: inout [MarkSpan]) {
        if let last = result.last, last.end == span.start, last.marks == span.marks {
            result[result.count - 1].end = span.end
        } else {
            result.append(span)
        }
    }

    static func formulasAreValid(_ formulas: [FormulaElement], text: String) -> Bool {
        let units = Array(text.utf16)
        return Set(formulas.map(\.offset)).count == formulas.count && formulas.allSatisfy {
            $0.offset >= 0 && $0.offset < units.count && units[$0.offset] == 0xFFFC
        }
    }

    /// Strict check of stored spans: sorted, not overlapping, inside the text, marked, and no more than characters.
    static func isValid(_ spans: [MarkSpan], length: Int) -> Bool {
        guard spans.count <= length else { return false }
        var covered = 0
        for span in spans {
            guard span.start >= covered, span.start < span.end, span.end <= length, !span.marks.isEmpty else {
                return false
            }
            covered = span.end
        }
        return true
    }

    var isEmpty: Bool { length == 0 }

    /// The text of one line range, with spans shifted to it; used when a paragraph is written.
    func lines() -> [StyledLine] {
        let units = Array(text.utf16)
        var result: [StyledLine] = []
        var lineStart = 0
        var index = 0
        let typed = Dictionary(uniqueKeysWithValues: blocks.map { ($0.start, $0.moved(to: 0)) })
        while lineStart <= units.count {
            if let code = codes.first(where: { $0.start == lineStart }) {
                result.append(StyledLine(text: codeText(code), spans: [], links: [], code: code))
                lineStart = code.end + 1
                continue
            }
            var lineEnd = lineStart
            while lineEnd < units.count && units[lineEnd] != Self.lineBreak { lineEnd += 1 }
            var lineSpans: [MarkSpan] = []
            while index < spans.count && spans[index].start < lineEnd {
                let span = spans[index]
                lineSpans.append(MarkSpan(start: span.start - lineStart, end: span.end - lineStart, marks: span.marks))
                index += 1
            }
            let line = String(decoding: units[lineStart..<lineEnd], as: UTF16.self)
            result.append(StyledLine(text: line, spans: lineSpans, links: links(in: lineStart..<lineEnd),
                                     block: typed[lineStart]))
            lineStart = lineEnd + 1
        }
        return result
    }

    /// `self`, then `separator`, then `other`, as one text.
    func appending(_ other: StyledText, separator: String) -> StyledText {
        let shift = length + separator.utf16.count
        let moved = other.spans.map { MarkSpan(start: $0.start + shift, end: $0.end + shift, marks: $0.marks) }
        return StyledText(
            trusted: text + separator + other.text, length: shift + other.length, spans: spans + moved,
            formulas: formulas + other.formulas.map { $0.shifted(by: shift) },
            links: links + other.links.map { $0.shifted(by: shift) },
            blocks: blocks + other.blocks.map { $0.shifted(by: shift) },
            codes: codes + other.codes.map { code in
                // A second copy of a block needs an identity of its own.
                let id = self.code(id: code.id) == nil ? code.id : UUID().uuidString
                return CodeRange(id: id, start: code.start + shift, end: code.end + shift, language: code.language,
                                 diagram: code.diagram, bookmark: code.bookmark)
            }
        )
    }

    /// The same marks over replaced text of the same length.
    func with(text newText: String) -> StyledText {
        StyledText(trusted: newText, length: length, spans: spans, formulas: formulas, links: links, blocks: blocks,
                   codes: codes)
    }

    /// The same text with other line types.
    func with(blocks newItems: [LineBlock]) -> StyledText {
        StyledText(trusted: text, length: length, spans: spans, formulas: formulas, links: links,
                   blocks: Self.normalizedBlocks(newItems, units: Array(text.utf16))
                       .filter { code(containing: $0.start) == nil },
                   codes: codes)
    }

    // MARK: Lookups

    /// First index whose span ends after `offset`.
    func firstSpan(endingAfter offset: Int) -> Int {
        var low = 0
        var high = spans.count
        while low < high {
            let mid = (low + high) / 2
            if spans[mid].end > offset { high = mid } else { low = mid + 1 }
        }
        return low
    }

    /// First index whose span starts at or after `offset`.
    func firstSpan(startingAtOrAfter offset: Int) -> Int {
        var low = 0
        var high = spans.count
        while low < high {
            let mid = (low + high) / 2
            if spans[mid].start >= offset { high = mid } else { low = mid + 1 }
        }
        return low
    }

    func marks(at offset: Int) -> MarkSet {
        let index = firstSpan(endingAfter: offset)
        guard index < spans.count, spans[index].start <= offset else { return [] }
        return spans[index].marks
    }

    func unit(at offset: Int) -> UInt16 {
        let view = text.utf16
        return view[view.index(view.startIndex, offsetBy: offset)]
    }

    func isLineBreak(at offset: Int) -> Bool { unit(at: offset) == Self.lineBreak }

    /// The marks new text typed at `offset` would take without an override: those of the character before, or of
    /// the character after at the start of a line.
    func naturalMarks(at offset: Int) -> MarkSet {
        if offset > 0 && !isLineBreak(at: offset - 1) { return marks(at: offset - 1) }
        if offset < length && !isLineBreak(at: offset) { return marks(at: offset) }
        return []
    }

    /// Cursor: the override, else the natural marks. Selection: the marks every selected character carries.
    func activeMarks(selection: TextSelection, typingOverride: MarkSet?) -> MarkSet {
        let range = selection.clamped(to: length)
        if range.isCollapsed { return typingOverride ?? naturalMarks(at: range.start) }
        let pieces = segments(in: range.start..<range.end)
        guard var common = pieces.first?.marks else { return [] }
        for piece in pieces { common.formIntersection(piece.marks) }
        return common
    }

    /// The parts of `range` that are not line breaks, each with its marks; gaps carry none.
    func segments(in range: Range<Int>) -> [(range: Range<Int>, marks: MarkSet)] {
        var lines: [Range<Int>] = []
        var lineStart = range.lowerBound
        let view = text.utf16
        var offset = range.lowerBound
        var index = view.index(view.startIndex, offsetBy: range.lowerBound)
        while offset < range.upperBound {
            if view[index] == Self.lineBreak {
                if lineStart < offset { lines.append(lineStart..<offset) }
                lineStart = offset + 1
            }
            offset += 1
            index = view.index(after: index)
        }
        if lineStart < range.upperBound { lines.append(lineStart..<range.upperBound) }

        var result: [(Range<Int>, MarkSet)] = []
        var cursorSpan = firstSpan(endingAfter: range.lowerBound)
        for line in lines {
            var cursor = line.lowerBound
            while cursor < line.upperBound {
                while cursorSpan < spans.count && spans[cursorSpan].end <= cursor { cursorSpan += 1 }
                if cursorSpan < spans.count && spans[cursorSpan].start <= cursor {
                    let stop = min(line.upperBound, spans[cursorSpan].end)
                    result.append((cursor..<stop, spans[cursorSpan].marks))
                    cursor = stop
                } else {
                    let next = cursorSpan < spans.count ? spans[cursorSpan].start : line.upperBound
                    let stop = min(line.upperBound, next)
                    result.append((cursor..<stop, []))
                    cursor = stop
                }
            }
        }
        return result
    }

    // MARK: Local rewrites (used by the edit operations)

    /// Spans with `[lower, upper)` replaced; `insert` pieces are ordered and inside the replaced area. Spans after
    /// it move by `shift`. Only the neighbourhood of the change is merged.
    func replacing(
        affected: Range<Int>, with pieces: [MarkSpan], shift: Int, text newText: String, length newLength: Int,
        formulas newFormulas: [FormulaElement]? = nil, links newLinks: [LinkSpan]? = nil,
        blocks newItems: [LineBlock]? = nil, codes newCodes: [CodeRange]? = nil
    ) -> StyledText {
        var result = spans
        result.replaceSubrange(affected, with: pieces)
        let tail = affected.lowerBound + pieces.count
        if shift != 0 {
            for index in tail..<result.count {
                result[index].start += shift
                result[index].end += shift
            }
        }
        var upper = tail
        var index = max(affected.lowerBound - 1, 0)
        while index + 1 < min(upper + 1, result.count) {
            if result[index].end == result[index + 1].start, result[index].marks == result[index + 1].marks {
                result[index].end = result[index + 1].end
                result.remove(at: index + 1)
                upper -= 1
            } else {
                index += 1
            }
        }
        return StyledText(trusted: newText, length: newLength, spans: result, formulas: newFormulas ?? formulas,
                          links: newLinks ?? links, blocks: newItems ?? blocks, codes: newCodes ?? codes)
    }
}
