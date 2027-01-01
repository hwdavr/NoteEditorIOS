import Foundation
import SwiftUI
import Testing
import UIKit
@testable import NotesTakingAppiOS

/// Formatting through the production `EditorViewModel`: a format change is an edit (autosave, draft, status), a toggle
/// at a cursor is not, and read-only, unsupported and recovery notes refuse every formatting control.
@MainActor
struct NoteEditorFormattingViewModelTests {
    private let identity = SessionIdentity(subject: "fixture|editor-formatting", generation: UUID())
    private let content = necovDocument(["Hello world"])

    private var serverNote: EditorNote {
        EditorNote(id: "note-1", title: "Plan", rawContent: necovDocument(["Server text"]), access: .full, version: 3)
    }

    private func existingNote(access: EditorInitialNote.Access = .editable) -> EditorInitialNote {
        EditorInitialNote(
            id: "note-1", title: "Plan", body: "Hello world", access: access, isNew: false, isFavorite: false,
            version: 1, content: content
        )
    }

    func makeModel(
        note: EditorInitialNote? = nil, drafts: NECovDraftRepository = NECovDraftRepository(),
        repo: NECovSyncRepository? = nil, latest: NECovEditorNoteRepository? = nil,
        formulaService: any FormulaService = NativeFormulaService()
    ) -> EditorViewModel {
        let stored = latest ?? NECovEditorNoteRepository(.failure(.notFound))
        let reconcile = LoadEditorNote(repository: stored, identity: identity)
        return EditorViewModel(
            note: note ?? existingNote(),
            drafts: EditorDraftUseCase(repository: drafts, identity: identity),
            send: repo.map { SyncEditorNote(repository: $0, load: reconcile, identity: identity) },
            loader: latest.map { LoadEditorNote(repository: $0, identity: identity) },
            formulaService: formulaService, highlighter: FakeCodeHighlighter(), diagrams: .fake(), onBack: {}
        )
    }

    /// note-editor#AC-052 note-editor#AC-054 note-editor#AC-082
    @Test func historyLeavesTitleAloneDiscardsRedoAndResetsOnReplacement() async {
        let model = makeModel()
        await model.load()
        #expect(!model.canUndo && !model.canRedo)
        model.setTitle("Renamed")
        #expect(!model.canUndo)
        model.setBody("First")
        model.undo()
        #expect(model.state.title == "Renamed")
        #expect(model.state.body.text == "Hello world")
        #expect(model.canRedo && !model.canUndo)
        model.redo()
        #expect(model.state.title == "Renamed")
        #expect(model.state.body.text == "First")
        model.undo()
        model.setBody("Other")
        #expect(!model.canRedo)
        model.replaceBody("Newer saved body")
        #expect(!model.canUndo && !model.canRedo)
    }

    /// note-editor#AC-082
    @Test func switchingToTheLatestVersionAfterConflictClearsHistory() async {
        let latest = NECovEditorNoteRepository(.success(serverNote))
        let model = makeModel(repo: NECovSyncRepository(replies: [.conflict]), latest: latest)
        await model.load()
        model.setBody("Edited")
        #expect(await settle { model.state.conflict == .dialog })
        model.viewLatest()
        #expect(await settle { model.state.conflict == .latest })
        #expect(!model.canUndo && !model.canRedo)
        model.undo()
        #expect(model.state.body.text == "Server text")
    }

    /// note-editor#AC-053
    @Test func undoAndRedoPersistTheResultInTheDraft() async {
        let drafts = NECovDraftRepository()
        let model = makeModel(drafts: drafts)
        await model.load()
        model.setTitle("Keeps this draft")
        model.setBody("Edited")
        model.undo()
        #expect(await settle { await drafts.entries["note-1"]?.body == "Hello world" })
        model.redo()
        #expect(await settle { await drafts.entries["note-1"]?.body == "Edited" })
    }

    // note-editor#AC-049 intent#SC-010
    /// The real text view and its delegate take the calls a Pinyin keyboard makes: the text stays marked while it is
    /// composed, then commits whole with the mark chosen before typing. No installed keyboard is needed.
    @Test func markedTextFromAnInputMethodCommitsWithoutLossAndKeepsTheChosenMark() async {
        let model = makeModel()
        await model.load()
        model.selectionChanged(.caret(5))
        model.toggle(.bold)
        let field = formattedField(model)
        let coordinator = field.makeCoordinator()
        let view = PlainTextView.makeTextKit2()
        view.delegate = coordinator
        coordinator.render(in: view)

        for composed in ["n", "ni", "nihao"] {
            view.setMarkedText(composed, selectedRange: NSRange(location: composed.utf16.count, length: 0))
        }
        #expect(view.markedTextRange != nil)
        #expect(model.state.body.text == "Hello world")

        view.insertText("你好")

        #expect(view.markedTextRange == nil)
        #expect(view.text == "Hello你好 world")
        #expect(model.state.body.text == "Hello你好 world")
        #expect(model.state.body.spans == [MarkSpan(start: 5, end: 7, marks: .bold)])
    }

    private func formattedField(_ model: EditorViewModel) -> FormattedTextView {
        FormattedTextView(
            body: model.state.body, selection: model.state.selection, typingMarks: model.activeMarks,
            replaceToken: model.state.replaceToken, editable: true, size: 14, lineSpacing: 0,
            formulaRenderRevision: 0, formulaModelForSource: { _ in nil }, focused: .constant(true),
            onEdit: model.bodyChanged, onSelection: model.selectionChanged, onFormulaTap: { _ in },
            canUndo: false, canRedo: false, onUndo: {}, onRedo: {}
        )
    }

    /// note-editor#AC-083
    @Test func recoveryAndReadOnlyRefuseHistory() async {
        let model = makeModel()
        await model.load()
        model.setBody("Edited")
        model.state.conflict = .draft
        #expect(!model.canUndo && !model.canRedo)
        model.undo()
        #expect(model.state.body.text == "Edited")

        let readOnly = makeModel(note: existingNote(access: .readOnly))
        await readOnly.load()
        readOnly.setBody("Attempt")
        #expect(!readOnly.canUndo && !readOnly.canRedo)
        #expect(readOnly.state.body.text == "Hello world")
    }

    func settle(_ condition: () async -> Bool) async -> Bool {
        for _ in 0..<500 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return await condition()
    }

    /// note-editor#AC-002 note-editor#AC-073 TC-US-2-AC-073
    @Test func aToggleAtACursorMarksNewTypingAndIsNotAnEdit() async {
        let drafts = NECovDraftRepository()
        let model = makeModel(drafts: drafts)
        await model.load()
        model.selectionChanged(.caret(5))

        model.toggle(.bold)

        #expect(model.state.typingOverride == .bold)
        #expect(model.activeMarks == .bold)
        #expect(model.state.status == .none)
        #expect(model.topBarStatus == .none)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(await drafts.persistCount == 0)

        model.bodyChanged(text: "Hellox world", selection: .caret(6))
        #expect(model.state.body.spans == [MarkSpan(start: 5, end: 6, marks: .bold)])
        #expect(model.state.typingOverride == nil)
        #expect(await settle { await drafts.persistCount == 1 })
    }

    /// note-editor#AC-048 TC-US-2-AC-048
    @Test func movingTheCursorDiscardsTheToggle() async {
        let model = makeModel()
        await model.load()
        model.selectionChanged(.caret(5))
        model.toggle(.italic)
        #expect(model.activeMarks == .italic)

        model.selectionChanged(.caret(2))

        #expect(model.state.typingOverride == nil)
        #expect(model.activeMarks.isEmpty)
        model.selectionChanged(.caret(2))
        model.toggle(.bold)
        model.selectionChanged(.caret(2))
        #expect(model.state.typingOverride == .bold, "a repeated report of the same selection is not a move")
    }

    /// note-editor#AC-050 TC-US-2-AC-050
    @Test func bodyAtACursorClearsTypingMarksAndRecordsNoEdit() async {
        let drafts = NECovDraftRepository()
        let marked = EditorInitialNote(
            id: "note-1", title: "Plan", body: "Hello world", access: .editable, isNew: false, isFavorite: false,
            version: 1, content: content, bodyMarks: [MarkSpan(start: 0, end: 11, marks: .bold)]
        )
        let model = makeModel(note: marked, drafts: drafts)
        await model.load()
        model.selectionChanged(.caret(3))
        #expect(model.activeMarks == .bold)

        model.clearFormatting()

        #expect(model.state.typingOverride == [])
        #expect(model.activeMarks.isEmpty)
        #expect(model.state.body.spans == [MarkSpan(start: 0, end: 11, marks: .bold)])
        try? await Task.sleep(for: .milliseconds(200))
        #expect(await drafts.persistCount == 0)
    }

    /// note-editor#AC-065 TC-US-2-AC-065
    @Test func activeMarksFollowSelectionToggleAndBody() async {
        let model = makeModel()
        await model.load()
        model.selectionChanged(TextSelection(start: 0, end: 5))
        #expect(model.activeMarks.isEmpty)

        model.toggle(.bold)
        #expect(model.activeMarks == .bold)
        model.toggle(.italic)
        #expect(model.activeMarks == [.bold, .italic])
        model.selectionChanged(TextSelection(start: 3, end: 8))
        #expect(model.activeMarks.isEmpty)
        model.selectionChanged(TextSelection(start: 0, end: 5))
        model.clearFormatting()
        #expect(model.activeMarks.isEmpty)
        #expect(model.state.body.spans.isEmpty)
    }

    /// note-editor#AC-072 note-editor#AC-067 TC-US-2-AC-072
    @Test func aFormattingOnlyChangeIsSavedAndKeptInTheDraft() async throws {
        let drafts = NECovDraftRepository()
        let repo = NECovSyncRepository(replies: [.saved(2)])
        let model = makeModel(drafts: drafts, repo: repo)
        await model.load()
        model.selectionChanged(TextSelection(start: 0, end: 5))

        model.toggle(.bold)

        #expect(model.state.status == .writing || model.state.status == .saved)
        #expect(await settle { await drafts.persistCount >= 1 })
        let draft = try #require(await drafts.entries["note-1"])
        #expect(draft.body == "Hello world")
        #expect(draft.bodyMarks == [MarkSpan(start: 0, end: 5, marks: .bold)])
        #expect(await settle { model.sync.version == 2 })
        let call = try #require(await repo.calls.first)
        let saved = try #require(NoteDocument(content: call.snapshot.content))
        #expect(saved.paragraphs.map(\.id) == ["block-1"], "a formatting-only change keeps the paragraph identity")
        #expect(saved.styledText.spans == [MarkSpan(start: 0, end: 5, marks: .bold)])
        #expect(!model.isDirty)
    }

    /// note-editor#AC-072 TC-US-2-AC-072
    @Test func aFormattingChangeThatChangesNothingIsNotAnEdit() async {
        let drafts = NECovDraftRepository()
        let model = makeModel(note: EditorInitialNote(
            id: "note-1", title: "Plan", body: "a\nb", access: .editable, isNew: false, isFavorite: false,
            version: 1, content: necovDocument(["a", "b"])
        ), drafts: drafts)
        await model.load()
        model.selectionChanged(TextSelection(start: 1, end: 2))

        model.toggle(.bold)

        try? await Task.sleep(for: .milliseconds(200))
        #expect(await drafts.persistCount == 0)
        #expect(model.state.body.spans.isEmpty)
    }

    /// note-editor#AC-011 note-editor#AC-062 TC-US-2-AC-011
    @Test func readOnlyAndUnsupportedNotesRefuseEveryFormattingControl() async {
        for access in [EditorInitialNote.Access.readOnly, .unsupported] {
            let drafts = NECovDraftRepository()
            let model = makeModel(note: existingNote(access: access), drafts: drafts)
            await model.load()
            model.selectionChanged(TextSelection(start: 0, end: 5))

            #expect(!model.formatEnabled)
            model.toggle(.bold)
            model.clearFormatting()
            model.openFormatRow()
            model.bodyChanged(text: "Changed", selection: .caret(7))

            #expect(model.state.body == "Hello world")
            #expect(!model.state.formatRowOpen)
            #expect(model.state.typingOverride == nil)
            #expect(await drafts.persistCount == 0)
        }
    }

    /// note-editor#AC-062 note-editor#AC-057 TC-US-2-AC-057
    @Test func recoveryDisablesFormattingAndChangesNothing() async {
        let latest = NECovEditorNoteRepository(.success(
            serverNote
        ))
        let repo = NECovSyncRepository(replies: [.conflict])
        let model = makeModel(repo: repo, latest: latest)
        await model.load()
        model.openFormatRow()
        #expect(model.state.formatRowOpen)
        model.bodyChanged(text: "Local body", selection: .caret(10))
        #expect(await settle { model.state.conflict == .dialog })

        #expect(!model.formatEnabled)
        let before = model.state.body
        model.selectionChanged(TextSelection(start: 0, end: 5))
        model.toggle(.bold)
        model.clearFormatting()
        #expect(model.state.body == before)
        model.viewLatest()
        #expect(await settle { model.state.conflict == .latest })
        model.toggle(.bold)
        #expect(model.state.body.spans.isEmpty)
        #expect(!model.formatEnabled)
        model.collapseFormatRow()
        #expect(!model.state.formatRowOpen)
    }

    /// note-editor#AC-078 note-editor#AC-079 TC-US-2-AC-078
    @Test func conflictDraftKeepsItsFormattingAndCopiesAsPlainText() async throws {
        let latest = NECovEditorNoteRepository(.success(
            serverNote
        ))
        let repo = NECovSyncRepository(replies: [.conflict])
        let drafts = NECovDraftRepository()
        let model = makeModel(drafts: drafts, repo: repo, latest: latest)
        await model.load()
        model.selectionChanged(TextSelection(start: 0, end: 5))
        model.toggle(.bold)
        #expect(await settle { model.state.conflict == .dialog })

        let kept = try #require(model.state.draftText)
        #expect(kept.styledBody.spans == [MarkSpan(start: 0, end: 5, marks: .bold)])
        #expect(model.draftPlainText == "Hello world")
        #expect((await drafts.entries)["note-1"]?.bodyMarks == [MarkSpan(start: 0, end: 5, marks: .bold)])

        model.viewLatest()
        #expect(await settle { model.state.conflict == .latest })
        model.bodyChanged(text: "Server texts", selection: .caret(12))
        #expect(model.state.conflict == nil)
        #expect(model.sync.kept?.bodyMarks == [MarkSpan(start: 0, end: 5, marks: .bold)])
        #expect(model.sync.kept?.body == "Hello world")
    }

    /// note-editor#AC-058 note-editor#AC-061 TC-US-2-AC-061
    @Test func theFormatRowOpensAndCollapsesWithoutTouchingTheText() async {
        let model = makeModel()
        await model.load()
        model.selectionChanged(TextSelection(start: 2, end: 4))

        model.openFormatRow()
        #expect(model.state.formatRowOpen)
        model.collapseFormatRow()

        #expect(!model.state.formatRowOpen)
        #expect(model.state.selection == TextSelection(start: 2, end: 4))
        #expect(model.state.body == "Hello world")
    }

    /// note-editor#AC-040 TC-US-2-AC-040
    @Test func aNoteOpensWithItsStoredFormatting() async throws {
        let stored = #"{"version":1,"blocks":[{"id":"b1","type":"paragraph","children":["#
            + #"{"text":"Hi ","marks":[]},{"text":"there","marks":["code","bold"]}]}]}"#
        let document = try #require(NoteDocument(content: stored))
        let note = EditorInitialNote(
            id: "note-1", title: "Plan", body: document.text, access: .editable, isNew: false, isFavorite: false,
            version: 1, content: stored, bodyMarks: document.styledText.spans
        )
        let model = makeModel(note: note)
        await model.load()

        #expect(model.state.body.spans == [MarkSpan(start: 3, end: 8, marks: [.bold, .code])])
        #expect(!model.isDirty)
    }
}
