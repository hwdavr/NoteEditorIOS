import Foundation

extension StyledText {
    /// The ranges of this text, in UTF-16 units of this text, whose drawing may differ from a view that shows `old`
    /// after the text change alone: the part between the common prefix and suffix of both texts, and every position
    /// outside it whose marks, link or tick differ once the old marks are moved along with the text. The ranges are
    /// ordered, do not touch and are never empty, so a view redraws only them.
    func changedRanges(from old: StyledText) -> [Range<Int>] {
        let oldUnits = Array(old.text.utf16)
        let newUnits = Array(text.utf16)
        var prefix = 0
        let limit = min(oldUnits.count, newUnits.count)
        while prefix < limit && oldUnits[prefix] == newUnits[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < limit - prefix,
              oldUnits[oldUnits.count - 1 - suffix] == newUnits[newUnits.count - 1 - suffix] {
            suffix += 1
        }
        // A surrogate pair is never split: the changed zone grows to take the whole pair.
        if prefix > 0 && UTF16.isLeadSurrogate(newUnits[prefix - 1]) { prefix -= 1 }
        if suffix > 0 && UTF16.isTrailSurrogate(newUnits[newUnits.count - suffix]) { suffix -= 1 }
        let tailStart = length - suffix
        let shift = length - old.length

        var found: [Range<Int>] = []
        if prefix < tailStart { found.append(prefix..<tailStart) }
        found += marksDifferences(old: old, zone: 0..<prefix, shift: 0)
        found += marksDifferences(old: old, zone: tailStart..<length, shift: shift)
        return Self.merged(found)
    }

    /// Positions of `zone` where the marks differ from those of `old` at the position minus `shift`.
    private func marksDifferences(old: StyledText, zone: Range<Int>, shift: Int) -> [Range<Int>] {
        guard !zone.isEmpty else { return [] }
        var points: Set<Int> = [zone.lowerBound, zone.upperBound]
        // Every edge of a mark or a link, before and after the change.
        let edges = spans.flatMap { [$0.start, $0.end] } + links.flatMap { [$0.start, $0.end] }
        let oldEdges = old.spans.flatMap { [$0.start, $0.end] } + old.links.flatMap { [$0.start, $0.end] }
        let ticked = tickedRanges.flatMap { [$0.lowerBound, $0.upperBound] }
        let oldTicked = old.tickedRanges.flatMap { [$0.lowerBound + shift, $0.upperBound + shift] }
        points.formUnion((ticked + oldTicked).filter(zone.contains))
        let lines = blocks.flatMap { [$0.start, lineRange(from: $0.start).upperBound + 1] }
        let oldLines = old.blocks.flatMap { [$0.start + shift, old.lineRange(from: $0.start).upperBound + 1 + shift] }
        points.formUnion((lines + oldLines).filter(zone.contains))
        points.formUnion((edges + oldEdges.map { $0 + shift }).filter(zone.contains))
        let ordered = points.sorted()
        var result: [Range<Int>] = []
        for (lower, upper) in zip(ordered, ordered.dropFirst())
        where marks(at: lower) != old.marks(at: lower - shift)
            || (link(on: lower) == nil) != (old.link(on: lower - shift) == nil)
            || (block(containing: lower)?.checked == true) != (old.block(containing: lower - shift)?.checked == true)
            || block(containing: lower)?.type != old.block(containing: lower - shift)?.type {
            result.append(lower..<upper)
        }
        return result
    }

    private static func merged(_ ranges: [Range<Int>]) -> [Range<Int>] {
        var result: [Range<Int>] = []
        for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) where !range.isEmpty {
            if let last = result.last, last.upperBound >= range.lowerBound {
                result[result.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                result.append(range)
            }
        }
        return result
    }
}
