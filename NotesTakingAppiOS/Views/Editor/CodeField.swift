import SwiftUI
import UIKit

/// The code of one block: a text field that keeps exactly what is typed and scrolls sideways instead of wrapping
/// (code-blocks#AC-006, AC-012). As in the note body, nothing is reported or redrawn while an input method or
/// dictation holds uncommitted text.
struct CodeField: UIViewRepresentable {
    let text: String
    /// `nil` when the cursor is elsewhere; the field then keeps its own.
    let selection: TextSelection?
    let editable: Bool
    let size: CGFloat
    let lineHeight: CGFloat
    /// Setting this moves the cursor here; the keyboard stays open when another field had it.
    @Binding var focused: Bool
    let onEdit: (String, TextSelection, Bool) -> Void
    let onSelection: (TextSelection) -> Void
    /// Backspace before the first character, which leaves the code as it is.
    var onBackspaceAtStart: () -> Void = {}
    /// What a screen reader calls the field.
    var label = ""
    /// The colored ranges of `text`.
    var tokens: [CodeToken] = []
    var identifier = "code_block_input"

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> CodeScrollView {
        let view = CodeScrollView()
        view.textView.delegate = context.coordinator
        view.textView.accessibilityIdentifier = identifier
        return view
    }

    /// The field takes the width it is offered, so a long line never widens the note.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: CodeScrollView, context: Context) -> CGSize? {
        let fitted = uiView.textView.fittedSize
        return CGSize(width: proposal.width ?? fitted.width, height: fitted.height)
    }

    func updateUIView(_ view: CodeScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        let textView = view.textView
        textView.onBackspaceAtStart = { [onBackspaceAtStart] in
            onBackspaceAtStart()
            return true
        }
        if !editable && textView.isFirstResponder {
            // Giving up the keyboard inside a view update sends SwiftUI into a loop, so it is done after it.
            DispatchQueue.main.async { [weak textView, weak coordinator] in
                guard coordinator?.parent.editable == false else { return }
                textView?.resignFirstResponder()
                textView?.isEditable = false
            }
        } else {
            textView.isEditable = editable
        }
        textView.accessibilityLabel = label
        if !textView.isComposing {
            coordinator.render(in: view)
        }
        coordinator.moveFocus(to: view)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: CodeField
        private var wasFocused = false
        private var changing = false
        private var rendering = false
        /// The code as last rendered or typed, before whatever the keyboard does next.
        private var known = ""
        /// The range a person's "." was announced to replace, if that was the last announcement.
        private var typedPeriod: NSRange?

        init(_ parent: CodeField) { self.parent = parent }

        func render(in view: CodeScrollView) {
            rendering = true
            defer { rendering = false }
            let textView = view.textView
            var redrawn = false
            if textView.codeSize != parent.size || textView.lineHeight != parent.lineHeight
                || textView.text != parent.text {
                textView.show(parent.text, size: parent.size, lineHeight: parent.lineHeight)
                redrawn = true
            }
            if textView.colored != parent.tokens { textView.color(parent.tokens) }
            if let selection = parent.selection?.clamped(to: textView.textStorage.length) {
                let wanted = NSRange(location: selection.start, length: selection.end - selection.start)
                if textView.selectedRange != wanted && !changing {
                    textView.selectedRange = wanted
                    redrawn = true
                }
            }
            known = textView.text
            if redrawn { view.contentChanged() }
        }

        func moveFocus(to view: CodeScrollView) {
            let textView = view.textView
            let dismissed = wasFocused && !parent.focused
            let requested = !wasFocused && parent.focused
            wasFocused = parent.focused
            if requested {
                textView.takeFocus { [weak self] in self?.parent.focused }
            } else if dismissed {
                DispatchQueue.main.async { [weak self, weak textView] in
                    guard self?.parent.focused == false, textView?.isFirstResponder == true else { return }
                    textView?.resignFirstResponder()
                }
            }
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            wasFocused = true
            if !parent.focused { parent.focused = true }
            // A tap may leave the cursor where it was, which is not reported as a move; report it once settled.
            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView, textView.isFirstResponder else { return }
                textViewDidChangeSelection(textView)
            }
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            wasFocused = false
            if parent.focused { parent.focused = false }
        }

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            changing = true
            typedPeriod = text == "." ? range : nil
            return true
        }

        func textViewDidChange(_ textView: UITextView) {
            changing = false
            guard let view = textView.superview as? CodeScrollView else { return }
            if !view.textView.isComposing { view.textView.restoreSpace(in: known, unless: typedPeriod) }
            typedPeriod = nil
            known = textView.text
            // Typed text takes a neighbor's color, so the next render colors the code afresh.
            view.textView.colored = nil
            view.contentChanged()
            guard !view.textView.isComposing else { return }
            parent.onEdit(view.textView.text, Self.selection(of: textView), view.textView.pasting)
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard let view = textView.superview as? CodeScrollView, !changing, !rendering else { return }
            view.revealCaret()
            guard !view.textView.isComposing, textView.text == parent.text else { return }
            parent.onSelection(Self.selection(of: textView))
        }

        private static func selection(of view: UITextView) -> TextSelection {
            let range = view.selectedRange
            return TextSelection(start: range.location, end: range.location + range.length)
        }
    }
}

/// A plain-text view for code: no capitals, corrections, replaced quotes or dashes, predictions or rewriting, and
/// lines that are as long as their text.
final class CodeTextView: PlainTextView {
    private(set) var codeSize: CGFloat = 0
    private(set) var lineHeight: CGFloat = 0
    /// The ranges the text is colored with; `nil` once an edit may have changed the colors on screen.
    var colored: [CodeToken]? = []

    static func make() -> CodeTextView {
        let view = makeTextKit2(CodeTextView.self)
        view.autocapitalizationType = .none
        view.autocorrectionType = .no
        view.spellCheckingType = .no
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.smartInsertDeleteType = .no
        view.inlinePredictionType = .no
        view.mathExpressionCompletionType = .no
        view.writingToolsBehavior = .none
        view.allowsEditingTextAttributes = false
        view.adjustsFontForContentSizeCategory = false
        view.backgroundColor = .clear
        view.isScrollEnabled = false
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.textContainer.widthTracksTextView = false
        view.textContainer.size = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        return view
    }

    /// Replaces the code and its look; never called while text is uncommitted.
    func show(_ code: String, size: CGFloat, lineHeight: CGFloat) {
        codeSize = size
        self.lineHeight = lineHeight
        let font = UIFont.monospacedSystemFont(ofSize: size, weight: .regular)
        // Every line is as tall as its number beside it. A baseline offset would make TextKit shorten the lines.
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = lineHeight
        paragraph.maximumLineHeight = lineHeight
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: UIColor(ThemeColors.textPrimary),
            .paragraphStyle: paragraph
        ]
        textStorage.setAttributedString(NSAttributedString(string: code, attributes: attributes))
        typingAttributes = attributes
        colored = []
    }

    /// Changes only the colors, never the text; never called while text is uncommitted.
    func color(_ tokens: [CodeToken]) {
        let length = textStorage.length
        textStorage.beginEditing()
        textStorage.addAttribute(.foregroundColor, value: UIColor(ThemeColors.textPrimary),
                                 range: NSRange(location: 0, length: length))
        for token in tokens where token.end <= length {
            textStorage.addAttribute(.foregroundColor, value: UIColor(token.kind.color),
                                     range: NSRange(location: token.start, length: token.end - token.start))
        }
        textStorage.endEditing()
        colored = tokens
    }

    /// The keyboard's double-space period turns the space before the cursor into a period, whatever the input traits
    /// say, and never announces that as an edit of its own. The space is put back (code-blocks#AC-006), unless a
    /// person typed or pasted a "." over that very space.
    func restoreSpace(in old: String, unless typed: NSRange?) {
        let cursor = selectedRange.location
        let before = old as NSString
        let now = textStorage.string as NSString
        guard selectedRange.length == 0, cursor > 0, cursor <= now.length, now.length == before.length else { return }
        let last = NSRange(location: cursor - 1, length: 1)
        guard typed != last, now.substring(with: last) == ".", before.substring(with: last) == " ",
              before.replacingCharacters(in: last, with: ".") == now as String else { return }
        textStorage.replaceCharacters(in: last, with: " ")
    }

    /// The size of the code with no line wrapped.
    var fittedSize: CGSize {
        let fitted = sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude))
        // An empty block still has its first line.
        return CGSize(width: fitted.width, height: max(fitted.height, lineHeight))
    }
}

extension CodeTokenKind {
    var color: Color {
        switch self {
        case .keyword: ThemeColors.iconGlobe
        case .string: ThemeColors.iconPlane
        case .comment: ThemeColors.textSecondary
        }
    }
}

/// Scrolls one block's code sideways. Its content is never taller than itself, so an up or down drag moves the note.
final class CodeScrollView: UIScrollView {
    let textView = CodeTextView.make()

    /// Room kept beside the cursor when it is scrolled into view.
    private static let caretMargin: CGFloat = 8

    override init(frame: CGRect) {
        super.init(frame: frame)
        showsVerticalScrollIndicator = false
        alwaysBounceVertical = false
        isDirectionalLockEnabled = true
        addSubview(textView)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        addSubview(textView)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let fitted = textView.fittedSize
        let size = CGSize(width: max(fitted.width + Self.caretMargin, bounds.width), height: fitted.height)
        if textView.frame.size != size {
            textView.frame = CGRect(origin: .zero, size: size)
            contentSize = size
        }
    }

    /// UIKit asks this view to show the selection with room far past the cursor, which jumps a long block sideways
    /// under a finger. Only `revealCaret` moves the code, and no further than the cursor needs.
    override func scrollRectToVisible(_ rect: CGRect, animated: Bool) {}

    /// Lays the code out again after it changed, then keeps the cursor in sight.
    func contentChanged() {
        setNeedsLayout()
        invalidateIntrinsicContentSize()
        revealCaret()
    }

    func revealCaret() {
        layoutIfNeeded()
        guard textView.isFirstResponder, bounds.width > 0, let range = textView.selectedTextRange else { return }
        let caret = textView.caretRect(for: range.end)
        guard caret.minX.isFinite else { return }
        super.scrollRectToVisible(caret.insetBy(dx: -Self.caretMargin, dy: 0), animated: false)
        // The note around the block scrolls too, so the line being typed stays above the keyboard.
        var ancestor = superview
        while let view = ancestor, !(view is UIScrollView) { ancestor = view.superview }
        guard let note = ancestor as? UIScrollView else { return }
        let line = textView.convert(caret, to: note)
        note.scrollRectToVisible(CGRect(x: note.contentOffset.x, y: line.minY, width: 1, height: line.height),
                                 animated: false)
    }
}
