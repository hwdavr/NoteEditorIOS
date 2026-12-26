import Foundation

/// The result of a formatting or text edit: the new text, the typing override that follows it (`nil` when none),
/// and how many spans the edit visited (an operation count, so tests can bound the work without timing).
struct StyledEdit: Equatable, Sendable {
    let text: StyledText
    let typingOverride: MarkSet?
    let touchedSpans: Int
}

/// The one place formatting rules live; each operation is covered by `note-editor-formatting-model.json`.
extension StyledText {
    private static let lineBreakUnit = UInt16(0x0A)

    /// Toggles `mark`. At a cursor only the typing override changes; over a selection every selected character is
    /// marked unless all already carry the mark, in which case it is removed from all.
    func toggling(_ mark: Mark, selection: TextSelection, typingOverride: MarkSet?) -> StyledEdit {
        let range = selection.clamped(to: length)
        let flag = MarkSet(mark)
        if code(containing: range.start) != nil {
            return StyledEdit(text: self, typingOverride: nil, touchedSpans: 0)
        }
        if range.isCollapsed {
            let natural = naturalMarks(at: range.start)
            let toggled = (typingOverride ?? natural).symmetricDifference(flag)
            return StyledEdit(text: self, typingOverride: toggled == natural ? nil : toggled, touchedSpans: 0)
        }
        let pieces = segments(in: range.start..<range.end)
        let everyPieceHasIt = pieces.allSatisfy { $0.marks.contains(flag) }
        return remarking(range.start..<range.end) { everyPieceHasIt ? $0.subtracting(flag) : $0.union(flag) }
    }

    /// Body: removes every mark from a selection; at a cursor it makes new typing plain.
    func clearing(selection: TextSelection) -> StyledEdit {
        let range = selection.clamped(to: length)
        if code(containing: range.start) != nil {
            return StyledEdit(text: self, typingOverride: nil, touchedSpans: 0)
        }
        if range.isCollapsed { return StyledEdit(text: self, typingOverride: [], touchedSpans: 0) }
        return remarking(range.start..<range.end) { _ in [] }
    }

    private func remarking(_ range: Range<Int>, _ transform: (MarkSet) -> MarkSet) -> StyledEdit {
        let pieces = segments(in: range)
        guard !pieces.isEmpty else { return StyledEdit(text: self, typingOverride: nil, touchedSpans: 0) }
        let low = firstSpan(endingAfter: range.lowerBound)
        let high = firstSpan(startingAtOrAfter: range.upperBound)
        var replacement: [MarkSpan] = []
        if low < high, spans[low].start < range.lowerBound {
            replacement.append(MarkSpan(start: spans[low].start, end: range.lowerBound, marks: spans[low].marks))
        }
        for piece in pieces {
            let marks = transform(piece.marks)
            if !marks.isEmpty {
                replacement.append(MarkSpan(start: piece.range.lowerBound, end: piece.range.upperBound, marks: marks))
            }
        }
        if low < high, spans[high - 1].end > range.upperBound {
            let last = spans[high - 1]
            replacement.append(MarkSpan(start: range.upperBound, end: last.end, marks: last.marks))
        }
        let changed = replacing(affected: low..<max(low, high), with: replacement, shift: 0, text: text, length: length)
        return StyledEdit(text: changed, typingOverride: nil, touchedSpans: (high - low) + pieces.count)
    }

    /// The edit the platform reported as `(newText, newSelection)`: derives what was inserted and removed, moves
    /// the spans, and marks inserted text (see data-model.md section 2).
    func applyingEdit(
        newText: String, oldSelection: TextSelection, newSelection: TextSelection, typingOverride: MarkSet?,
        pasted: Bool = false
    ) -> StyledEdit {
        let old = Array(text.utf16)
        let new = Array(newText.utf16)
        let selection = oldSelection.clamped(to: old.count)
        if old == new {
            let keep = selection == newSelection.clamped(to: new.count) ? typingOverride : nil
            return StyledEdit(text: with(text: newText), typingOverride: keep, touchedSpans: 0)
        }
        let change = derivedChange(old: old, new: new, oldSelection: selection, newSelection: newSelection)
        let inserted = change.start..<(change.start + change.insertedCount)
        let removedEnd = change.start + change.removedCount
        let marks = insertionMarks(change, selection: selection, typingOverride: typingOverride)
        let continuesLine = new[inserted].contains(Self.lineBreakUnit)

        let low = firstSpan(endingAfter: change.start)
        let high = max(low, firstSpan(startingAtOrAfter: removedEnd))
        let shift = change.insertedCount - change.removedCount
        var pieces: [MarkSpan] = []
        if low < high, spans[low].start < change.start {
            pieces.append(MarkSpan(start: spans[low].start, end: change.start, marks: spans[low].marks))
        }
        if !marks.isEmpty {
            var start = inserted.lowerBound
            for offset in inserted where new[offset] == Self.lineBreakUnit {
                if start < offset { pieces.append(MarkSpan(start: start, end: offset, marks: marks)) }
                start = offset + 1
            }
            if start < inserted.upperBound {
                pieces.append(MarkSpan(start: start, end: inserted.upperBound, marks: marks))
            }
        }
        if low < high, spans[high - 1].end > removedEnd {
            let last = spans[high - 1]
            let start = max(last.start, removedEnd) + shift
            pieces.append(MarkSpan(start: start, end: last.end + shift, marks: last.marks))
        }
        let keptFormulas = formulas.compactMap { formula -> FormulaElement? in
            if formula.offset < change.start { return formula }
            return formula.offset >= removedEnd ? formula.shifted(by: shift) : nil
        }
        let lines = shiftedBlocks(by: change, inserted: new[inserted], pasted: pasted)
        let edited = replacing(
            affected: low..<high, with: pieces, shift: shift, text: newText, length: new.count,
            formulas: keptFormulas,
            links: Self.normalizedLinks(Self.shiftedLinks(links, by: change), units: new),
            blocks: Self.normalizedBlocks(lines, units: new),
            codes: Self.normalizedCodes(shiftedCodes(by: change), units: new)
        )
        return StyledEdit(
            text: edited, typingOverride: continuesLine ? marks : nil,
            touchedSpans: (high - low) + pieces.count + (spans.count - high)
        )
    }

    /// Replaces the selection with a formula occupying a single UTF-16 unit.
    func insertingFormula(selection: TextSelection, source: String, payload: String) -> (StyledText, TextSelection) {
        let range = selection.clamped(to: length)
        let next = (text as NSString).replacingCharacters(
            in: NSRange(location: range.start, length: range.end - range.start), with: "\u{FFFC}"
        )
        let cursor = TextSelection.caret(range.start + 1)
        let edited = applyingEdit(newText: next, oldSelection: range, newSelection: cursor, typingOverride: nil).text
        let formula = FormulaElement(offset: range.start, source: source, originalPayload: payload)
        // Placed from the replaced range, not from the text diff: replacing one formula leaves the text unchanged.
        let kept = formulas.compactMap { existing -> FormulaElement? in
            if existing.offset < range.start { return existing }
            if existing.offset >= range.end { return existing.shifted(by: 1 - (range.end - range.start)) }
            return nil
        }
        let result = StyledText(text: next, spans: edited.spans, formulas: kept + [formula], links: edited.links,
                                blocks: edited.blocks, codes: edited.codes)
        return (result, cursor)
    }

    /// Replaces one formula while leaving its position and surrounding text unchanged.
    func updatingFormula(offset: Int, source: String, payload: String) -> StyledText {
        precondition(formulas.contains { $0.offset == offset })
        let updated = formulas.map {
            $0.offset == offset ? FormulaElement(offset: offset, source: source, originalPayload: payload) : $0
        }
        return StyledText(text: text, spans: spans, formulas: updated, links: links, blocks: blocks, codes: codes)
    }

    /// An edit known only as the new text: the changed range is the one left after the longest common start and end.
    func applyingTextOnlyEdit(
        newText: String, typingOverride: MarkSet?
    ) -> (edit: StyledEdit, selection: TextSelection) {
        let old = Array(text.utf16)
        let new = Array(newText.utf16)
        let change = Self.derive(old: old, new: new, oldSelection: .caret(old.count), newSelection: .caret(new.count))
        let changed = TextSelection(start: change.start, end: change.start + change.removedCount)
        let caret = TextSelection.caret(change.start + change.insertedCount)
        let edit = applyingEdit(
            newText: newText, oldSelection: changed, newSelection: caret, typingOverride: typingOverride
        )
        return (edit, caret)
    }

    struct Change {
        let start: Int
        let removedCount: Int
        let insertedCount: Int
    }

    /// As `derive`, but in a body with code only the part that held the cursor is compared, so a repeated line can
    /// never move the change across a block.
    func derivedChange(
        old: [UInt16], new: [UInt16], oldSelection: TextSelection, newSelection: TextSelection
    ) -> Change {
        guard !codes.isEmpty, let part = part(containing: oldSelection.start), oldSelection.end <= part.end,
              case let tail = old.count - part.end, new.count - tail >= part.start,
              new[..<part.start].elementsEqual(old[..<part.start]),
              new[(new.count - tail)...].elementsEqual(old[part.end...]) else {
            return Self.derive(old: old, new: new, oldSelection: oldSelection, newSelection: newSelection)
        }
        func local(_ selection: TextSelection, _ length: Int) -> TextSelection {
            TextSelection(start: selection.start - part.start, end: selection.end - part.start).clamped(to: length)
        }
        let oldPart = Array(old[part.start..<part.end])
        let newPart = Array(new[part.start..<(new.count - tail)])
        let change = Self.derive(old: oldPart, new: newPart, oldSelection: local(oldSelection, oldPart.count),
                                 newSelection: local(newSelection, newPart.count))
        return Change(start: change.start + part.start, removedCount: change.removedCount,
                      insertedCount: change.insertedCount)
    }

    /// A pure insertion takes the override, else the natural marks at its position; a replacement takes the marks
    /// of the first removed character; a deletion inserts nothing.
    private func insertionMarks(_ change: Change, selection: TextSelection, typingOverride: MarkSet?) -> MarkSet {
        guard change.insertedCount > 0, code(containing: change.start) == nil else { return [] }
        if change.removedCount > 0 { return marks(at: change.start) }
        if selection.isCollapsed, selection.start == change.start, let typingOverride { return typingOverride }
        return naturalMarks(at: change.start)
    }

    static func derive(
        old: [UInt16], new: [UInt16], oldSelection: TextSelection, newSelection: TextSelection
    ) -> Change {
        if oldSelection.isCollapsed, new.count >= old.count {
            let point = oldSelection.start
            let added = new.count - old.count
            if newSelection.start == point + added, new[..<point].elementsEqual(old[..<point]),
               new[(point + added)...].elementsEqual(old[point...]) {
                return Change(start: point, removedCount: 0, insertedCount: added)
            }
        } else if !oldSelection.isCollapsed {
            let removed = oldSelection.end - oldSelection.start
            let added = new.count - (old.count - removed)
            if added >= 0, new[..<oldSelection.start].elementsEqual(old[..<oldSelection.start]),
               new[(oldSelection.start + added)...].elementsEqual(old[oldSelection.end...]) {
                return Change(start: oldSelection.start, removedCount: removed, insertedCount: added)
            }
        }
        let shortest = min(old.count, new.count)
        let cap = min(max(min(oldSelection.start, newSelection.start), 0), shortest)
        var prefix = 0
        while prefix < cap && old[prefix] == new[prefix] { prefix += 1 }
        // Never split a surrogate pair between the unchanged and the changed part.
        if prefix > 0, UTF16.isLeadSurrogate(old[prefix - 1]) { prefix -= 1 }
        var suffix = 0
        while suffix < shortest - prefix, old[old.count - 1 - suffix] == new[new.count - 1 - suffix] { suffix += 1 }
        if suffix > 0, UTF16.isTrailSurrogate(old[old.count - suffix]) { suffix -= 1 }
        return Change(
            start: prefix, removedCount: old.count - prefix - suffix, insertedCount: new.count - prefix - suffix
        )
    }
}
