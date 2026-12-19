import SwiftUI
import UIKit

/// How the five marks are drawn: bold and italic as font traits, inline code in the monospaced face, underline and
/// strikethrough as line decorations. Shared by the editing field and the read-only draft.
struct MarkStyle {
    let size: CGFloat
    let lineSpacing: CGFloat

    func font(for marks: MarkSet) -> UIFont {
        let weight: UIFont.Weight = marks.contains(.bold) ? .bold : .regular
        let base = marks.contains(.code)
            ? UIFont.monospacedSystemFont(ofSize: size, weight: weight)
            : UIFont.systemFont(ofSize: size, weight: weight)
        guard marks.contains(.italic) else { return base }
        let traits = base.fontDescriptor.symbolicTraits.union(.traitItalic)
        guard let descriptor = base.fontDescriptor.withSymbolicTraits(traits) else { return base }
        return UIFont(descriptor: descriptor, size: size)
    }

    func attributes(for marks: MarkSet) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        var result: [NSAttributedString.Key: Any] = [
            .font: font(for: marks),
            .foregroundColor: UIColor(ThemeColors.textPrimary),
            .paragraphStyle: paragraph
        ]
        if marks.contains(.underline) { result[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if marks.contains(.strikethrough) { result[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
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
    }

    /// The same drawing for a read-only SwiftUI `Text`.
    func swiftUIText(_ body: StyledText) -> AttributedString {
        let units = Array(body.text.utf16)
        let cuts = Set([0, units.count] + body.spans.flatMap { [$0.start, $0.end] }).sorted()
        var result = AttributedString()
        for (lower, upper) in zip(cuts, cuts.dropFirst()) {
            let marks = body.marks(at: lower)
            var piece = AttributedString(String(decoding: units[lower..<upper], as: UTF16.self))
            piece.font = Font(font(for: marks))
            if marks.contains(.underline) { piece.underlineStyle = .single }
            if marks.contains(.strikethrough) { piece.strikethroughStyle = .single }
            result.append(piece)
        }
        return result
    }
}
