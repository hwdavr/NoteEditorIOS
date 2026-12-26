import Foundation

/// A half-open range of UTF-16 units whose text links to another note.
struct LinkSpan: Codable, Equatable, Sendable, CustomStringConvertible {
    var start: Int
    var end: Int
    let targetId: String

    /// Never prints the target.
    var description: String { "LinkSpan(\(start)..<\(end))" }

    func shifted(by delta: Int) -> LinkSpan { LinkSpan(start: start + delta, end: end + delta, targetId: targetId) }

    /// The part inside `range`, or `nil` when none is.
    func clipped(to range: Range<Int>) -> LinkSpan? {
        let lower = max(start, range.lowerBound)
        let upper = min(end, range.upperBound)
        return lower < upper ? LinkSpan(start: lower, end: upper, targetId: targetId) : nil
    }
}

extension StyledText {
    /// Sorted, inside the text, never over a line break or a formula, not overlapping, and merged when two touching
    /// ranges name the same note.
    static func normalizedLinks(_ input: [LinkSpan], units: [UInt16]) -> [LinkSpan] {
        var result: [LinkSpan] = []
        var covered = 0
        func add(_ start: Int, _ end: Int, _ target: String) {
            guard start < end else { return }
            if let last = result.last, last.end == start, last.targetId == target {
                result[result.count - 1].end = end
            } else {
                result.append(LinkSpan(start: start, end: end, targetId: target))
            }
        }
        for link in input.sorted(by: { $0.start < $1.start }) where !link.targetId.isEmpty {
            var start = max(link.start, covered, 0)
            let end = min(link.end, units.count)
            guard start < end else { continue }
            for index in start..<end where units[index] == 0x0A || units[index] == 0xFFFC {
                add(start, index, link.targetId)
                start = index + 1
            }
            add(start, end, link.targetId)
            covered = max(covered, end)
        }
        return result
    }

    /// Carries links across a text change. Text typed strictly inside a label, or replacing part of it, belongs to
    /// the link; text typed against either edge does not; replacing or deleting the whole label removes the link.
    static func shiftedLinks(_ links: [LinkSpan], by change: Change) -> [LinkSpan] {
        let removedEnd = change.start + change.removedCount
        let delta = change.insertedCount - change.removedCount
        let insertedEnd = change.start + change.insertedCount
        let removes = change.removedCount > 0
        return links.compactMap { link in
            if removes && change.start <= link.start && removedEnd >= link.end { return nil }
            var moved = link
            if removes && change.start >= link.start && removedEnd <= link.end {
                moved.end = link.end + delta
            } else {
                if link.start >= removedEnd {
                    moved.start = link.start + delta
                } else if link.start >= change.start {
                    moved.start = insertedEnd
                }
                if link.end > change.start { moved.end = link.end >= removedEnd ? link.end + delta : change.start }
            }
            return moved.start < moved.end ? moved : nil
        }
    }

    /// The link on the character at `offset`, for a tap on a label and for drawing.
    func link(on offset: Int) -> LinkSpan? { links.first { offset >= $0.start && offset < $0.end } }

    /// The link whose label the cursor is inside. A one-character label has no inside, so touching it counts.
    func link(at cursor: Int) -> LinkSpan? {
        links.first {
            $0.end - $0.start == 1 ? cursor >= $0.start && cursor <= $0.end : cursor > $0.start && cursor < $0.end
        }
    }

    /// A link can be added inside one line, where the range holds no formula and touches no other link.
    func canLink(_ selection: TextSelection) -> Bool {
        let range = selection.clamped(to: length)
        // A link never goes in code.
        if code(containing: range.start) != nil { return false }
        if range.isCollapsed { return !links.contains { range.start > $0.start && range.start < $0.end } }
        let selected = Array(text.utf16)[range.start..<range.end]
        return !selected.contains { $0 == 0x0A || $0 == 0xFFFC }
            && !links.contains { $0.start < range.end && $0.end > range.start }
    }

    /// Links the selected text, or inserts `title` at the cursor as a new label. The cursor lands after the label.
    func insertingLink(selection: TextSelection, title: String, targetId: String) -> (StyledText, TextSelection) {
        precondition(canLink(selection))
        let range = selection.clamped(to: length)
        var labelled = self
        var end = range.end
        if range.isCollapsed {
            let label = title.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\u{FFFC}", with: " ")
            let next = (text as NSString).replacingCharacters(
                in: NSRange(location: range.start, length: 0), with: label
            )
            end = range.start + label.utf16.count
            labelled = applyingEdit(
                newText: next, oldSelection: range, newSelection: .caret(end), typingOverride: nil
            ).text
        }
        let link = LinkSpan(start: range.start, end: end, targetId: targetId)
        let linked = StyledText(text: labelled.text, spans: labelled.spans, formulas: labelled.formulas,
                                links: labelled.links + [link], blocks: labelled.blocks, codes: labelled.codes)
        return (linked, .caret(end))
    }

    /// Removes the link that starts at `start`; its text and marks stay.
    func removingLink(at start: Int) -> StyledText {
        StyledText(text: text, spans: spans, formulas: formulas, links: links.filter { $0.start != start },
                   blocks: blocks, codes: codes)
    }

    /// Links clipped to `range`, relative to its start.
    func links(in range: Range<Int>) -> [LinkSpan] {
        links.compactMap { $0.clipped(to: range)?.shifted(by: -range.lowerBound) }
    }
}
