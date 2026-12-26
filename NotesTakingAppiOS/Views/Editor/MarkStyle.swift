import SwiftUI
import UIKit
import iosMath

/// How the five marks are drawn: bold and italic as font traits, inline code in the monospaced face, underline and
/// strikethrough as line decorations. Shared by the editing field and the read-only draft.
struct MarkStyle {
    let size: CGFloat
    let lineSpacing: CGFloat
    var onFormulaTap: ((Int) -> Void)?
    var formulaModelForSource: ((String) -> AnyObject?)?

    func font(for marks: MarkSet, in type: BlockType? = nil) -> UIFont {
        let look = type?.look
        let size = size * (look?.fontSize ?? BlockLook.bodySize) / BlockLook.bodySize
        let weight: UIFont.Weight = marks.contains(.bold) ? .bold : look?.weight ?? .regular
        let base = marks.contains(.code)
            ? UIFont.monospacedSystemFont(ofSize: size, weight: weight)
            : UIFont.systemFont(ofSize: size, weight: weight)
        guard marks.contains(.italic) else { return base }
        let traits = base.fontDescriptor.symbolicTraits.union(.traitItalic)
        guard let descriptor = base.fontDescriptor.withSymbolicTraits(traits) else { return base }
        return UIFont(descriptor: descriptor, size: size)
    }

    func attributes(for marks: MarkSet, in type: BlockType? = nil) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        var result: [NSAttributedString.Key: Any] = [
            .font: font(for: marks, in: type),
            .foregroundColor: UIColor(ThemeColors.textPrimary),
            .paragraphStyle: paragraph
        ]
        if marks.contains(.underline) { result[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if marks.contains(.strikethrough) { result[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return result
    }

    /// A link is drawn in the accent colour and underlined.
    private var linkAttributes: [NSAttributedString.Key: Any] {
        [.foregroundColor: UIColor(ThemeColors.primary), .underlineStyle: NSUnderlineStyle.single.rawValue]
    }

    /// A ticked item is dimmed and struck through, whatever its text already wears.
    private var tickedAttributes: [NSAttributedString.Key: Any] {
        [.foregroundColor: UIColor(ThemeColors.textSecondary), .strikethroughStyle: NSUnderlineStyle.single.rawValue]
    }

    /// Room above and below a line's text, so a one-line block is a full row.
    func padding(for type: BlockType?) -> CGFloat {
        guard let look = type?.look else { return lineSpacing / 2 }
        return max((look.row - font(for: [], in: type).lineHeight) / 2, lineSpacing / 2)
    }

    /// The spacing of one line. The room between two lines hangs below the first of them, so that a blank last line,
    /// which has no attributes of its own, is placed like any other. `next` is `nil` after the last line.
    private func paragraph(_ type: BlockType?, next: BlockType??) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        paragraph.headIndent = type?.look.indent ?? 0
        paragraph.firstLineHeadIndent = paragraph.headIndent
        paragraph.tailIndent = -(type?.look.endInset ?? 0)
        var room = padding(for: type) + lineSpacing / 2
        if let next {
            room = padding(for: type) + padding(for: next)
            if type != next { room += (type?.look.margin ?? 0) + (next?.look.margin ?? 0) }
        }
        paragraph.paragraphSpacing = max(room - lineSpacing, 0)
        return paragraph
    }

    /// Sets typed lines in and spaces them, touching only the lines that change.
    func applyLines(_ body: StyledText, to storage: NSMutableAttributedString) {
        let types = Dictionary(uniqueKeysWithValues: body.blocks.map { ($0.start, $0.type) })
        let hidden = body.hiddenLines
        var start = 0
        while start < body.length {
            let upper = body.lineRange(from: start).upperBound
            let next = min(upper + 1, body.length)
            let line = NSRange(location: start, length: next - start)
            // The spacing is to the next line that is shown.
            let end = hidden.first { $0.start == upper }?.end ?? upper
            let wanted = paragraph(types[start], next: end < body.length ? .some(types[end + 1]) : nil)
            var same = NSRange()
            let current = storage.attribute(.paragraphStyle, at: start, longestEffectiveRange: &same, in: line)
            if same != line || current as? NSParagraphStyle != wanted {
                storage.addAttribute(.paragraphStyle, value: wanted, range: line)
            }
            start = next
        }
    }

    /// Lines a closed toggle hides keep their text and take no room: clear, tiny and without spacing. Call it last.
    func hide(_ body: StyledText, in storage: NSMutableAttributedString) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.maximumLineHeight = 0.01
        for hidden in body.hiddenLines {
            let lower = hidden.start + 1
            let upper = min(hidden.end + 1, body.length)
            guard lower < upper else { continue }
            storage.setAttributes(
                [.font: UIFont.systemFont(ofSize: 0.01), .foregroundColor: UIColor.clear, .paragraphStyle: paragraph],
                range: NSRange(location: lower, length: upper - lower)
            )
        }
    }

    /// What typing at `offset` looks like, in a typed line included.
    func typingAttributes(_ marks: MarkSet, in body: StyledText, at offset: Int) -> [NSAttributedString.Key: Any] {
        guard !body.blocks.isEmpty else { return attributes(for: marks) }
        let block = body.block(containing: offset)
        var result = attributes(for: marks, in: block?.type)
        let upper = body.lineRange(from: body.lineStart(of: offset)).upperBound
        let end = body.hiddenLines.first { $0.start == upper }?.end ?? upper
        result[.paragraphStyle] = paragraph(
            block?.type, next: end < body.length ? .some(body.block(containing: end + 1)?.type) : nil
        )
        if block?.checked == true { result.merge(tickedAttributes) { $1 } }
        return result
    }

    func attributedString(_ body: StyledText) -> NSAttributedString {
        let result = NSMutableAttributedString(string: body.text, attributes: attributes(for: []))
        apply(body, in: 0..<body.length, to: result)
        return result
    }

    /// Draws `range` of `body` onto `storage`: plain first, then each marked piece.
    func apply(_ body: StyledText, in range: Range<Int>, to storage: NSMutableAttributedString) {
        guard !range.isEmpty else { return }
        storage.setAttributes(attributes(for: []), range: NSRange(location: range.lowerBound, length: range.count))
        for piece in body.segments(in: range) where !piece.marks.isEmpty {
            storage.setAttributes(
                attributes(for: piece.marks),
                range: NSRange(location: piece.range.lowerBound, length: piece.range.count)
            )
        }
        applyBlockFonts(body, in: range, to: storage)
        for link in body.links(in: range) {
            storage.addAttributes(
                linkAttributes, range: NSRange(location: range.lowerBound + link.start, length: link.end - link.start)
            )
        }
        for ticked in body.tickedRanges {
            let shown = ticked.clamped(to: range)
            guard !shown.isEmpty else { continue }
            storage.addAttributes(tickedAttributes, range: NSRange(location: shown.lowerBound, length: shown.count))
        }
        for formula in body.formulas where range.contains(formula.offset) {
            storage.addAttribute(.attachment, value: FormulaFallbackAttachment(
                source: formula.source, fontSize: size, offset: formula.offset, onTap: onFormulaTap,
                formulaModel: formulaModelForSource?(formula.source),
                dimmed: body.block(containing: formula.offset)?.checked == true
            ),
                                 range: NSRange(location: formula.offset, length: 1))
        }
    }

    /// Headings and toggle titles have a size and weight of their own.
    private func applyBlockFonts(_ body: StyledText, in range: Range<Int>, to storage: NSMutableAttributedString) {
        for block in body.blocks where block.type.look.weight != nil {
            let line = body.lineRange(from: block.start)
            let shown = (line.lowerBound..<min(line.upperBound + 1, body.length)).clamped(to: range)
            guard !shown.isEmpty else { continue }
            for piece in body.segments(in: shown) {
                storage.addAttribute(
                    .font, value: font(for: piece.marks, in: block.type),
                    range: NSRange(location: piece.range.lowerBound, length: piece.range.count)
                )
            }
        }
    }

    /// The same drawing for a read-only SwiftUI `Text`.
    /// A formula in `supported` reads as its source; any other is marked unavailable above its source.
    func swiftUIText(_ body: StyledText, supported: Set<String> = []) -> AttributedString {
        let units = Array(body.text.utf16)
        let formulaCuts = body.formulas.flatMap { [$0.offset, $0.offset + 1] }
        let linkCuts = body.links.flatMap { [$0.start, $0.end] }
        let cuts = Set([0, units.count] + body.spans.flatMap { [$0.start, $0.end] } + formulaCuts + linkCuts
            + body.blocks.flatMap { [$0.start, body.lineRange(from: $0.start).upperBound] }).sorted()
        var result = AttributedString()
        for (lower, upper) in zip(cuts, cuts.dropFirst()) {
            let marks = body.marks(at: lower)
            let formula = body.formulas.first { $0.offset == lower }
            let content = formula.map {
                supported.contains($0.source)
                    ? $0.source : "\n\(String(localized: "editor_formula_unavailable"))\n\($0.source)\n"
            } ?? String(decoding: units[lower..<upper], as: UTF16.self)
            var piece = AttributedString(content)
            piece.font = Font(font(for: marks, in: body.block(containing: lower)?.type))
            if marks.contains(.underline) { piece.underlineStyle = .single }
            if marks.contains(.strikethrough) { piece.strikethroughStyle = .single }
            if let link = body.link(on: lower) {
                piece.link = NoteLinkURL.make(link.targetId)
                piece.foregroundColor = ThemeColors.primary
                piece.underlineStyle = .single
            }
            if body.block(containing: lower)?.checked == true {
                piece.foregroundColor = ThemeColors.textSecondary
                piece.strikethroughStyle = .single
            }
            result.append(piece)
        }
        return result
    }
}

/// Carries a link's target through a tappable SwiftUI `Text`.
enum NoteLinkURL {
    private static let scheme = "notelink"

    static func make(_ targetId: String) -> URL? {
        var parts = URLComponents()
        parts.scheme = scheme
        parts.path = targetId
        return parts.url
    }

    static func target(of url: URL) -> String? {
        guard url.scheme == scheme else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.path
    }
}

/// A view-based attachment keeps the source visible and scrollable while occupying one text position.
private final class FormulaFallbackAttachment: NSTextAttachment {
    let source: String
    let fontSize: CGFloat
    let offset: Int
    let onTap: ((Int) -> Void)?
    let formulaModel: AnyObject?
    /// In a ticked item.
    let dimmed: Bool
    fileprivate let renderedSize: CGSize?
    /// How far the rendered formula reaches below its own baseline.
    fileprivate let renderedDescent: CGFloat
    fileprivate var scrollViewportWidth: CGFloat = 0
    fileprivate var showsScrollIndicator = false

    init(source: String, fontSize: CGFloat, offset: Int, onTap: ((Int) -> Void)?, formulaModel: AnyObject?,
         dimmed: Bool) {
        self.source = source
        self.fontSize = fontSize
        self.offset = offset
        self.onTap = onTap
        self.formulaModel = formulaModel
        self.dimmed = dimmed
        if let list = formulaModel as? MTMathList {
            let math = MTMathUILabel()
            math.mathList = list
            math.mode = .text
            math.textAlignment = .left
            math.fontSize = fontSize
            let size = math.sizeThatFits(.zero)
            math.frame = CGRect(origin: .zero, size: size)
            math.layoutIfNeeded()
            renderedSize = size
            // The label draws with y pointing up, so the baseline's position is its height above the bottom edge.
            renderedDescent = math.displayList?.position.y ?? 0
        } else {
            renderedSize = nil
            renderedDescent = 0
        }
        super.init(data: nil, ofType: nil)
    }

    required init?(coder: NSCoder) { return nil }

    override func viewProvider(
        for parentView: UIView?, location: any NSTextLocation, textContainer: NSTextContainer?
    ) -> NSTextAttachmentViewProvider? {
        FormulaFallbackProvider(
            textAttachment: self, parentView: parentView,
            textLayoutManager: textContainer?.textLayoutManager, location: location
        )
    }
}

private final class FormulaFallbackProvider: NSTextAttachmentViewProvider {
    override init(
        textAttachment: NSTextAttachment, parentView: UIView?,
        textLayoutManager: NSTextLayoutManager?, location: any NSTextLocation
    ) {
        super.init(textAttachment: textAttachment, parentView: parentView, textLayoutManager: textLayoutManager,
                   location: location)
        tracksTextAttachmentViewBounds = true
    }

    override func loadView() {
        guard let attachment = textAttachment as? FormulaFallbackAttachment else { return }
        let container = FormulaFallbackView()
        installTap(on: container, attachment: attachment)
        container.isAccessibilityElement = true
        container.accessibilityValue = attachment.source
        container.accessibilityIdentifier = "editor_formula_rendered"
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.isAccessibilityElement = false
        scroll.delegate = container

        if let list = attachment.formulaModel as? MTMathList {
            container.addSubview(scroll)
            installRenderedFormula(list, fontSize: attachment.fontSize, attachment: attachment, in: scroll,
                                   container: container)
            if attachment.showsScrollIndicator {
                container.installScrollIndicator(below: scroll)
            } else {
                NSLayoutConstraint.activate([
                    scroll.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                    scroll.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                    scroll.topAnchor.constraint(equalTo: container.topAnchor),
                    scroll.bottomAnchor.constraint(equalTo: container.bottomAnchor)
                ])
            }
        } else {
            installFallbackSource(attachment, in: scroll, container: container)
        }
        view = container
    }

    private func installTap(on container: FormulaFallbackView, attachment: FormulaFallbackAttachment) {
        guard let action = attachment.onTap else { return }
        container.action = { action(attachment.offset) }
        let gesture = UITapGestureRecognizer(target: container, action: #selector(FormulaFallbackView.activate))
        gesture.cancelsTouchesInView = false
        container.addGestureRecognizer(gesture)
    }

    private func installRenderedFormula(
        _ list: MTMathList, fontSize: CGFloat, attachment: FormulaFallbackAttachment,
        in scroll: UIScrollView, container: FormulaFallbackView
    ) {
        let math = MTMathUILabel()
        math.mathList = list
        math.mode = .text
        math.textAlignment = .left
        math.fontSize = fontSize
        math.backgroundColor = .clear
        math.textColor = UIColor(attachment.dimmed ? ThemeColors.textSecondary : ThemeColors.formulaInk)
        math.isAccessibilityElement = false
        math.sizeToFit()
        scroll.accessibilityIdentifier = "editor_formula_render_scroll"
        scroll.addSubview(math)
        scroll.contentSize = math.bounds.size
        container.accessibilityLabel = String(localized: "editor_formula_title")
        container.formulaContentWidth = math.bounds.width
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: container.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: container.bottomAnchor,
                                           constant: attachment.showsScrollIndicator ? -6 : 0)
        ])
    }

    private func installFallbackSource(
        _ attachment: FormulaFallbackAttachment, in scroll: UIScrollView, container: FormulaFallbackView
    ) {
        let fontSize = attachment.fontSize
        let title = String(localized: "editor_formula_unavailable")
        container.accessibilityLabel = title
        let label = UILabel()
        label.text = title
        label.font = .systemFont(ofSize: fontSize, weight: .semibold)
        label.textColor = UIColor(ThemeColors.textSecondary)
        let source = UILabel()
        source.text = attachment.source
        source.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        source.textColor = UIColor(attachment.dimmed ? ThemeColors.textSecondary : ThemeColors.textPrimary)
        source.sizeToFit()
        scroll.accessibilityIdentifier = "editor_formula_unavailable_source"
        scroll.addSubview(source)
        scroll.contentSize = source.bounds.size
        label.translatesAutoresizingMaskIntoConstraints = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)
        container.addSubview(scroll)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            label.topAnchor.constraint(equalTo: container.topAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor),
            scroll.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 4),
            scroll.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
    }

    override func attachmentBounds(
        for attributes: [NSAttributedString.Key: Any] = [:], location: any NSTextLocation,
        textContainer: NSTextContainer?, proposedLineFragment: CGRect, position: CGPoint
    ) -> CGRect {
        if let attachment = textAttachment as? FormulaFallbackAttachment, let renderedSize = attachment.renderedSize {
            let width = min(max(CGFloat(1), renderedSize.width), max(CGFloat(1), proposedLineFragment.width))
            attachment.scrollViewportWidth = width
            attachment.showsScrollIndicator = renderedSize.width > width + 0.5
            let indicator: CGFloat = attachment.showsScrollIndicator ? 6 : 0
            // Puts the formula's baseline on the text's baseline; the scroll indicator hangs below it.
            return CGRect(x: 0, y: -(attachment.renderedDescent + indicator), width: width,
                          height: renderedSize.height + indicator)
        }
        let width = max(1, proposedLineFragment.width)
        return CGRect(x: 0, y: 0, width: width, height: 52)
    }
}

private final class FormulaFallbackView: UIView, UIScrollViewDelegate {
    var action: (() -> Void)?
    var formulaContentWidth: CGFloat = 0
    private var scrollThumb: UIView?
    private var scrollThumbLeading: NSLayoutConstraint?
    private var scrollThumbWidth: NSLayoutConstraint?

    func installScrollIndicator(below scroll: UIScrollView) {
        let thumb = UIView()
        thumb.backgroundColor = UIColor(ThemeColors.textSecondary)
        thumb.layer.cornerRadius = 1
        thumb.isAccessibilityElement = false
        thumb.translatesAutoresizingMaskIntoConstraints = false
        addSubview(thumb)
        scrollThumb = thumb
        let leading = thumb.leadingAnchor.constraint(equalTo: leadingAnchor)
        let width = thumb.widthAnchor.constraint(equalToConstant: 24)
        scrollThumbLeading = leading
        scrollThumbWidth = width
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: thumb.topAnchor, constant: -2),
            leading,
            thumb.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            thumb.heightAnchor.constraint(equalToConstant: 2),
            width
        ])
        updateScrollIndicator(scroll)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updateScrollIndicator(scrollView)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let scrollView = subviews.first(where: { $0 is UIScrollView }) as? UIScrollView else { return }
        updateScrollIndicator(scrollView)
    }

    private func updateScrollIndicator(_ scrollView: UIScrollView) {
        guard let scrollThumb else { return }
        let viewportWidth = scrollView.bounds.width
        let contentWidth = max(viewportWidth, formulaContentWidth)
        guard viewportWidth > 0, contentWidth > viewportWidth else {
            scrollThumb.isHidden = true
            return
        }
        scrollThumb.isHidden = false
        let thumbWidth = max(24, viewportWidth * viewportWidth / contentWidth)
        let maxOffset = max(0, contentWidth - viewportWidth)
        let progress = maxOffset > 0 ? min(1, max(0, scrollView.contentOffset.x / maxOffset)) : 0
        let maxTravel = max(0, viewportWidth - thumbWidth)
        scrollThumbLeading?.constant = maxTravel * progress
        scrollThumbWidth?.constant = thumbWidth
    }

    @objc func activate() { action?() }

    override func accessibilityActivate() -> Bool {
        guard let action else { return false }
        action()
        return true
    }
}
