import Foundation

/// Stores the affected slices of body text, and only spans for formatting steps.
struct EditHistory {
    private struct Slice {
        var text: String
        var spans: [MarkSpan]
        var formulas: [FormulaElement]
        var links: [LinkSpan]
        /// Both ends count: an item starts at an offset, so one may sit on either edge of the change.
        var blocks: [LineBlock]

        init(_ body: StyledText, range: Range<Int>, marksOnly: Bool) {
            text = marksOnly ? "" : (body.text as NSString).substring(
                with: NSRange(location: range.lowerBound, length: range.count)
            )
            formulas = body.formulas.filter { range.contains($0.offset) }.map { $0.shifted(by: -range.lowerBound) }
            links = body.links(in: range)
            blocks = body.blocks.filter { $0.start >= range.lowerBound && $0.start <= range.upperBound }
                .map { $0.shifted(by: -range.lowerBound) }
            spans = body.spans.compactMap { span in
                let start = max(span.start, range.lowerBound)
                let end = min(span.end, range.upperBound)
                guard start < end else { return nil }
                return MarkSpan(start: start - range.lowerBound, end: end - range.lowerBound, marks: span.marks)
            }
        }

        var length: Int { text.utf16.count }

        func shifted(by offset: Int) -> [MarkSpan] {
            spans.map { MarkSpan(start: $0.start + offset, end: $0.end + offset, marks: $0.marks) }
        }

        mutating func append(_ other: Slice) {
            spans += other.shifted(by: length)
            formulas += other.formulas.map { $0.shifted(by: length) }
            links += other.links.map { $0.shifted(by: length) }
            blocks = blocks.filter { $0.start < length } + other.blocks.map { $0.shifted(by: length) }
            text += other.text
        }
    }

    private struct Step {
        let start: Int
        let removed: Slice
        var inserted: Slice
        let before: TextSelection
        var after: TextSelection
        let formatLength: Int?
        /// Blocks are few and small, so each step keeps all of them as they were and as they became.
        let codesBefore: [CodeRange]
        var codesAfter: [CodeRange]
        var instant: Duration

        func apply(to body: StyledText, forward: Bool) -> StyledText {
            let slice = forward ? inserted : removed
            let length = formatLength ?? (forward ? removed.length : inserted.length)
            let end = start + length
            let shift = formatLength == nil ? slice.length - length : 0
            var spans = slice.shifted(by: start)
            for span in body.spans {
                if span.start < start {
                    spans.append(MarkSpan(start: span.start, end: min(start, span.end), marks: span.marks))
                }
                if span.end > end {
                    let shiftedStart = max(end, span.start) + shift
                    spans.append(MarkSpan(start: shiftedStart, end: span.end + shift, marks: span.marks))
                }
            }
            let range = NSRange(location: start, length: length)
            let text = formatLength == nil
                ? (body.text as NSString).replacingCharacters(in: range, with: slice.text)
                : body.text
            let formulas = body.formulas.compactMap { formula -> FormulaElement? in
                if formula.offset < start { return formula }
                if formula.offset >= end { return formula.shifted(by: shift) }
                return nil
            } + slice.formulas.map { $0.shifted(by: start) }
            let links = body.links.compactMap { $0.clipped(to: 0..<start) }
                + body.links.compactMap { $0.clipped(to: end..<max(end, body.length))?.shifted(by: shift) }
                + slice.links.map { $0.shifted(by: start) }
            let blocks = body.blocks.filter { $0.start < start }
                + body.blocks.filter { $0.start > end }.map { $0.shifted(by: shift) }
                + slice.blocks.map { $0.shifted(by: start) }
            return StyledText(text: text, spans: spans, formulas: formulas, links: links, blocks: blocks,
                              codes: forward ? codesAfter : codesBefore)
        }
    }

    private let clock: () -> Duration
    private var past: [Step] = []
    private var future: [Step] = []
    private var mergeAllowed = false

    init(clock: (() -> Duration)? = nil) {
        let origin = ContinuousClock.now
        self.clock = clock ?? { origin.duration(to: .now) }
    }

    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }

    mutating func clear() {
        past.removeAll()
        future.removeAll()
        breakTypingRun()
    }

    mutating func breakTypingRun() { mergeAllowed = false }

    mutating func record(
        old: StyledText, before: TextSelection, new: StyledText, after: TextSelection, pasted: Bool = false
    ) {
        guard old != new else { return }
        let selection = before.clamped(to: old.length)
        let format = old.text.utf16.elementsEqual(new.text.utf16)
        let differences = old.formulas.filter { !new.formulas.contains($0) }
            + new.formulas.filter { !old.formulas.contains($0) }
        let relinked = old.links.filter { !new.links.contains($0) } + new.links.filter { !old.links.contains($0) }
        let relisted = (old.blocks.filter { !new.blocks.contains($0) } + new.blocks.filter { !old.blocks.contains($0) })
            .map(\.start)
        let starts = differences.map(\.offset) + relinked.map(\.start) + relisted + [selection.start]
        let ends = differences.map { $0.offset + 1 } + relinked.map(\.end) + relisted + [selection.end]
        let start = starts.min() ?? selection.start
        let end = ends.max() ?? selection.end
        let change = format
            ? StyledText.Change(start: start, removedCount: end - start, insertedCount: end - start)
            : StyledText.derive(old: Array(old.text.utf16), new: Array(new.text.utf16),
                                oldSelection: selection, newSelection: after)
        let changeStart = change.start
        let removed = Slice(old, range: changeStart..<(changeStart + change.removedCount), marksOnly: format)
        let inserted = Slice(new, range: changeStart..<(changeStart + change.insertedCount), marksOnly: format)
        let now = clock()
        let typing = !pasted && !format && change.removedCount == 0
        if typing, mergeAllowed, let last = past.last,
           before == last.after, changeStart == last.start + last.inserted.length,
           now >= last.instant, now - last.instant < .seconds(1) {
            var combined = last
            combined.inserted.append(inserted)
            combined.after = after
            combined.codesAfter = new.codes
            combined.instant = now
            past[past.count - 1] = combined
        } else {
            past.append(Step(start: changeStart, removed: removed, inserted: inserted, before: before, after: after,
                             formatLength: format ? change.removedCount : nil, codesBefore: old.codes,
                             codesAfter: new.codes, instant: now))
            if past.count > 100 { past.removeFirst() }
        }
        future.removeAll()
        mergeAllowed = typing
    }

    mutating func undo(_ body: StyledText) -> (StyledText, TextSelection)? {
        replay(body, forward: false)
    }

    mutating func redo(_ body: StyledText) -> (StyledText, TextSelection)? {
        replay(body, forward: true)
    }

    private mutating func replay(_ body: StyledText, forward: Bool) -> (StyledText, TextSelection)? {
        guard let step = forward ? future.popLast() : past.popLast() else { return nil }
        if forward { past.append(step) } else { future.append(step) }
        breakTypingRun()
        return (step.apply(to: body, forward: forward), forward ? step.after : step.before)
    }
}
