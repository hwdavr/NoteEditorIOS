import Foundation

/// One checklist item: `start` is the offset where its line starts. A line without one is plain.
struct ChecklistItem: Codable, Equatable, Sendable {
    let start: Int
    let checked: Bool

    func shifted(by delta: Int) -> ChecklistItem { ChecklistItem(start: start + delta, checked: checked) }
}

extension StyledText {
    private static let breakUnit = UInt16(0x0A)

    /// Sorted, one per line, and only where a line starts.
    static func normalizedItems(_ input: [ChecklistItem], units: [UInt16]) -> [ChecklistItem] {
        var seen = Set<Int>()
        return input.filter {
            $0.start >= 0 && $0.start <= units.count && ($0.start == 0 || units[$0.start - 1] == breakUnit)
                && seen.insert($0.start).inserted
        }.sorted { $0.start < $1.start }
    }

    /// Strict check of stored items: each at a line start of its own.
    static func itemsAreValid(_ items: [ChecklistItem], text: String) -> Bool {
        normalizedItems(items, units: Array(text.utf16)).count == items.count
    }

    /// Carries items across a text change. A joined line stays what its first line was; lines added inside an item
    /// are new unticked items, except that a break at an item's very start adds the blank item above it.
    func shiftedItems(by change: Change, inserted: ArraySlice<UInt16>, pasted: Bool) -> [ChecklistItem] {
        guard !items.isEmpty else { return [] }
        let removedEnd = change.start + change.removedCount
        let start = lineStart(of: change.start)
        var result = items.filter { $0.start <= change.start }
        if let edited = items.first(where: { $0.start == start }) {
            for (index, unit) in inserted.enumerated() where unit == Self.breakUnit {
                result.append(ChecklistItem(start: change.start + index + 1, checked: false))
            }
            if !pasted, change.start == start, change.removedCount == 0, inserted.elementsEqual([Self.breakUnit]) {
                result.removeAll { $0.start == start || $0.start == start + 1 }
                result.append(ChecklistItem(start: start, checked: false))
                result.append(ChecklistItem(start: start + 1, checked: edited.checked))
            }
        }
        let delta = change.insertedCount - change.removedCount
        return result + items.filter { $0.start > removedEnd }.map { $0.shifted(by: delta) }
    }

    func lineStart(of offset: Int) -> Int {
        let units = text.utf16
        var index = units.index(units.startIndex, offsetBy: offset)
        var start = offset
        while start > 0 {
            index = units.index(before: index)
            if units[index] == Self.breakUnit { break }
            start -= 1
        }
        return start
    }

    /// The line that starts at `start`, without its line break.
    func lineRange(from start: Int) -> Range<Int> {
        let units = text.utf16
        let from = units.index(units.startIndex, offsetBy: start)
        let end = units[from...].firstIndex(of: Self.breakUnit) ?? units.endIndex
        return start..<units.distance(from: units.startIndex, to: end)
    }

    /// The line that starts at `start` as it is read aloud, with each formula as its source.
    func spokenLine(from start: Int) -> String {
        let line = slice(lineRange(from: start))
        let spoken = NSMutableString(string: line.text)
        for formula in line.formulas.reversed() {
            spoken.replaceCharacters(in: NSRange(location: formula.offset, length: 1), with: formula.source)
        }
        return spoken as String
    }

    /// The lines of the ticked items.
    var tickedRanges: [Range<Int>] { items.filter(\.checked).map { lineRange(from: $0.start) } }

    /// The item `offset` is in; `nil` in a plain line.
    func item(containing offset: Int) -> ChecklistItem? {
        guard !items.isEmpty else { return nil }
        let start = lineStart(of: offset)
        return items.first { $0.start == start }
    }

    /// The starts of the lines the cursor or selection touches. A selection that ends where a line starts has none of
    /// that line.
    private func touchedLines(_ selection: TextSelection) -> [Int] {
        let range = selection.clamped(to: length)
        let units = Array(text.utf16)
        let first = lineStart(of: range.start)
        guard !range.isCollapsed else { return [first] }
        return [first] + (range.start + 1..<max(range.end, range.start + 1)).filter { units[$0 - 1] == Self.breakUnit }
    }

    /// Every line the cursor or selection touches is an item.
    func isChecklist(_ selection: TextSelection) -> Bool {
        guard !items.isEmpty else { return false }
        let starts = Set(items.map(\.start))
        return touchedLines(selection).allSatisfy(starts.contains)
    }

    /// Turns every touched line into an item, keeping the ticks of those that are; or back to text when all are items.
    func togglingChecklist(_ selection: TextSelection) -> StyledText {
        let touched = Set(touchedLines(selection))
        let others = items.filter { !touched.contains($0.start) }
        if isChecklist(selection) { return with(items: others) }
        let ticked = Set(items.filter(\.checked).map(\.start))
        return with(items: others + touched.map { ChecklistItem(start: $0, checked: ticked.contains($0)) })
    }

    /// Ticks the item whose line starts at `start`, or unticks it.
    func togglingTick(at start: Int) -> StyledText {
        with(items: items.map { $0.start == start ? ChecklistItem(start: start, checked: !$0.checked) : $0 })
    }

    /// Backspace with the cursor before the first character, which changes no text. `nil` when nothing changes.
    func endingItemAtStart(_ selection: TextSelection) -> StyledText? {
        guard selection.isCollapsed, selection.start == 0, items.first?.start == 0 else { return nil }
        return withoutItem(at: 0)
    }

    /// The text when a typed change ends an item instead of changing the text: Enter in a blank item, or Backspace at
    /// an item's start. `nil` for any other change.
    func endingItem(_ selection: TextSelection, newText: String, newSelection: TextSelection) -> StyledText? {
        let cursor = selection.start
        guard selection.isCollapsed, items.contains(where: { $0.start == cursor }) else { return nil }
        let new = Array(newText.utf16)
        let old = Array(text.utf16)
        guard old != new else { return nil }
        let change = Self.derive(old: old, new: new, oldSelection: selection, newSelection: newSelection)
        let enter = change.start == cursor && change.removedCount == 0 && change.insertedCount == 1
            && new[cursor] == Self.breakUnit && lineRange(from: cursor).isEmpty
        let backspace = cursor > 0 && change.start == cursor - 1 && change.removedCount == 1
            && change.insertedCount == 0
        return enter || backspace ? withoutItem(at: cursor) : nil
    }

    /// One part of the text on its own.
    func slice(_ range: Range<Int>) -> StyledText {
        StyledText(
            text: (text as NSString).substring(with: NSRange(location: range.lowerBound, length: range.count)),
            spans: segments(in: range).filter { !$0.marks.isEmpty }.map {
                MarkSpan(start: $0.range.lowerBound - range.lowerBound, end: $0.range.upperBound - range.lowerBound,
                         marks: $0.marks)
            },
            formulas: formulas.filter { range.contains($0.offset) }.map { $0.shifted(by: -range.lowerBound) },
            links: links(in: range),
            items: items.filter { $0.start >= range.lowerBound && $0.start <= range.upperBound }
                .map { $0.shifted(by: -range.lowerBound) }
        )
    }

    private func withoutItem(at start: Int) -> StyledText { with(items: items.filter { $0.start != start }) }
}
