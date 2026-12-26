import SwiftUI
import UIKit

/// The note body field: a `UITextView` that draws the model's marks. The model owns the text and marks; the view
/// reports each committed edit and selection, draws only the ranges that changed, and touches neither the text nor
/// its attributes while an input method or dictation holds uncommitted text.
struct FormattedTextView: UIViewRepresentable {
    let body: StyledText
    let selection: TextSelection
    /// The marks new typing at the cursor would take.
    let typingMarks: MarkSet
    let replaceToken: Int
    let editable: Bool
    let size: CGFloat
    let lineSpacing: CGFloat
    let formulaRenderRevision: Int
    let formulaModelForSource: (String) -> AnyObject?
    @Binding var focused: Bool
    let onEdit: (String, TextSelection, Bool) -> Void
    let onSelection: (TextSelection) -> Void
    let onFormulaTap: (Int) -> Void
    let canUndo: Bool
    let canRedo: Bool
    let onUndo: () -> Void
    let onRedo: () -> Void
    /// Set when a tap on a link opens its note; otherwise a tap only places the cursor.
    var onLinkTap: ((String) -> Void)?
    /// Ticks or unticks the item whose line starts at the offset; `nil` when checkboxes cannot be changed.
    var onTick: ((Int) -> Void)?
    /// Opens or closes the toggle whose line starts at the offset.
    var onToggle: (Int) -> Void = { _ in }
    /// Backspace before the first character; `true` when it ended an item.
    var onBackspaceAtStart: () -> Bool = { false }
    /// Forward Delete after the last character; `true` when it did something in place of the field.
    var onDeleteForwardAtEnd: () -> Bool = { false }
    /// False for a field of a note with code whose cursor is elsewhere; it then keeps its own.
    var holdsSelection = true
    /// The field is as tall as its text and takes the cursor when `focused` turns true, as one of several does.
    var isPart = false

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> EditorBodyView {
        let view = PlainTextView.makeTextKit2()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.keyboardDismissMode = .interactive
        view.alwaysBounceVertical = !isPart
        view.isScrollEnabled = !isPart
        view.allowsEditingTextAttributes = false
        view.adjustsFontForContentSizeCategory = false
        view.accessibilityIdentifier = "editor_body"
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped))
        tap.cancelsTouchesInView = false
        tap.delegate = context.coordinator
        view.addGestureRecognizer(tap)
        let container = EditorBodyView(textView: view)
        container.shownBody = { [weak view, weak coordinator = context.coordinator] in
            guard let view, let coordinator else { return .empty }
            return coordinator.shownBody(in: view)
        }
        return container
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: EditorBodyView, context: Context) -> CGSize? {
        let width = proposal.width ?? 100
        guard isPart else { return CGSize(width: width, height: proposal.height ?? 44) }
        let fitted = uiView.textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: max(fitted.height, size + lineSpacing))
    }

    func updateUIView(_ container: EditorBodyView, context: Context) {
        let view = container.textView
        let coordinator = context.coordinator
        coordinator.parent = self
        container.ticksEnabled = onTick != nil
        container.bodySize = size
        container.lineSpacing = lineSpacing
        container.onTick = { [weak coordinator] in coordinator?.parent.onTick?($0) }
        container.onToggle = { [weak coordinator] in coordinator?.parent.onToggle($0) }
        view.onBackspaceAtStart = onBackspaceAtStart
        view.onDeleteForwardAtEnd = onDeleteForwardAtEnd
        view.history.undoAvailable = canUndo
        view.history.redoAvailable = canRedo
        view.history.undoAction = onUndo
        view.history.redoAction = onRedo
        view.isEditable = editable
        // In a note with code the text of a read-only note can still be selected, as its code can.
        view.isSelectable = editable || isPart
        guard !view.isComposing else { return }
        coordinator.render(in: view)
        container.setNeedsLayout()
        view.exposeLinks(body.links, open: onLinkTap)
        // UIKit handles taps and focus transfers. Only an explicit dismissal needs a bridge from SwiftUI.
        let shouldDismiss = coordinator.wasFocused && !focused
        if !coordinator.wasFocused && focused { view.takeFocus { [weak coordinator] in coordinator?.parent.focused } }
        coordinator.wasFocused = focused
        guard shouldDismiss else { return }
        DispatchQueue.main.async { [weak view, weak coordinator] in
            guard let view, let coordinator, !coordinator.parent.focused, view.isFirstResponder else { return }
            view.resignFirstResponder()
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
        var parent: FormattedTextView
        var wasFocused = false
        /// What the view shows, so the next render knows which ranges to redraw.
        private var rendered = StyledText.empty
        private var renderedToken = -1
        private var renderedFormulaRevision = -1
        private var changing = false
        private var rendering = false

        init(_ parent: FormattedTextView) { self.parent = parent }

        private var style: MarkStyle {
            MarkStyle(size: parent.size, lineSpacing: parent.lineSpacing,
                      onFormulaTap: parent.editable ? parent.onFormulaTap : nil,
                      formulaModelForSource: parent.formulaModelForSource)
        }

        func render(in view: PlainTextView) {
            let body = parent.body
            rendering = true
            defer { rendering = false }
            let storage = view.textStorage
            if renderedToken != parent.replaceToken || renderedFormulaRevision != parent.formulaRenderRevision ||
                view.text != body.text || rendered.formulas != body.formulas ||
                rendered.hiddenLines != body.hiddenLines {
                storage.setAttributedString(style.attributedString(body))
                if parent.holdsSelection { view.selectedRange = Self.range(parent.selection, length: body.length) }
            } else if rendered != body {
                let ranges = body.changedRanges(from: rendered)
                if !ranges.isEmpty {
                    storage.beginEditing()
                    for range in ranges { style.apply(body, in: range, to: storage) }
                    storage.endEditing()
                }
            }
            if !body.blocks.isEmpty || !rendered.blocks.isEmpty {
                style.applyLines(body, to: storage)
                style.hide(body, in: storage)
            }
            // Room above a typed first line; between lines the paragraph spacing leaves it.
            let top = body.blocks.first?.start == 0 ? style.padding(for: body.blocks.first?.type) : 0
            if view.textContainerInset.top != top { view.textContainerInset.top = top }
            rendered = body
            renderedToken = parent.replaceToken
            renderedFormulaRevision = parent.formulaRenderRevision
            let wanted = Self.range(parent.selection, length: body.length)
            if parent.holdsSelection && view.selectedRange != wanted && !changing { view.selectedRange = wanted }
            view.typingAttributes = style.typingAttributes(parent.typingMarks, in: body, at: wanted.location)
        }

        /// The note's text and items as the view has them, with any word the input method still holds.
        func shownBody(in view: PlainTextView) -> StyledText {
            let body = parent.body
            guard !body.blocks.isEmpty, view.text != body.text else { return body }
            return body.applyingEdit(newText: view.text, oldSelection: parent.selection,
                                     newSelection: Self.selection(of: view), typingOverride: nil).text
        }

        private static func range(_ selection: TextSelection, length: Int) -> NSRange {
            let clamped = selection.clamped(to: length)
            return NSRange(location: clamped.start, length: clamped.end - clamped.start)
        }

        private static func selection(of view: UITextView) -> TextSelection {
            let range = view.selectedRange
            return TextSelection(start: range.location, end: range.location + range.length)
        }

        @objc func tapped(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view as? PlainTextView,
                  let hit = Self.link(at: gesture.location(in: view), in: view, body: parent.body) else { return }
            if let open = parent.onLinkTap {
                open(hit.link.targetId)
            } else {
                Self.placeCaret(in: view, at: hit)
            }
        }

        /// UIKit puts a tapped caret at an end of the word, so a tap on a label moves it inside, where the link's
        /// actions are offered. A selection made by the same taps is left alone.
        private static func placeCaret(in view: UITextView, at hit: LinkHit) {
            let inside = hit.link.end - hit.link.start > 1
                ? min(max(hit.caret, hit.link.start + 1), hit.link.end - 1) : hit.link.start
            DispatchQueue.main.async { [weak view] in
                guard let view, view.selectedRange.length == 0, inside <= view.textStorage.length else { return }
                view.selectedRange = NSRange(location: inside, length: 0)
            }
        }

        /// The link drawn under a point, found by the boxes of the characters beside it.
        static func link(at point: CGPoint, in view: UITextView, body: StyledText) -> LinkHit? {
            guard let position = view.closestPosition(to: point) else { return nil }
            let nearest = view.offset(from: view.beginningOfDocument, to: position)
            for index in [nearest - 1, nearest] where index >= 0 && index < body.length {
                guard let start = view.position(from: view.beginningOfDocument, offset: index),
                      let end = view.position(from: start, offset: 1),
                      let range = view.textRange(from: start, to: end),
                      view.firstRect(for: range).contains(point) else { continue }
                return body.link(on: index).map { LinkHit(link: $0, caret: nearest) }
            }
            return nil
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        func textViewDidBeginEditing(_ textView: UITextView) {
            parent.focused = true
            guard parent.isPart else { return }
            // A tap may leave the cursor where it was, which is not reported as a move; report it once settled.
            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView, textView.isFirstResponder else { return }
                textViewDidChangeSelection(textView)
            }
        }

        func textViewDidEndEditing(_ textView: UITextView) { parent.focused = false }

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            changing = true
            return true
        }

        /// A committed edit is reported with its selection; uncommitted input-method text is not.
        func textViewDidChange(_ textView: UITextView) {
            changing = false
            guard let view = textView as? PlainTextView, !view.isComposing else { return }
            parent.onEdit(view.text, Self.selection(of: view), view.pasting)
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard let view = textView as? PlainTextView, !changing, !rendering, !view.isComposing else { return }
            // An input method commits its text and moves the cursor before `textViewDidChange` reports the edit; that
            // move is part of the edit, not a cursor move that would drop the typing marks.
            guard view.text == parent.body.text else { return }
            var selection = Self.selection(of: view)
            // The cursor steps over hidden lines rather than into them.
            if selection.isCollapsed, let hidden = parent.body.hiddenLines.first(where: { $0.holds(selection.start) }) {
                let forward = parent.selection == .caret(hidden.start) && hidden.end < parent.body.length
                selection = .caret(forward ? hidden.end + 1 : hidden.start)
                view.selectedRange = Self.range(selection, length: parent.body.length)
            }
            parent.onSelection(selection)
        }
    }
}

/// Copy, cut and paste carry plain text only, so marks never travel through the pasteboard.
class PlainTextView: UITextView {
    let history = EditorUndoManager()
    private var retainedContentStorage: NSTextContentStorage?

    /// `type` lets a subclass, such as the code field's view, be built on the same text system.
    static func makeTextKit2<View: PlainTextView>(_ type: View.Type = PlainTextView.self) -> View {
        let storage = NSTextContentStorage()
        let layout = NSTextLayoutManager()
        storage.addTextLayoutManager(layout)
        let container = NSTextContainer()
        layout.textContainer = container
        let view = type.init(frame: .zero, textContainer: container)
        view.retainedContentStorage = storage
        return view
    }
    private(set) var pasting = false

    required override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    var onBackspaceAtStart: () -> Bool = { false }
    var onDeleteForwardAtEnd: () -> Bool = { false }
    var onLayout: (() -> Void)?

    /// Called on scrolling too.
    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }

    override func deleteBackward() {
        if isEditable, markedTextRange == nil, selectedRange == NSRange(location: 0, length: 0), onBackspaceAtStart() {
            return
        }
        super.deleteBackward()
    }

    /// A hardware keyboard's forward Delete has no edit to make at the end of the text.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let forward = presses.contains { $0.key?.keyCode == .keyboardDeleteForward }
        if forward && deleteForwardAtEnd() { return }
        super.pressesBegan(presses, with: event)
    }

    /// `true` when the cursor was after the last character and the body changed in place of the field.
    func deleteForwardAtEnd() -> Bool {
        isEditable && markedTextRange == nil
            && selectedRange == NSRange(location: textStorage.length, length: 0) && onDeleteForwardAtEnd()
    }

    /// What a screen reader is offered in place of the view, in a note that cannot be changed and has links.
    private var linkElements: [UIAccessibilityElement] = []

    /// A tap on a link is a raw gesture, which a screen reader cannot find. With `open` set, the text and each link
    /// are offered as elements of their own.
    func exposeLinks(_ links: [LinkSpan], open: ((String) -> Void)?) {
        guard let open, !links.isEmpty else {
            linkElements = []
            return
        }
        let body = TextAccessibilityElement(in: self) { view in view.bounds }
        body.accessibilityValue = text
        body.accessibilityTraits = [.staticText, .notEnabled]
        body.accessibilityIdentifier = "editor_body_text"
        linkElements = [body] + links.map { link in
            let range = NSRange(location: link.start, length: link.end - link.start)
            let element = TextAccessibilityElement(in: self) { view in view.rect(of: range) }
            element.accessibilityLabel = (text as NSString).substring(with: range)
            element.accessibilityTraits = .link
            element.activate = { open(link.targetId) }
            return element
        }
    }

    /// The box around the characters of `range`.
    private func rect(of range: NSRange) -> CGRect {
        (range.location..<NSMaxRange(range)).reduce(CGRect.null) { box, offset in
            guard let start = position(from: beginningOfDocument, offset: offset),
                  let end = position(from: start, offset: 1),
                  let character = textRange(from: start, to: end) else { return box }
            return box.union(firstRect(for: character))
        }
    }

    override var isAccessibilityElement: Bool {
        get { linkElements.isEmpty && super.isAccessibilityElement }
        set { super.isAccessibilityElement = newValue }
    }

    override var accessibilityElements: [Any]? {
        get { linkElements.isEmpty ? super.accessibilityElements : linkElements }
        set { super.accessibilityElements = newValue }
    }

    override var undoManager: UndoManager? { history }

    /// An input method or dictation holds text that is not yet part of the note.
    var isComposing: Bool {
        markedTextRange != nil || textInputMode?.primaryLanguage == "dictation"
    }

    /// A read-only body reads as disabled to assistive technology, as the earlier text editor did.
    override var accessibilityTraits: UIAccessibilityTraits {
        get {
            var traits = super.accessibilityTraits
            if !isEditable { traits.insert(.notEnabled) }
            return traits
        }
        set { super.accessibilityTraits = newValue }
    }

    override func copy(_ sender: Any?) {
        guard let range = selectedTextRange, !range.isEmpty, let selected = text(in: range) else { return }
        UIPasteboard.general.string = selected
    }

    override func cut(_ sender: Any?) {
        guard let range = selectedTextRange, !range.isEmpty, let selected = text(in: range) else { return }
        UIPasteboard.general.string = selected
        deleteBackward()
    }

    override func paste(_ sender: Any?) {
        guard let pasted = UIPasteboard.general.string, !pasted.isEmpty else { return }
        pasting = true
        defer { pasting = false }
        insertText(pasted)
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)) { return isEditable && UIPasteboard.general.hasStrings }
        return super.canPerformAction(action, withSender: sender)
    }
}

extension UITextView {
    /// Takes the cursor at once, so the field losing it never closes the keyboard in between. A view not yet in a
    /// window takes it on the next turn, if it is still wanted.
    func takeFocus(while wanted: @escaping () -> Bool?) {
        guard !isFirstResponder else { return }
        if window != nil {
            becomeFirstResponder()
        } else {
            DispatchQueue.main.async { [weak self] in
                if wanted() == true { self?.becomeFirstResponder() }
            }
        }
    }
}

/// Part of a text view as a screen reader sees it. Its frame is read when asked, so it follows scrolling and layout.
private final class TextAccessibilityElement: UIAccessibilityElement {
    var activate: (() -> Void)?
    private weak var view: PlainTextView?
    private let area: (PlainTextView) -> CGRect

    init(in view: PlainTextView, area: @escaping (PlainTextView) -> CGRect) {
        self.view = view
        self.area = area
        super.init(accessibilityContainer: view)
    }

    override var accessibilityFrame: CGRect {
        get { view.map { UIAccessibility.convertToScreenCoordinates(area($0), in: $0) } ?? .zero }
        set {}
    }

    override func accessibilityActivate() -> Bool {
        guard let activate else { return false }
        activate()
        return true
    }
}

/// A link under a tapped point.
struct LinkHit {
    let link: LinkSpan
    /// The caret position nearest the tapped point.
    let caret: Int
}
