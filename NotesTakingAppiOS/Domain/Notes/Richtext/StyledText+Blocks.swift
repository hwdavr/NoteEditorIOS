import Foundation

/// The block type of a line that is not plain body text.
enum BlockType: String, CaseIterable, Codable, Sendable {
    case heading1 = "heading_1"
    case heading2 = "heading_2"
    case heading3 = "heading_3"
    case heading4 = "heading_4"
    case bulleted
    case numbered
    case todo = "checkbox"
    case toggle
    case callout
    case quote

    /// The earlier app also wrote "heading" for the first level.
    init?(storedName: String) {
        if storedName == "heading" {
            self = .heading1
        } else {
            self.init(rawValue: storedName)
        }
    }

    /// Whether Enter carries the type on to the next line.
    var continues: Bool {
        switch self {
        case .bulleted, .numbered, .todo, .callout, .quote: true
        case .heading1, .heading2, .heading3, .heading4, .toggle: false
        }
    }
}

/// The type of one line: `start` is the offset where the line starts, and a line without one is body text. `checked` is
/// the tick of a to-do and `isOpen` the state of a toggle.
struct LineBlock: Codable, Equatable, Sendable {
    let start: Int
    let checked: Bool
    let type: BlockType
    let isOpen: Bool

    /// Only the state the type has is kept.
    init(start: Int, checked: Bool = false, type: BlockType = .todo, isOpen: Bool = true) {
        self.start = start
        self.checked = checked && type == .todo
        self.type = type
        self.isOpen = isOpen || type != .toggle
    }

    private enum CodingKeys: String, CodingKey {
        case start, checked, type
        case isOpen = "open"
    }

    /// A to-do has no stored type and an open line no `open`, as in drafts written before other types.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            start: try container.decode(Int.self, forKey: .start),
            checked: try container.decode(Bool.self, forKey: .checked),
            type: try container.decodeIfPresent(BlockType.self, forKey: .type) ?? .todo,
            isOpen: try container.decodeIfPresent(Bool.self, forKey: .isOpen) ?? true
        )
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(start, forKey: .start)
        try container.encode(checked, forKey: .checked)
        if type != .todo { try container.encode(type, forKey: .type) }
        if !isOpen { try container.encode(isOpen, forKey: .isOpen) }
    }

    func shifted(by delta: Int) -> LineBlock { moved(to: start + delta) }

    func moved(to newStart: Int) -> LineBlock {
        LineBlock(start: newStart, checked: checked, type: type, isOpen: isOpen)
    }
}

extension StyledText {
    private static let breakUnit = UInt16(0x0A)

    /// Sorted, one per line, and only where a line starts.
    static func normalizedBlocks(_ input: [LineBlock], units: [UInt16]) -> [LineBlock] {
        var seen = Set<Int>()
        return input.filter {
            $0.start >= 0 && $0.start <= units.count && ($0.start == 0 || units[$0.start - 1] == breakUnit)
                && seen.insert($0.start).inserted
        }.sorted { $0.start < $1.start }
    }

    /// Strict check of stored line types: each at a line start of its own.
    static func blocksAreValid(_ blocks: [LineBlock], text: String) -> Bool {
        normalizedBlocks(blocks, units: Array(text.utf16)).count == blocks.count
    }

    /// Carries line types across a text change. A joined line stays what its first line was. Lines added inside a
    /// line that continues take its type, unticked, and are body text otherwise; a break at a line's very start adds a
    /// blank line above.
    func shiftedBlocks(by change: Change, inserted: ArraySlice<UInt16>, pasted: Bool) -> [LineBlock] {
        guard !blocks.isEmpty else { return [] }
        let removedEnd = change.start + change.removedCount
        let start = lineStart(of: change.start)
        var result = blocks.filter { $0.start <= change.start }
        if let edited = blocks.first(where: { $0.start == start }) {
            let pushedDown = !pasted && change.start == start && change.removedCount == 0
                && inserted.elementsEqual([Self.breakUnit])
            if pushedDown {
                result.removeAll { $0.start == start }
                if edited.type.continues { result.append(LineBlock(start: start, type: edited.type)) }
                result.append(edited.moved(to: start + 1))
            } else if edited.type.continues {
                for (index, unit) in inserted.enumerated() where unit == Self.breakUnit {
                    result.append(LineBlock(start: change.start + index + 1, type: edited.type))
                }
            }
        }
        let delta = change.insertedCount - change.removedCount
        return result + blocks.filter { $0.start > removedEnd }.map { $0.shifted(by: delta) }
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

    /// The lines that carry a checkbox.
    var todos: [LineBlock] { blocks.filter { $0.type == .todo } }

    /// The number of each numbered line: it counts up over adjacent numbered lines.
    func lineNumbers() -> [Int: Int] {
        var numbers: [Int: Int] = [:]
        var previous: (next: Int, number: Int)?
        for block in blocks where block.type == .numbered {
            let number = previous?.next == block.start ? (previous?.number ?? 0) + 1 : 1
            numbers[block.start] = number
            previous = (lineRange(from: block.start).upperBound + 1, number)
        }
        return numbers
    }

    /// The lines of the ticked to-dos.
    var tickedRanges: [Range<Int>] { blocks.filter(\.checked).map { lineRange(from: $0.start) } }

    /// The type of the line `offset` is in; `nil` in body text.
    func block(containing offset: Int) -> LineBlock? {
        guard !blocks.isEmpty else { return nil }
        let start = lineStart(of: offset)
        return blocks.first { $0.start == start }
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

    /// The type every touched line has: `nil` for body text, and also when they differ.
    func blockType(_ selection: TextSelection) -> BlockType? {
        guard !blocks.isEmpty else { return nil }
        let types = Dictionary(uniqueKeysWithValues: blocks.map { ($0.start, $0.type) })
        let found = Set(touchedLines(selection).map { types[$0] })
        return found.count == 1 ? found.first ?? nil : nil
    }

    /// Every line the cursor or selection touches is a to-do.
    func isChecklist(_ selection: TextSelection) -> Bool { blockType(selection) == .todo }

    /// Gives every touched line `type`, or body text when `nil`. A line that already has the type keeps its state.
    func settingBlockType(_ selection: TextSelection, to type: BlockType?) -> StyledText {
        let touched = touchedLines(selection).filter { code(containing: $0) == nil }
        let others = blocks.filter { !touched.contains($0.start) }
        guard let type else { return with(blocks: others) }
        return with(blocks: others + touched.map { start in
            blocks.first { $0.start == start && $0.type == type } ?? LineBlock(start: start, type: type)
        })
    }

    /// The Checklist tool: every touched line becomes a to-do, or body text when all are to-dos.
    func togglingChecklist(_ selection: TextSelection) -> StyledText {
        settingBlockType(selection, to: isChecklist(selection) ? nil : .todo)
    }

    /// Ticks the to-do whose line starts at `start`, or unticks it.
    func togglingTick(at start: Int) -> StyledText {
        with(blocks: blocks.map {
            $0.start == start
                ? LineBlock(start: start, checked: !$0.checked, type: $0.type, isOpen: $0.isOpen) : $0
        })
    }

    /// Backspace with the cursor before the first character, which changes no text. `nil` when nothing changes.
    func endingBlockAtStart(_ selection: TextSelection) -> StyledText? {
        guard selection.isCollapsed, selection.start == 0, blocks.first?.start == 0 else { return nil }
        return withoutBlock(at: 0)
    }

    /// The text when a typed change ends a line's type instead of changing the text: Enter in a blank typed line, or
    /// Backspace at its start. `nil` for any other change.
    func endingBlock(_ selection: TextSelection, newText: String, newSelection: TextSelection) -> StyledText? {
        let cursor = selection.start
        guard selection.isCollapsed, blocks.contains(where: { $0.start == cursor }) else { return nil }
        let new = Array(newText.utf16)
        let old = Array(text.utf16)
        guard old != new else { return nil }
        let change = Self.derive(old: old, new: new, oldSelection: selection, newSelection: newSelection)
        let enter = change.start == cursor && change.removedCount == 0 && change.insertedCount == 1
            && new[cursor] == Self.breakUnit && lineRange(from: cursor).isEmpty
        let backspace = cursor > 0 && change.start == cursor - 1 && change.removedCount == 1
            && change.insertedCount == 0
        return enter || backspace ? withoutBlock(at: cursor) : nil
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
            blocks: blocks.filter { $0.start >= range.lowerBound && $0.start <= range.upperBound }
                .map { $0.shifted(by: -range.lowerBound) },
            codes: codes.filter { $0.start >= range.lowerBound && $0.end <= range.upperBound }
                .map { $0.shifted(by: -range.lowerBound) }
        )
    }

    private func withoutBlock(at start: Int) -> StyledText { with(blocks: blocks.filter { $0.start != start }) }
}
