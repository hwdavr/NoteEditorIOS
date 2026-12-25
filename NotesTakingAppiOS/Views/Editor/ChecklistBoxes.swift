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

/// A toggle's arrow, as large as a checkbox's target and never disabled. The arrow itself is drawn beneath it.
final class ToggleArrowControl: UIControl {
    var onToggle: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityIdentifier = "editor_toggle"
        accessibilityTraits = .button
        addAction(UIAction { [weak self] _ in self?.onToggle?() }, for: .touchUpInside)
    }

    required init?(coder: NSCoder) { return nil }

    func show(open: Bool, text: String) {
        accessibilityLabel = text
        accessibilityValue = open
            ? String(localized: "editor_toggle_open") : String(localized: "editor_toggle_closed")
    }

    override func accessibilityActivate() -> Bool {
        onToggle?()
        return true
    }
}

/// The body's text view with what typed lines draw around it: backgrounds behind, markers and checkboxes over. They
/// are beside the text view, not in it, because a text view is one element to a screen reader.
final class EditorBodyView: UIView {
    let textView: PlainTextView
    /// The items of the text on screen, which can be ahead of the note while an input method holds a word.
    var shownBody: () -> StyledText = { .empty }
    var ticksEnabled = false
    var onTick: (Int) -> Void = { _ in }
    var onToggle: (Int) -> Void = { _ in }
    var bodySize = BlockLook.bodySize
    var lineSpacing: CGFloat = 0
    private let decorations = BlockDecorations()
    private let overlay = PassThroughView()
    private var boxes: [ChecklistBoxControl] = []
    private var arrows: [ToggleArrowControl] = []

    init(textView: PlainTextView) {
        self.textView = textView
        super.init(frame: .zero)
        overlay.clipsToBounds = true
        addSubview(decorations.behind)
        addSubview(textView)
        addSubview(decorations.beside)
        addSubview(overlay)
        textView.onLayout = { [weak self] in self?.placeBoxes() }
    }

    required init?(coder: NSCoder) { return nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        textView.frame = bounds
        decorations.behind.frame = bounds
        decorations.beside.frame = bounds
        overlay.frame = bounds.insetBy(dx: -ChecklistBox.bleed, dy: 0)
        placeBoxes()
    }

    /// The targets reach past the text to the edge of the screen.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        super.point(inside: point, with: event) || overlay.point(inside: convert(point, to: overlay), with: event)
    }

    func placeBoxes() {
        let body = shownBody()
        let lines = body.blocks.isEmpty ? [] : visibleLines(of: body)
        decorations.show(lines, of: body, width: textView.bounds.width) {
            decorations.behind.convert($0, from: textView)
        }
        let todos = lines.filter { $0.block.type == .todo }
        while boxes.count < todos.count {
            let box = ChecklistBoxControl()
            overlay.addSubview(box)
            boxes.append(box)
        }
        for (index, box) in boxes.enumerated() {
            guard index < todos.count else {
                box.isHidden = true
                continue
            }
            let line = todos[index]
            let item = line.block
            box.isHidden = false
            box.frame = target(of: line)
            box.show(checked: item.checked, text: body.spokenLine(from: item.start), enabled: ticksEnabled,
                     boxX: line.trailing ? ChecklistBox.indent - ChecklistBox.side : ChecklistBox.bleed)
            box.onTick = { [weak self] in self?.tick(item.start) }
        }
        placeArrows(lines.filter { $0.block.type == .toggle }, of: body)
    }

    private func placeArrows(_ toggles: [PlacedLine], of body: StyledText) {
        while arrows.count < toggles.count {
            let arrow = ToggleArrowControl()
            overlay.addSubview(arrow)
            arrows.append(arrow)
        }
        for (index, arrow) in arrows.enumerated() {
            guard index < toggles.count else {
                arrow.isHidden = true
                continue
            }
            let line = toggles[index]
            arrow.isHidden = false
            arrow.frame = target(of: line)
            arrow.show(open: line.block.isOpen, text: body.spokenLine(from: line.block.start))
            arrow.onToggle = { [weak self] in
                self?.commitMarkedText()
                self?.onToggle(line.block.start)
            }
        }
    }

    /// From the screen edge to the line's text, centred on its first row.
    private func target(of line: PlacedLine) -> CGRect {
        let edge = line.trailing ? textView.bounds.width - ChecklistBox.indent : -ChecklistBox.bleed
        let area = CGRect(x: edge, y: line.center - ChecklistBox.rowHeight / 2,
                          width: ChecklistBox.indent + ChecklistBox.bleed, height: ChecklistBox.rowHeight)
        return overlay.convert(area, from: textView)
    }

    /// A word the input method still holds is part of the note before a marker's tap is.
    private func commitMarkedText() {
        if textView.markedTextRange != nil { textView.unmarkText() }
    }

    private func tick(_ start: Int) {
        commitMarkedText()
        onTick(start)
    }

    /// The typed lines on screen, where the text view has them.
    private func visibleLines(of body: StyledText) -> [PlacedLine] {
        let shown = textView.bounds
        guard shown.height > 0,
              let top = textView.closestPosition(to: CGPoint(x: shown.midX, y: shown.minY)),
              let bottom = textView.closestPosition(to: CGPoint(x: shown.midX, y: shown.maxY)) else { return [] }
        let first = body.lineStart(of: min(offset(of: top), body.length))
        let last = offset(of: bottom)
        let style = MarkStyle(size: bodySize, lineSpacing: lineSpacing)
        return body.blocks.filter { $0.start >= first && $0.start <= last }.compactMap { block in
            let range = body.lineRange(from: block.start)
            guard let start = textView.position(from: textView.beginningOfDocument, offset: range.lowerBound),
                  let end = textView.position(from: textView.beginningOfDocument, offset: range.upperBound)
            else { return nil }
            let head = lineRect(at: start, blank: range.isEmpty)
            let tail = range.isEmpty ? head : textView.caretRect(for: end)
            let pad = style.padding(for: block.type)
            return PlacedLine(block: block, top: head.minY - pad, bottom: tail.maxY + pad, center: head.midY,
                              trailing: head.midX > textView.bounds.width / 2)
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
