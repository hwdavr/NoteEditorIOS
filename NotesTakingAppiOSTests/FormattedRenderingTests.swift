import Foundation
import Testing
import UIKit
import iosMath
@testable import NotesTakingAppiOS

/// How the editor draws the model: the redraw ranges between two states and the attributes each mark produces in
/// the text view's attributed text.
struct FormattedRenderingTests {
    private func span(_ start: Int, _ end: Int, _ marks: MarkSet) -> MarkSpan {
        MarkSpan(start: start, end: end, marks: marks)
    }

    // note-editor#AC-049 note-editor#AC-001
    @Test func identicalStatesHaveNothingToRedraw() {
        let body = StyledText(text: "Discuss roadmap today", spans: [span(8, 15, .bold)])
        #expect(body.changedRanges(from: body).isEmpty)
    }

    // note-editor#AC-001
    @Test func aMarkChangeRedrawsOnlyTheChangedPiece() {
        let plain = StyledText(text: "Discuss roadmap today")
        let marked = StyledText(text: "Discuss roadmap today", spans: [span(8, 15, .bold)])
        #expect(marked.changedRanges(from: plain) == [8..<15])
        #expect(plain.changedRanges(from: marked) == [8..<15])
    }

    // note-editor#AC-003
    @Test func aMarkSwappedForAnotherRedrawsTheWholePiece() {
        let bold = StyledText(text: "abcdef", spans: [span(1, 4, .bold)])
        let italic = StyledText(text: "abcdef", spans: [span(1, 4, .italic)])
        #expect(italic.changedRanges(from: bold) == [1..<4])
    }

    // note-editor#AC-049
    @Test func typingRedrawsTheInsertedUnitsAndLeavesMarkedTextBeyondItAlone() {
        let old = StyledText(text: "ab cd", spans: [span(3, 5, .bold)])
        let new = StyledText(text: "abXY cd", spans: [span(5, 7, .bold)])
        #expect(new.changedRanges(from: old) == [2..<4])
    }

    // note-editor#AC-049
    @Test func aReplacementWithMarksOnBothSidesRedrawsOnlyTheReplacedRange() {
        let old = StyledText(text: "aaBBcc", spans: [span(0, 2, .bold), span(4, 6, .italic)])
        let new = StyledText(text: "aaXcc", spans: [span(0, 2, .bold), span(3, 5, .italic)])
        #expect(new.changedRanges(from: old) == [2..<3])
    }

    // note-editor#AC-049
    @Test func aDeletionRedrawsNothingWhenNoMarkMovesAcrossIt() {
        let old = StyledText(text: "abcd", spans: [span(0, 1, .bold)])
        let new = StyledText(text: "abd", spans: [span(0, 1, .bold)])
        #expect(new.changedRanges(from: old).isEmpty)
    }

    // note-editor#AC-049
    @Test func aSurrogatePairIsRedrawnWhole() {
        let old = StyledText(text: "a\u{1F600}b")
        let new = StyledText(text: "a\u{1F601}b")
        #expect(new.changedRanges(from: old) == [1..<3])
    }

    // note-editor#AC-049
    @Test func rangesAreOrderedNeverTouchAndNeverEmpty() {
        let old = StyledText(text: "aaaa bbbb cccc", spans: [span(0, 4, .bold), span(10, 14, .code)])
        let new = StyledText(text: "aaaa Zbbbb cccc", spans: [span(1, 4, .bold), span(11, 15, .italic)])
        let ranges = new.changedRanges(from: old)
        #expect(!ranges.isEmpty)
        for range in ranges { #expect(!range.isEmpty) }
        for (first, second) in zip(ranges, ranges.dropFirst()) { #expect(first.upperBound < second.lowerBound) }
    }

    // note-editor#AC-001 note-editor#AC-044
    @Test func eachMarkIsDrawnInTheTextViewsAttributedText() throws {
        let style = MarkStyle(size: 17, lineSpacing: 4)
        let text = "bold ital under strike code both"
        let body = StyledText(text: text, spans: [
            span(0, 4, .bold), span(5, 9, .italic), span(10, 15, .underline), span(16, 22, .strikethrough),
            span(23, 27, .code), span(28, 32, [.bold, .italic])
        ])
        let view = UITextView()
        view.textStorage.setAttributedString(style.attributedString(body))
        let drawn = try #require(view.attributedText)

        func attributes(at offset: Int) -> [NSAttributedString.Key: Any] {
            drawn.attributes(at: offset, effectiveRange: nil)
        }
        func font(at offset: Int) throws -> UIFont { try #require(attributes(at: offset)[.font] as? UIFont) }

        #expect(try font(at: 0).fontDescriptor.symbolicTraits.contains(.traitBold))
        #expect(try !font(at: 0).fontDescriptor.symbolicTraits.contains(.traitItalic))
        #expect(try font(at: 5).fontDescriptor.symbolicTraits.contains(.traitItalic))
        #expect(try !font(at: 5).fontDescriptor.symbolicTraits.contains(.traitBold))
        #expect(attributes(at: 10)[.underlineStyle] as? Int == NSUnderlineStyle.single.rawValue)
        #expect(attributes(at: 16)[.strikethroughStyle] as? Int == NSUnderlineStyle.single.rawValue)
        #expect(try font(at: 23).fontDescriptor.symbolicTraits.contains(.traitMonoSpace))
        #expect(try font(at: 28).fontDescriptor.symbolicTraits.isSuperset(of: [.traitBold, .traitItalic]))

        // Unmarked text carries none of the decorations, and a mark ends where its span ends.
        #expect(attributes(at: 4)[.underlineStyle] == nil)
        #expect(attributes(at: 4)[.strikethroughStyle] == nil)
        #expect(try !font(at: 4).fontDescriptor.symbolicTraits.contains(.traitBold))
        #expect(attributes(at: 9)[.underlineStyle] == nil)
        #expect(attributes(at: 15)[.strikethroughStyle] == nil)
        #expect(try !font(at: 22).fontDescriptor.symbolicTraits.contains(.traitMonoSpace))
    }

    // note-editor#AC-049
    @Test func redrawingOnlyTheChangedRangesGivesTheSameAttributesAsDrawingAll() throws {
        let style = MarkStyle(size: 17, lineSpacing: 4)
        let old = StyledText(text: "aaaa bbbb", spans: [span(0, 4, .bold)])
        let new = StyledText(text: "aaaa bbbb", spans: [span(5, 9, .underline)])
        let storage = NSMutableAttributedString(attributedString: style.attributedString(old))
        for range in new.changedRanges(from: old) { style.apply(new, in: range, to: storage) }
        let full = style.attributedString(new)
        #expect(storage.string == full.string)
        for offset in 0..<full.length {
            let partial = storage.attributes(at: offset, effectiveRange: nil)
            let whole = full.attributes(at: offset, effectiveRange: nil)
            #expect((partial[.font] as? UIFont) == (whole[.font] as? UIFont), "font differs at \(offset)")
            #expect(partial[.underlineStyle] as? Int == whole[.underlineStyle] as? Int, "underline at \(offset)")
        }
    }

    // note-editor#AC-049
    @Test @MainActor func copyAndCutPutPlainTextOnTheBoardAndPasteInsertsPlainText() throws {
        let style = MarkStyle(size: 17, lineSpacing: 4)
        let body = StyledText(text: "one two three", spans: [span(4, 7, [.bold, .italic])])
        let view = PlainTextView()
        view.textStorage.setAttributedString(style.attributedString(body))

        view.selectedRange = NSRange(location: 4, length: 3)
        view.copy(nil)
        #expect(UIPasteboard.general.string == "two")
        let rich = UIPasteboard.general.types.filter { $0.contains("rtf") || $0.contains("html") }
        #expect(rich.isEmpty, "copy put rich text on the pasteboard: \(rich)")

        view.selectedRange = NSRange(location: 13, length: 0)
        view.paste(nil)
        #expect(view.text == "one two threetwo")

        view.selectedRange = NSRange(location: 0, length: 4)
        view.cut(nil)
        #expect(UIPasteboard.general.string == "one ")
        #expect(view.text == "two threetwo")
    }
}

extension FormattedRenderingTests {
    @MainActor @Test func unavailableFormulaIsAnAtomicAccessibleNativeAttachment() throws {
        let formula = FormulaElement(offset: 1, source: String(repeating: "a \\ll b ", count: 30),
                                     originalPayload: "payload")
        let body = StyledText(text: "A\u{FFFC}B", formulas: [formula])
        let view = PlainTextView.makeTextKit2()
        #expect(!view.history.undoAvailable)
        view.frame = CGRect(x: 0, y: 0, width: 320, height: 180)
        view.textStorage.setAttributedString(MarkStyle(size: 14, lineSpacing: 7).attributedString(body))
        let attachment = view.textStorage.attribute(.attachment, at: 1, effectiveRange: nil)
        #expect(attachment is NSTextAttachment)
        #expect(view.text == body.text)
        let layout = try #require(view.textLayoutManager)
        let content = try #require(layout.textContentManager)
        layout.ensureLayout(for: content.documentRange)
        view.layoutIfNeeded()
        func descendants(_ parent: UIView) -> [UIView] {
            parent.subviews.flatMap { [$0] + descendants($0) }
        }
        let fallback = descendants(view).first { $0.accessibilityLabel == "Formula unavailable" }
        #expect(fallback?.accessibilityValue == formula.source)
        let sourceScroll = try #require(descendants(view).first {
            $0.accessibilityIdentifier == "editor_formula_unavailable_source"
        } as? UIScrollView)
        #expect(sourceScroll.contentSize.width > sourceScroll.bounds.width)
        sourceScroll.setContentOffset(CGPoint(x: 10, y: 0), animated: false)
        #expect(sourceScroll.contentOffset.x == 10)
    }

    // note-editor#AC-005 note-editor#AC-117 (UI-06)
    @MainActor @Test func renderedFormulasSitOnTheTextBaseline() async throws {
        let sources = ["x^2", #"\frac{a}{b}"#]
        var models: [String: AnyObject] = [:]
        for source in sources {
            models[source] = await NativeFormulaValidator.prepareForRendering(source).renderModel
        }
        let style = MarkStyle(size: 14, lineSpacing: 7, formulaModelForSource: { models[$0] })
        let body = StyledText(
            text: "A\u{FFFC} \u{FFFC} B",
            formulas: sources.enumerated().map {
                FormulaElement(offset: 1 + $0.offset * 2, source: $0.element, originalPayload: "payload")
            }
        )
        let view = PlainTextView.makeTextKit2()
        view.frame = CGRect(x: 0, y: 0, width: 320, height: 180)
        view.textStorage.setAttributedString(style.attributedString(body))
        let layout = try #require(view.textLayoutManager)
        let content = try #require(layout.textContentManager)
        layout.ensureLayout(for: content.documentRange)
        view.layoutIfNeeded()
        let fragment = try #require(layout.textLayoutFragment(for: content.documentRange.location))
        let line = try #require(fragment.textLineFragments.first)
        let textBaseline = view.textContainerInset.top + fragment.layoutFragmentFrame.minY
            + line.typographicBounds.minY + line.glyphOrigin.y
        func descendants(_ parent: UIView) -> [UIView] {
            parent.subviews.flatMap { [$0] + descendants($0) }
        }
        let formulas = descendants(view).compactMap { $0 as? MTMathUILabel }

        #expect(formulas.count == 2)
        for math in formulas {
            math.layoutIfNeeded()
            let drawn = try #require(math.displayList)
            let top = math.convert(math.bounds, to: view).minY
            // The label draws with y pointing up, so the baseline is that far above its bottom edge.
            let baseline = top + math.bounds.height - drawn.position.y
            #expect(abs(baseline - textBaseline) <= 1, "formula at \(baseline), text at \(textBaseline)")
        }
    }

    // note-editor#AC-005 note-editor#AC-118 note-editor#AC-117 intent#SC-001
    @MainActor @Test func supportedWideFormulaUsesNativeMathAndScrollsInsideItsAttachment() async throws {
        let source = String(repeating: "x+", count: 60) + "x"
        let preparation = await NativeFormulaValidator.prepareForRendering(source)
        #expect(preparation.isSupported)
        var activatedOffset: Int?
        let style = MarkStyle(
            size: 14, lineSpacing: 7,
            onFormulaTap: { activatedOffset = $0 },
            formulaModelForSource: { $0 == source ? preparation.renderModel : nil }
        )
        let body = StyledText(
            text: "A\u{FFFC}B",
            formulas: [FormulaElement(offset: 1, source: source, originalPayload: "payload")]
        )
        let view = PlainTextView.makeTextKit2()
        view.frame = CGRect(x: 0, y: 0, width: 320, height: 180)
        view.textStorage.setAttributedString(style.attributedString(body))
        let layout = try #require(view.textLayoutManager)
        let content = try #require(layout.textContentManager)
        layout.ensureLayout(for: content.documentRange)
        view.layoutIfNeeded()
        func descendants(_ parent: UIView) -> [UIView] {
            parent.subviews.flatMap { [$0] + descendants($0) }
        }
        let math = try #require(descendants(view).first { $0 is MTMathUILabel } as? MTMathUILabel)
        #expect(math.bounds.width > 0)
        let scroll = try #require(descendants(view).first {
            $0.accessibilityIdentifier == "editor_formula_render_scroll"
        } as? UIScrollView)
        #expect(scroll.contentSize.width > scroll.bounds.width)
        scroll.setContentOffset(CGPoint(x: 20, y: 0), animated: false)
        #expect(scroll.contentOffset.x == 20)
        let formula = try #require(descendants(view).first { $0.accessibilityLabel == "Formula" })
        #expect(formula.accessibilityValue == source)
        #expect(formula.accessibilityActivate())
        #expect(activatedOffset == 1)
    }
}
