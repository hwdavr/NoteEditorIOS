import SwiftUI
import UIKit

/// The checkbox of a checklist item: 20 pt with 8 pt to the text, in a row at least 32 pt high.
enum ChecklistBox {
    static let side: CGFloat = 20
    static let indent: CGFloat = 28
    static let rowHeight: CGFloat = 32
    /// How far the target reaches past the box, to the edge of the screen. The target is 44 x 32 (design-system
    /// exception, 2026-12-24).
    static let bleed: CGFloat = 16
    static let disabledOpacity: CGFloat = 0.38

    private static let ticked = draw(checked: true)
    private static let unticked = draw(checked: false)

    static func image(checked: Bool) -> UIImage { checked ? ticked : unticked }

    private static func draw(checked: Bool) -> UIImage {
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        return UIGraphicsImageRenderer(bounds: bounds).image { _ in
            guard checked else {
                let outline = UIBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), cornerRadius: 5)
                outline.lineWidth = 2
                UIColor(ThemeColors.textSecondary).setStroke()
                outline.stroke()
                return
            }
            UIColor(ThemeColors.primary).setFill()
            UIBezierPath(roundedRect: bounds, cornerRadius: 6).fill()
            // The design's check: 14 of the box's 20, drawn on a 24 grid.
            let unit: CGFloat = 14 / 24
            let check = UIBezierPath()
            check.move(to: CGPoint(x: 3 + 5 * unit, y: 3 + 12 * unit))
            check.addLine(to: CGPoint(x: 3 + 10 * unit, y: 3 + 17 * unit))
            check.addLine(to: CGPoint(x: 3 + 19 * unit, y: 3 + 7 * unit))
            check.lineWidth = 3 * unit
            check.lineCapStyle = .round
            check.lineJoinStyle = .round
            UIColor(ThemeColors.onPrimary).setStroke()
            check.stroke()
        }
    }

    static func accessibilityValue(checked: Bool) -> String {
        checked ? String(localized: "editor_checkbox_ticked") : String(localized: "editor_checkbox_unticked")
    }
}

/// One checkbox over the body. It never takes focus, so the keyboard stays as it is.
final class ChecklistBoxControl: UIControl {
    var onTick: (() -> Void)?
    private let box = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(box)
        isAccessibilityElement = true
        accessibilityIdentifier = "editor_checkbox"
        addAction(UIAction { [weak self] _ in self?.onTick?() }, for: .touchUpInside)
    }

    required init?(coder: NSCoder) { return nil }

    func show(checked: Bool, text: String, enabled: Bool, boxX: CGFloat) {
        box.image = ChecklistBox.image(checked: checked)
        box.alpha = enabled ? 1 : ChecklistBox.disabledOpacity
        box.frame = CGRect(x: boxX, y: (bounds.height - ChecklistBox.side) / 2,
                           width: ChecklistBox.side, height: ChecklistBox.side)
        isEnabled = enabled
        accessibilityLabel = text
        accessibilityValue = ChecklistBox.accessibilityValue(checked: checked)
        accessibilityTraits = enabled ? .button : [.button, .notEnabled]
    }

    override func accessibilityActivate() -> Bool {
        guard isEnabled else { return false }
        onTick?()
        return true
    }
}

/// The body's text view with the checkboxes of its items over it. They are beside the text view, not in it, because a
/// text view is one element to a screen reader.
final class EditorBodyView: UIView {
    let textView: PlainTextView
    /// The items of the text on screen, which can be ahead of the note while an input method holds a word.
    var shownBody: () -> StyledText = { .empty }
    var ticksEnabled = false
    var onTick: (Int) -> Void = { _ in }
    private let overlay = PassThroughView()
    private var boxes: [ChecklistBoxControl] = []

    init(textView: PlainTextView) {
        self.textView = textView
        super.init(frame: .zero)
        overlay.clipsToBounds = true
        addSubview(textView)
        addSubview(overlay)
        textView.onLayout = { [weak self] in self?.placeBoxes() }
    }

    required init?(coder: NSCoder) { return nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        textView.frame = bounds
        overlay.frame = bounds.insetBy(dx: -ChecklistBox.bleed, dy: 0)
        placeBoxes()
    }

    /// The targets reach past the text to the edge of the screen.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        super.point(inside: point, with: event) || overlay.point(inside: convert(point, to: overlay), with: event)
    }

    func placeBoxes() {
        let body = shownBody()
        let visible = body.todos.isEmpty ? [] : visibleItems(of: body)
        while boxes.count < visible.count {
            let box = ChecklistBoxControl()
            overlay.addSubview(box)
            boxes.append(box)
        }
        for (index, box) in boxes.enumerated() {
            guard index < visible.count else {
                box.isHidden = true
                continue
            }
            let (item, line) = visible[index]
            let trailing = line.midX > textView.bounds.width / 2
            let edge = trailing ? textView.bounds.width - ChecklistBox.indent : -ChecklistBox.bleed
            let target = CGRect(x: edge, y: line.midY - ChecklistBox.rowHeight / 2,
                                width: ChecklistBox.indent + ChecklistBox.bleed, height: ChecklistBox.rowHeight)
            box.isHidden = false
            box.frame = overlay.convert(target, from: textView)
            box.show(checked: item.checked, text: body.spokenLine(from: item.start), enabled: ticksEnabled,
                     boxX: trailing ? ChecklistBox.indent - ChecklistBox.side : ChecklistBox.bleed)
            box.onTick = { [weak self] in self?.tick(item.start) }
        }
    }

    /// A word the input method still holds is part of the note before the tick is.
    private func tick(_ start: Int) {
        if textView.markedTextRange != nil { textView.unmarkText() }
        onTick(start)
    }

    /// The items on screen with the caret box at each one's start.
    private func visibleItems(of body: StyledText) -> [(LineBlock, CGRect)] {
        let shown = textView.bounds
        guard shown.height > 0,
              let top = textView.closestPosition(to: CGPoint(x: shown.midX, y: shown.minY)),
              let bottom = textView.closestPosition(to: CGPoint(x: shown.midX, y: shown.maxY)) else { return [] }
        let first = body.lineStart(of: min(offset(of: top), body.length))
        let last = offset(of: bottom)
        return body.todos.filter { $0.start >= first && $0.start <= last }.compactMap { item in
            textView.position(from: textView.beginningOfDocument, offset: item.start).map {
                (item, lineRect(at: $0, blank: body.lineRange(from: item.start).isEmpty))
            }
        }
    }

    /// The caret box at a line's start. On a blank line below another the caret begins one line spacing above the
    /// text, and its height may take that in.
    private func lineRect(at position: UITextPosition, blank: Bool) -> CGRect {
        var rect = textView.caretRect(for: position)
        guard blank, offset(of: position) > 0,
              let style = textView.typingAttributes[.paragraphStyle] as? NSParagraphStyle,
              let font = textView.typingAttributes[.font] as? UIFont else { return rect }
        rect.origin.y += style.lineSpacing
        rect.size.height = font.lineHeight + rect.width
        return rect
    }

    private func offset(of position: UITextPosition) -> Int {
        textView.offset(from: textView.beginningOfDocument, to: position)
    }
}

/// Takes only the touches of its subviews.
private final class PassThroughView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        subviews.contains { !$0.isHidden && $0.frame.contains(point) }
    }
}

/// Read-only note text with its checkboxes, for the recovery views. Consecutive plain lines stay one text.
struct ChecklistText: View {
    let text: StyledText
    let style: MarkStyle
    var supported: Set<String> = []
    var identifier = ""

    private struct Block: Identifiable {
        let id: Int
        let checked: Bool?
        let text: StyledText
    }

    private var blocks: [Block] {
        guard !text.todos.isEmpty else { return [Block(id: 0, checked: nil, text: text)] }
        var result: [Block] = []
        var plainStart: Int?
        var start = 0
        func endPlain(at end: Int) {
            if let from = plainStart { result.append(Block(id: from, checked: nil, text: text.slice(from..<end))) }
            plainStart = nil
        }
        while start <= text.length {
            let line = text.lineRange(from: start)
            if let item = text.block(containing: start), item.type == .todo {
                endPlain(at: max(start - 1, 0))
                result.append(Block(id: start, checked: item.checked, text: text.slice(line)))
            } else if plainStart == nil {
                plainStart = start
            }
            start = line.upperBound + 1
        }
        endPlain(at: text.length)
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(blocks) { block in
                if let checked = block.checked {
                    HStack(alignment: .top, spacing: ChecklistBox.indent - ChecklistBox.side) {
                        Image(uiImage: ChecklistBox.image(checked: checked))
                            .opacity(ChecklistBox.disabledOpacity)
                            .padding(.vertical, (ChecklistBox.rowHeight - ChecklistBox.side) / 2)
                            .accessibilityLabel(Text(verbatim: block.text.spokenLine(from: 0)))
                            .accessibilityValue(Text(verbatim: ChecklistBox.accessibilityValue(checked: checked)))
                            .accessibilityRemoveTraits(.isImage)
                            .accessibilityIdentifier("editor_checkbox")
                        drawn(block.text).padding(.vertical, style.itemPadding)
                    }
                } else {
                    // 24 pt lines as in the recovery frames: 7 pt spacing, 3.5 pt above and below.
                    drawn(block.text).padding(.vertical, 3.5)
                }
            }
        }
    }

    private func drawn(_ part: StyledText) -> some View {
        // A blank line keeps its height.
        Text(part.isEmpty ? AttributedString(" ") : style.swiftUIText(part, supported: supported))
            .font(.system(size: style.size)).lineSpacing(style.lineSpacing)
            .accessibilityIdentifier(identifier)
    }
}
