import SwiftUI
import Testing
import UIKit
import Vision
@testable import NotesTakingAppiOS

/// The real `CodeField` in a window, two of them with text between, as a note with code holds them. Input methods are
/// driven with the marked-text calls a Pinyin keyboard makes; no installed keyboard is needed.
@Suite(.serialized)
@MainActor
struct CodeFieldTests {
    private let longLine = "val message = \"this line is far wider than the card that holds it, and it is not wrapped\""

    /// code-blocks#AC-006
    @Test func codeKeepsTheTextAsTypedWithNoAutomaticChanges() async throws {
        let note = try await CodeNote(["", ""])
        defer { note.close() }
        let view = note.textView(0)

        #expect(view.autocapitalizationType == .none)
        #expect(view.autocorrectionType == .no)
        #expect(view.spellCheckingType == .no)
        #expect(view.smartQuotesType == .no)
        #expect(view.smartDashesType == .no)
        #expect(view.smartInsertDeleteType == .no)
        #expect(view.inlinePredictionType == .no)
        #expect(view.writingToolsBehavior == .none)

        try await note.focus(0)
        let oneLine = note.scroller(0).bounds.height
        let typed = "if a--b {\n\tprint(\"x\")  \n\n'y'... "
        for character in typed { view.insertText(String(character)) }

        #expect(view.text == typed)
        #expect(note.model.texts[0] == typed)
        try await note.settle()
        #expect(note.scroller(0).bounds.height > oneLine * 3, "The field did not grow with its lines")
    }

    /// code-blocks#AC-006
    @Test func composedInputIsNeitherReportedNorOverwrittenUntilItCommits() async throws {
        let note = try await CodeNote(["// ", ""])
        defer { note.close() }
        let view = note.textView(0)
        try await note.focus(0)
        view.selectedRange = NSRange(location: 3, length: 0)

        for composed in ["n", "ni", "nihao"] {
            view.setMarkedText(composed, selectedRange: NSRange(location: composed.utf16.count, length: 0))
        }
        // A redraw of the note while the word is uncommitted leaves the field alone.
        note.model.size = 15
        try await note.settle()

        #expect(view.markedTextRange != nil)
        #expect(view.text == "// nihao")
        #expect(note.model.texts[0] == "// ")

        view.insertText("你好")
        try await note.settle()

        #expect(view.markedTextRange == nil)
        #expect(view.text == "// 你好")
        #expect(note.model.texts[0] == "// 你好")
        #expect(note.model.selections[0] == .caret(5))
    }

    /// code-blocks#AC-011
    @Test func linesAreNumberedFromOneAndAnEmptyBlockShowsOne() throws {
        #expect(try drawnNumbers("a\nb\nc") == ["1", "2", "3"])
        #expect(try drawnNumbers("") == ["1"])
    }

    /// The numbers as the card draws them, read from the picture: they are hidden from accessibility.
    private func drawnNumbers(_ code: String) throws -> [String] {
        let card = CodeCard(code: code, language: .plaintext, copied: false, showOptions: {},
                            field: { _ in Color.clear.frame(height: 1) })
        let renderer = ImageRenderer(content: card.frame(width: 358))
        // Text recognition needs large glyphs to read a lone digit.
        renderer.scale = 6
        let drawn = try #require(renderer.cgImage)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: drawn).perform([request])
        return (request.results ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }
            .compactMap { $0.topCandidates(1).first?.string }
            // The header names the language; only the numbers are digits.
            .filter { Int($0) != nil }
    }

    /// code-blocks#AC-012
    @Test func aLongLineScrollsSidewaysInsideItsFieldAndKeepsTheCursorInSight() async throws {
        let note = try await CodeNote(["short\n\(longLine)\nlast", "short"])
        defer { note.close() }
        let scroller = note.scroller(0)
        let short = note.scroller(1)
        let oneLine = short.bounds.height

        #expect(oneLine == 20, "A line is not as tall as its number")
        #expect(scroller.bounds.width == HostedScreen.viewport.width - 32)
        #expect(scroller.contentSize.width > scroller.bounds.width * 1.5)
        // Two lines more than a one-line field, at the line height of the numbers beside them.
        #expect(abs(scroller.bounds.height - oneLine - 40) < 1, "A line wrapped or was clipped")
        #expect(scroller.contentSize.height <= scroller.bounds.height + 0.5)
        #expect(short.contentSize.width == short.bounds.width)

        try await note.focus(0)
        let view = note.textView(0)
        view.selectedRange = NSRange(location: ("short\n" + longLine).utf16.count, length: 0)
        #expect(scroller.contentOffset.x > 0)
        #expect(scroller.bounds.contains(view.caretRect(for: try #require(view.selectedTextRange).end)))

        view.setMarkedText("nihaonihaonihao", selectedRange: NSRange(location: 15, length: 0))
        try await note.settle()
        #expect(scroller.bounds.contains(view.caretRect(for: try #require(view.selectedTextRange).end)))

        view.insertText("你好")
        view.selectedRange = NSRange(location: 0, length: 0)
        #expect(scroller.contentOffset.x == 0)
    }

    /// code-blocks#AC-008 code-blocks#AC-017 code-blocks#AC-032 code-blocks#AC-034 code-blocks#AC-035
    @Test func theClipboardCarriesPlainTextAndStaysInItsBlock() async throws {
        let note = try await CodeNote(["one\n  two", "other"])
        defer { note.close() }
        try await note.focus(0)
        let view = note.textView(0)

        view.selectAll(nil)
        view.copy(nil)
        #expect(UIPasteboard.general.string == "one\n  two")
        #expect(!UIPasteboard.general.types.contains { $0.contains("rtf") || $0.contains("html") })

        view.cut(nil)
        try await note.settle()
        #expect(note.model.texts == ["", "other"])

        UIPasteboard.general.setItems([["public.html": "<b>bold</b>", "public.utf8-plain-text": "a\n\tb"]])
        view.paste(nil)
        try await note.settle()
        #expect(note.model.texts == ["a\n\tb", "other"])
    }

    /// code-blocks#AC-006: a space the keyboard turns into a period, with no edit announced, is put back.
    @Test func theKeyboardsPeriodShortcutIsUndone() async throws {
        let note = try await CodeNote(["a", "other"])
        defer { note.close() }
        try await note.focus(0)
        let view = note.textView(0)
        view.selectedRange = NSRange(location: 1, length: 0)
        view.insertText(" ")
        try await note.settle()
        let space = NSRange(location: 1, length: 1)

        // As the keyboard does it: the second space is announced, then the first one is rewritten.
        _ = view.delegate?.textView?(view, shouldChangeTextIn: NSRange(location: 2, length: 0), replacementText: " ")
        view.textStorage.replaceCharacters(in: space, with: ".")
        view.delegate?.textViewDidChange?(view)

        #expect(view.text == "a ")
        #expect(note.model.texts[0] == "a ")

        // A period typed over that space is kept.
        _ = view.delegate?.textView?(view, shouldChangeTextIn: space, replacementText: ".")
        view.textStorage.replaceCharacters(in: space, with: ".")
        view.delegate?.textViewDidChange?(view)
        #expect(view.text == "a.")
    }

    /// code-blocks#AC-015
    /// The focus moves with the cursor. That the software keyboard stays open is proved by the UI test
    /// `testDraggingAndTappingInAndAroundACodeCard`: this suite shares the process with other windowed suites, which
    /// make their own windows key and so move the keyboard under it.
    @Test func theCursorMovesBetweenFields() async throws {
        let note = try await CodeNote(["one", "two"])
        defer { note.close() }
        try await note.focus(0)

        note.model.focused = 1
        try await note.settle()

        #expect(note.textView(1).isFirstResponder)
        #expect(note.model.focused == 1)

        // A tap gives the other field first responder directly.
        note.textView(0).becomeFirstResponder()
        try await note.settle()

        #expect(note.model.focused == 0)

        note.model.focused = nil
        try await note.settle()
        #expect(!note.textView(0).isFirstResponder)
    }

    /// code-blocks#AC-019, AC-020
    /// The keyboard staying open through these edits is proved by the UI tests
    /// `testBackspaceAtTheStartOfACodeBlockChangesNothing` and
    /// `testBackspaceOnABlankLineAfterACodeBlockRemovesOnlyThatLine`.
    @Test func backspaceAtAFieldStartChangesNoCodeAndMovesTheCursor() async throws {
        let note = try await CodeNote(["one", "two"])
        defer { note.close() }
        try await note.focus(1)
        note.textView(1).selectedRange = NSRange(location: 0, length: 0)

        note.textView(1).deleteBackward()
        try await note.settle()

        #expect(note.model.backspaces == [1])
        #expect(note.model.texts == ["one", "two"])
        #expect(note.textView(1).isFirstResponder)

        // What a Backspace on a blank line after a block does: the cursor goes to the end of the code above.
        note.model.onBackspace = { model, _ in
            model.selections[0] = .caret(3)
            model.focused = 0
        }
        note.textView(1).deleteBackward()
        try await note.settle()

        #expect(note.textView(0).isFirstResponder)
        #expect(note.textView(0).selectedRange == NSRange(location: 3, length: 0))
        #expect(note.model.texts == ["one", "two"])
    }
}

@MainActor @Observable
private final class CodeNoteModel {
    var texts: [String]
    var selections: [NotesTakingAppiOS.TextSelection]
    var focused: Int?
    var size: CGFloat = 13
    var backspaces: [Int] = []
    var onBackspace: (CodeNoteModel, Int) -> Void = { _, _ in }

    init(_ texts: [String]) {
        self.texts = texts
        selections = texts.map { _ in .caret(0) }
    }
}

private struct CodeNoteView: View {
    @Bindable var model: CodeNoteModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(model.texts.indices, id: \.self) { index in
                    CodeField(
                        text: model.texts[index], selection: model.selections[index], editable: true,
                        size: model.size, lineHeight: 20,
                        focused: Binding(
                            get: { model.focused == index },
                            set: { focused in
                                if focused { model.focused = index } else if model.focused == index {
                                    model.focused = nil
                                }
                            }
                        ),
                        onEdit: { text, selection, _ in
                            model.texts[index] = text
                            model.selections[index] = selection
                        },
                        onSelection: { model.selections[index] = $0 },
                        onBackspaceAtStart: {
                            model.backspaces.append(index)
                            model.onBackspace(model, index)
                        }
                    )
                    Text(verbatim: "Body line")
                }
            }
            .padding(16)
        }
    }
}

@MainActor
private final class CodeNote {
    let model: CodeNoteModel
    private let window: UIWindow

    init(_ texts: [String]) async throws {
        model = CodeNoteModel(texts)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        window = UIWindow(windowScene: try #require(scenes.first, "The test host has no window scene"))
        window.frame = CGRect(origin: .zero, size: HostedScreen.viewport)
        window.rootViewController = UIHostingController(rootView: CodeNoteView(model: model))
        window.makeKeyAndVisible()
        try await settle()
    }

    func close() {
        window.endEditing(true)
        window.isHidden = true
        window.rootViewController = nil
    }

    func scroller(_ index: Int) -> CodeScrollView { scrollers(in: window)[index] }

    func textView(_ index: Int) -> CodeTextView { scroller(index).textView }

    func settle() async throws {
        try await Task.sleep(for: .milliseconds(300))
        window.layoutIfNeeded()
    }

    func focus(_ index: Int) async throws {
        model.focused = index
        try await settle()
        try #require(textView(index).isFirstResponder, "The field did not take the cursor")
    }

    private func scrollers(in view: UIView) -> [CodeScrollView] {
        (view as? CodeScrollView).map { [$0] } ?? view.subviews.flatMap(scrollers)
    }
}
