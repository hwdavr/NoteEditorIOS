import Foundation

/// Stores the affected slices of body text, and only spans for formatting steps.
struct EditHistory {
    private struct Slice {
        var text: String
        var spans: [MarkSpan]

        init(_ body: StyledText, range: Range<Int>, marksOnly: Bool) {
            text = marksOnly ? "" : (body.text as NSString).substring(
                with: NSRange(location: range.lowerBound, length: range.count)
            )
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
            return StyledText(text: text, spans: spans)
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
        let change = format
            ? StyledText.Change(start: selection.start, removedCount: selection.end - selection.start,
                                insertedCount: selection.end - selection.start)
            : StyledText.derive(old: Array(old.text.utf16), new: Array(new.text.utf16),
                                oldSelection: selection, newSelection: after)
        let start = change.start
        let removed = Slice(old, range: start..<(start + change.removedCount), marksOnly: format)
        let inserted = Slice(new, range: start..<(start + change.insertedCount), marksOnly: format)
        let now = clock()
        let typing = !pasted && !format && change.removedCount == 0
        if typing, mergeAllowed, let last = past.last,
           before == last.after, start == last.start + last.inserted.length,
           now >= last.instant, now - last.instant < .seconds(1) {
            var combined = last
            combined.inserted.append(inserted)
            combined.after = after
            combined.instant = now
            past[past.count - 1] = combined
        } else {
            past.append(Step(start: start, removed: removed, inserted: inserted, before: before, after: after,
                             formatLength: format ? change.removedCount : nil, instant: now))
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
