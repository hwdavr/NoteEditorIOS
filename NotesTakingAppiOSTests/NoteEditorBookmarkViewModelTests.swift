import Foundation
import SwiftUI
import Testing
@testable import NotesTakingAppiOS

/// The editor's state around bookmarks: adding, the card's actions, editing around a card and opening it.
@MainActor
struct NoteEditorBookmarkViewModelTests {
    private let identity = SessionIdentity(subject: "fixture|web-bookmarks", generation: UUID())
    private static let bookmark = #"{"id":"b1","type":"web_bookmark","url":"https://example.com/guide","#
        + #""description":"A short guide","children":[{"text":"Guide"}],"checked":false}"#

    private func line(_ id: String, _ text: String, type: String = "paragraph", extra: String = "") -> String {
        #"{"id":"\#(id)","type":"\#(type)","children":[{"text":"\#(text)","marks":[]}],"checked":false\#(extra)}"#
    }

    private func makeModel(
        _ blocks: [String], access: EditorInitialNote.Access = .editable,
        drafts: NECovDraftRepository = NECovDraftRepository()
    ) async throws -> EditorViewModel {
        let content = #"{"version":1,"blocks":[\#(blocks.joined(separator: ","))]}"#
        let body = try #require(NoteDocument(content: content)).styledText
        let note = EditorInitialNote(
            id: "note-1", title: "Plan", body: body.text, access: access, isNew: false, isFavorite: false,
            version: 1, content: content, bodyBlocks: body.blocks, bodyCodes: body.codes
        )
        let model = EditorViewModel(note: note, drafts: EditorDraftUseCase(repository: drafts, identity: identity),
                                    formulaService: NativeFormulaService(),
                                    highlighter: FakeCodeHighlighter(), diagrams: .fake(), onBack: {})
        await model.load()
        return model
    }

    private func add(_ address: String, to model: EditorViewModel, focused: Bool) {
        model.holdBodyFocus(focused)
        model.addBookmark()
        model.setBookmarkDraft(address)
        model.saveBookmark()
    }

    private func addresses(_ model: EditorViewModel) -> [String] {
        model.state.body.codes.filter { $0.bookmark != nil }.map(model.state.body.codeText)
    }

    /// TC-US-1-02. web-bookmarks#AC-005 web-bookmarks#AC-009
    @Test func addPutsOneCardAfterTheFocusedLineAndUndoTakesItAway() async throws {
        let model = try await makeModel([line("p1", "one"), line("p2", "two")])
        model.selectionChanged(.caret(1))

        add("  https://example.com ", to: model, focused: true)

        #expect(model.state.body.text == "one\nhttps://example.com\ntwo")
        #expect(model.state.selection == .caret(1))
        let details = model.state.body.codes.first?.bookmark
        #expect(details?.title == "example.com" && details?.description?.isEmpty == true)
        model.undo()
        #expect(model.state.body.text == "one\ntwo" && model.state.body.codes.isEmpty)
        model.redo()
        #expect(addresses(model) == ["https://example.com"])
    }

    /// TC-US-1-02. web-bookmarks#AC-005 web-bookmarks#AC-006
    @Test func aBlankLineIsKeptAndWithoutFocusTheCardGoesLast() async throws {
        let blank = try await makeModel([line("p1", ""), line("p2", "two")])
        blank.selectionChanged(.caret(0))
        add("https://a.example", to: blank, focused: true)
        #expect(blank.state.body.text == "\nhttps://a.example\ntwo")

        let unfocused = try await makeModel([line("p1", "one"), line("p2", "two")])
        unfocused.selectionChanged(.caret(1))
        add("https://a.example", to: unfocused, focused: false)
        #expect(unfocused.state.body.text == "one\ntwo\nhttps://a.example")
    }

    /// web-bookmarks#AC-005
    @Test func aClosedToggleOpensBeforeTheCardFollowsIt() async throws {
        let model = try await makeModel([
            line("t1", "More", type: "toggle", extra: #","expanded":false"#), line("p1", "hidden")
        ])
        model.selectionChanged(.caret(2))

        add("https://a.example", to: model, focused: true)

        #expect(model.state.body.blocks.first?.isOpen == true)
        #expect(model.state.body.text == "More\nhttps://a.example\nhidden")
    }

    /// TC-US-1-02. web-bookmarks#AC-007 web-bookmarks#AC-020
    @Test func savingAnUnchangedAddressKeepsTheDetailsAndMakesNoStep() async throws {
        let model = try await makeModel([line("p1", "one"), Self.bookmark])

        model.editBookmark("b1")
        #expect(model.addressSession?.draft == "https://example.com/guide")
        model.saveBookmark()
        #expect(!model.canUndo)
        #expect(model.state.body.codes.first?.bookmark?.title == "Guide")

        model.editBookmark("b1")
        model.setBookmarkDraft("http://example.org")
        model.saveBookmark()
        #expect(model.state.body.codes.first?.id == "b1")
        #expect(addresses(model) == ["http://example.org"])
        #expect(model.state.body.codes.first?.bookmark?.title == "example.org")
        model.undo()
        #expect(addresses(model) == ["https://example.com/guide"])
        #expect(model.state.body.codes.first?.bookmark?.title == "Guide")
    }

    /// TC-US-1-02. web-bookmarks#AC-012 web-bookmarks#AC-020
    @Test func deleteAsksFirstAndIsOneStep() async throws {
        let model = try await makeModel([line("p1", "one"), Self.bookmark, line("p2", "two")])

        model.showBookmarkActions("b1")
        #expect(model.state.bookmarkPrompt == .actions("b1"))
        model.requestDeleteBookmark("b1")
        model.dismissBookmarkPrompt()
        #expect(addresses(model) == ["https://example.com/guide"] && !model.canUndo)

        model.requestDeleteBookmark("b1")
        model.confirmDeleteBookmark()
        #expect(model.state.body.text == "one\ntwo" && model.editable)
        model.undo()
        #expect(model.state.body.text == "one\nhttps://example.com/guide\ntwo")
        #expect(model.state.body.codes.map(\.id) == ["b1"])
    }

    /// TC-US-1-02. web-bookmarks#AC-026
    @Test func editingAroundACardNeverRemovesOrJoinsIt() async throws {
        let model = try await makeModel([line("p1", "one"), Self.bookmark, line("p2", "")])

        model.partSelectionChanged("b1", .caret(0))
        #expect(!model.deleteForwardAtPartEnd("text:head"))
        model.partSelectionChanged("text:b1", .caret(0))
        #expect(model.backspaceAtPartStart("text:b1"))
        #expect(model.state.body.text == "one\nhttps://example.com/guide")
        #expect(model.state.selection == .caret(3))
        model.partChanged("text:head", text: "one!", selection: .caret(4))
        #expect(model.state.body.text == "one!\nhttps://example.com/guide")
        #expect(model.state.body.codes.map(\.id) == ["b1"])
    }

    /// web-bookmarks#AC-026
    @Test func aCursorLeftAtACardMovesToTextAndKeepsAddUsable() async throws {
        let model = try await makeModel([Self.bookmark])
        #expect(model.addEnabled)
        #expect(!model.textToolsEnabled)
        add("https://a.example", to: model, focused: false)
        #expect(addresses(model) == ["https://example.com/guide", "https://a.example"])
    }

    /// TC-US-1-02. web-bookmarks#AC-008 web-bookmarks#AC-018
    @Test func anUnfinishedAddressStaysOutOfTheNoteAndIsDiscardedOnCancel() async throws {
        let drafts = NECovDraftRepository()
        let model = try await makeModel([line("p1", "one")], drafts: drafts)
        model.addBookmark()
        model.setBookmarkDraft("ftp://nope")
        #expect(model.addressSession?.showsError == true)
        model.saveBookmark()
        #expect(model.addressSession?.draft == "ftp://nope")
        await model.flush()
        #expect(await drafts.persistCount == 0)

        model.cancelBookmark()
        #expect(model.addressSession == nil)
        model.addBookmark()
        #expect(model.addressSession?.draft.isEmpty == true)
    }

    /// TC-US-1-02. web-bookmarks#AC-010 web-bookmarks#AC-011
    @Test func aCardOpensInAReadOnlyNoteAndAFailureIsSaid() async throws {
        let model = try await makeModel([Self.bookmark], access: .readOnly)
        model.showBookmarkActions("b1")
        model.editBookmark("b1")
        model.addBookmark()
        #expect(model.state.bookmarkPrompt == nil && model.addressSession == nil && !model.addEnabled)

        var opened: [URL] = []
        openBookmark(model, "b1", with: OpenURLAction { url in
            opened.append(url)
            return .handled
        })
        #expect(opened == [URL(string: "https://example.com/guide")])
        #expect(model.state.bookmarkPrompt == nil)

        openBookmark(model, "b1", with: OpenURLAction { _ in .discarded })
        for _ in 0..<500 where model.state.bookmarkPrompt == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.state.bookmarkPrompt == .browserError)
        model.dismissBookmarkPrompt()
        #expect(model.state.bookmarkPrompt == nil)
    }
}
