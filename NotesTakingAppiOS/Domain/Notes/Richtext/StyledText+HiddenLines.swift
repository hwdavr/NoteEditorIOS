/// The lines a closed toggle hides: the body lines after it, up to the next typed line. `start` is the end of the
/// toggle's own text and `end` that of the last hidden line.
struct HiddenLines: Equatable, Sendable {
    let toggle: Int
    let start: Int
    let end: Int

    /// Whether a cursor at `offset` would be in a line that is not shown.
    func holds(_ offset: Int) -> Bool { offset > start && offset <= end }

    fileprivate func touches(_ selection: TextSelection) -> Bool {
        max(selection.start, selection.end) > start && min(selection.start, selection.end) <= end
    }
}

extension StyledText {
    var hiddenLines: [HiddenLines] {
        blocks.enumerated().compactMap { index, block in
            guard !block.isOpen else { return nil }
            let start = lineRange(from: block.start).upperBound
            var end = index + 1 < blocks.count ? blocks[index + 1].start - 1 : length
            // A code block is not a body line, so a toggle hides nothing past it.
            if let code = codes.first(where: { $0.start > block.start }) { end = min(end, code.start - 1) }
            return end > start ? HiddenLines(toggle: block.start, start: start, end: end) : nil
        }
    }

    /// Whether the character at `offset` is not shown.
    func hidesCharacter(at offset: Int) -> Bool { hiddenLines.contains { offset >= $0.start && offset < $0.end } }

    /// Opens the closed toggle whose line starts at `start`, or closes it.
    func togglingOpen(at start: Int) -> StyledText {
        with(blocks: blocks.map {
            $0.start == start && $0.type == .toggle
                ? LineBlock(start: start, type: .toggle, isOpen: !$0.isOpen) : $0
        })
    }

    /// The cursor or selection, moved to the end of a toggle's text when it reaches lines that the toggle hides.
    func outOfHiddenLines(_ selection: TextSelection) -> TextSelection {
        guard let hidden = hiddenLines.first(where: { $0.touches(selection) }) else { return selection }
        return .caret(hidden.start)
    }

    /// Opens every toggle that hides the cursor or part of the selection.
    func revealing(_ selection: TextSelection) -> StyledText {
        opening(hiddenLines.filter { $0.touches(selection) })
    }

    /// The text to show instead of a typed change that would delete or join hidden text: the same text with those
    /// toggles open. `nil` for a change that leaves hidden text alone.
    func revealingInstead(
        _ selection: TextSelection, newText: String, newSelection: TextSelection
    ) -> StyledText? {
        let hidden = hiddenLines
        guard !hidden.isEmpty, newText != text else { return nil }
        let change = Self.derive(
            old: Array(text.utf16), new: Array(newText.utf16), oldSelection: selection, newSelection: newSelection
        )
        guard change.removedCount > 0 else { return nil }
        let removedEnd = change.start + change.removedCount
        let touched = hidden.filter { removedEnd > $0.start && change.start <= $0.end }
        return touched.isEmpty ? nil : opening(touched)
    }

    private func opening(_ hidden: [HiddenLines]) -> StyledText {
        guard !hidden.isEmpty else { return self }
        let toggles = Set(hidden.map(\.toggle))
        return with(blocks: blocks.map {
            toggles.contains($0.start) ? LineBlock(start: $0.start, type: .toggle) : $0
        })
    }
}
