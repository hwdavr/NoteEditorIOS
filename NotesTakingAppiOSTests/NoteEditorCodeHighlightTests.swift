import SwiftUI
import Testing
import UIKit
@testable import NotesTakingAppiOS

/// Choosing a block's language and coloring its code: the state the editor keeps and what the code field draws.
@MainActor
struct NoteEditorCodeHighlightTests {
    private let identity = SessionIdentity(subject: "fixture|code-highlighting", generation: UUID())

    private func content(language: String?, code: String = "xy") -> String {
        let named = language.map { #""language":"\#($0)","# } ?? ""
        return #"{"version":1,"blocks":[{"id":"p1","type":"paragraph","children":[{"text":"ab","marks":[]}],"#
            + #""checked":false},{"id":"c1","type":"code","#
            + named + #""children":[{"text":"\#(code)","marks":[]}],"checked":false}]}"#
    }

    /// Colors the first two units as a keyword whenever a language is chosen.
    private let keywordFirst = FakeCodeHighlighter { code, language in
        language == .plaintext || code.utf16.count < 2 ? [] : [CodeToken(start: 0, end: 2, kind: .keyword)]
    }

    private func makeModel(
        language: String? = "kotlin", access: EditorInitialNote.Access = .editable,
        highlighter: FakeCodeHighlighter? = nil
    ) async throws -> EditorViewModel {
        let content = content(language: language)
        let document = try #require(NoteDocument(content: content))
        let note = EditorInitialNote(
            id: "note-1", title: "Plan", body: document.text, access: access, isNew: false, isFavorite: false,
            version: 1, content: content, bodyCodes: document.styledText.codes
        )
        let model = EditorViewModel(
            note: note, drafts: EditorDraftUseCase(repository: NECovDraftRepository(), identity: identity),
            formulaService: NativeFormulaService(), highlighter: highlighter ?? keywordFirst,
            diagrams: .fake(), onBack: {}
        )
        await model.load()
        return model
    }

    private func settle(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<500 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    /// code-blocks#AC-045 code-blocks#AC-042
    @Test func aBlockWithALanguageIsColoredWhenItIsShown() async throws {
        let model = try await makeModel()

        #expect(await settle { model.codeTokens("c1", over: "xy") == [CodeToken(start: 0, end: 2, kind: .keyword)] })
    }

    /// code-blocks#AC-002 code-blocks#AC-041
    @Test func choosingALanguageStoresItColorsTheCodeAndCanBeUndone() async throws {
        let model = try await makeModel(language: nil)
        model.showCodeLanguages("c1")
        #expect(model.state.languageSheet == "c1")

        model.chooseLanguage(.swift, for: "c1")

        #expect(model.state.languageSheet == nil)
        #expect(model.state.body.code(id: "c1")?.language == "swift")
        #expect(model.state.body.text == "ab\nxy")
        #expect(await settle { !model.codeTokens("c1", over: "xy").isEmpty })
        model.undo()
        #expect(model.state.body.code(id: "c1")?.language == nil)
        #expect(await settle { model.codeTokens("c1", over: "xy").isEmpty })
    }

    /// code-blocks#FR-003 code-blocks#AC-003
    @Test func anUnknownLanguageShowsAsPlainTextAndIsKeptUntilAnotherIsChosen() async throws {
        let model = try await makeModel(language: "cobol")
        let block = try #require(model.state.body.code(id: "c1"))

        #expect(CodeLanguage(stored: block.language) == .plaintext)
        model.partChanged("c1", text: "xyz", selection: .caret(3))
        #expect(model.state.body.code(id: "c1")?.language == "cobol")
        model.showCodeLanguages("c1")
        model.dismissCodeLanguages()
        #expect(model.state.body.code(id: "c1")?.language == "cobol")
    }

    /// code-blocks#AC-046
    @Test func choosingTheStoredLanguageChangesNothing() async throws {
        let model = try await makeModel()

        model.chooseLanguage(.kotlin, for: "c1")

        #expect(!model.canUndo)
    }

    /// code-blocks#AC-041
    @Test func aNoteThatCannotBeChangedOffersNoLanguages() async throws {
        let model = try await makeModel(access: .readOnly)

        model.showCodeLanguages("c1")
        model.chooseLanguage(.swift, for: "c1")

        #expect(model.state.languageSheet == nil)
        #expect(model.state.body.code(id: "c1")?.language == "kotlin")
    }

    /// code-blocks#AC-044
    @Test func codeThatCannotBeColoredStaysPlainAndEditable() async throws {
        let model = try await makeModel(highlighter: FakeCodeHighlighter { _, _ in nil })

        #expect(await settle { model.state.highlights["c1"] != nil })
        model.partChanged("c1", text: "xyz", selection: .caret(3))

        #expect(model.codeTokens("c1", over: "xyz").isEmpty)
        #expect(model.state.body.text == "ab\nxyz")
    }

    /// code-blocks#AC-043
    @Test func colorsFollowAnEditUntilNewOnesArrive() {
        let highlight = CodeHighlight(code: "val a //x", language: .kotlin, tokens: [
            CodeToken(start: 0, end: 3, kind: .keyword), CodeToken(start: 6, end: 9, kind: .comment)
        ])

        #expect(highlight.tokens(for: "val ab //x") == [
            CodeToken(start: 0, end: 3, kind: .keyword), CodeToken(start: 7, end: 10, kind: .comment)
        ])
        #expect(highlight.tokens(for: "vl a //x") == [CodeToken(start: 5, end: 8, kind: .comment)])
    }

    /// code-blocks#AC-044
    @Test func rangesThatDoNotFitTheCodeAreRefused() {
        #expect(JavaScriptCodeHighlighter.tokens(from: #"[[0,3,"keyword"]]"#, length: 3)
            == [CodeToken(start: 0, end: 3, kind: .keyword)])
        for output in ["null", "{", #"[[0,4,"keyword"]]"#, #"[[2,2,"string"]]"#, #"[[0,1,"other"]]"#] {
            #expect(JavaScriptCodeHighlighter.tokens(from: output, length: 3) == nil, "\(output) was accepted")
        }
    }

    /// code-blocks#AC-002 code-blocks#AC-041 code-blocks#AC-043
    /// What the field draws: each colored range has its kind's color and the rest the text color.
    @Test func theCodeFieldDrawsKeywordsStringsAndCommentsInTheirColors() async throws {
        let tokens = [
            CodeToken(start: 0, end: 3, kind: .keyword), CodeToken(start: 8, end: 11, kind: .string),
            CodeToken(start: 12, end: 16, kind: .comment)
        ]
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = UIWindow(windowScene: try #require(scenes.first, "The test host has no window scene"))
        window.frame = CGRect(origin: .zero, size: HostedScreen.viewport)
        window.rootViewController = UIHostingController(rootView: CodeField(
            text: #"val a = "b" // c"#, selection: nil, editable: false, size: 13, lineHeight: 20,
            focused: .constant(false), onEdit: { _, _, _ in }, onSelection: { _ in }, tokens: tokens
        ))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        window.layoutIfNeeded()

        #expect(await settle { codeView(in: window) != nil })
        let storage = try #require(codeView(in: window)).textStorage
        func color(_ offset: Int) -> UIColor? {
            storage.attribute(.foregroundColor, at: offset, effectiveRange: nil) as? UIColor
        }

        #expect(color(0) == UIColor(ThemeColors.iconGlobe))
        #expect(color(4) == UIColor(ThemeColors.textPrimary))
        #expect(color(8) == UIColor(ThemeColors.iconPlane))
        #expect(color(12) == UIColor(ThemeColors.textSecondary))
    }

    private func codeView(in view: UIView) -> CodeTextView? {
        if let code = view as? CodeTextView { return code }
        return view.subviews.lazy.compactMap { codeView(in: $0) }.first
    }
}
