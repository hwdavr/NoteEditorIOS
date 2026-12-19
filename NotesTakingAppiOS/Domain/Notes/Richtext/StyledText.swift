import Foundation

/// Editor text and its marks. Offsets are UTF-16 code units. The invariants hold after every construction: spans are
/// sorted, do not overlap, are not empty, carry marks, are merged with an equal neighbour and never cover a line break.
struct StyledText: Equatable, Sendable, ExpressibleByStringLiteral {
    let text: String
    let spans: [MarkSpan]
    /// UTF-16 length of `text`.
    let length: Int

    static let empty = StyledText(text: "")

    init(stringLiteral value: String) { self.init(text: value) }

    /// Restores the invariants for any input: ranges are clamped, empty or unmarked spans dropped, overlaps cut
    /// back to the earlier span, equal neighbours merged and line breaks removed from spans.
    init(text: String, spans: [MarkSpan] = []) {
        self.text = text
        let units = Array(text.utf16)
        length = units.count
        self.spans = spans.isEmpty ? [] : Self.normalized(spans, units: units)
    }

    /// Callers guarantee that `spans` already satisfy the invariants.
    private init(trusted text: String, length: Int, spans: [MarkSpan]) {
        self.text = text
        self.length = length
        self.spans = spans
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
    func lines() -> [(text: String, spans: [MarkSpan])] {
        let units = Array(text.utf16)
        var result: [(String, [MarkSpan])] = []
        var lineStart = 0
        var index = 0
        while lineStart <= units.count {
            var lineEnd = lineStart
            while lineEnd < units.count && units[lineEnd] != Self.lineBreak { lineEnd += 1 }
            var lineSpans: [MarkSpan] = []
            while index < spans.count && spans[index].start < lineEnd {
                let span = spans[index]
                lineSpans.append(MarkSpan(start: span.start - lineStart, end: span.end - lineStart, marks: span.marks))
                index += 1
            }
            result.append((String(decoding: units[lineStart..<lineEnd], as: UTF16.self), lineSpans))
            lineStart = lineEnd + 1
        }
        return result
    }

    /// `self`, then `separator`, then `other`, as one text.
    func appending(_ other: StyledText, separator: String) -> StyledText {
        let shift = length + separator.utf16.count
        let moved = other.spans.map { MarkSpan(start: $0.start + shift, end: $0.end + shift, marks: $0.marks) }
        return StyledText(trusted: text + separator + other.text, length: shift + other.length, spans: spans + moved)
    }

    /// The same marks over replaced text of the same length.
    func with(text newText: String) -> StyledText {
        StyledText(trusted: newText, length: length, spans: spans)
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
        affected: Range<Int>, with pieces: [MarkSpan], shift: Int, text newText: String, length newLength: Int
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
        return StyledText(trusted: newText, length: newLength, spans: result)
    }
}
