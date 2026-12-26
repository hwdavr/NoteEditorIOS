import Foundation
import Testing
@testable import NotesTakingAppiOS

/// The editor's state with code blocks: which part has the cursor, what the tools offer and what is saved.
@MainActor
struct NoteEditorCodeViewModelTests {
    private let identity = SessionIdentity(subject: "fixture|code-blocks", generation: UUID())
    private let content = #"{"version":1,"blocks":[{"id":"p1","type":"paragraph","children":[{"text":"ab","#
        + #""marks":[]}],"checked":false},{"id":"c1","type":"code","language":"kotlin","#
        + #""children":[{"text":"xy","marks":[]}],"checked":false}]}"#

    private func makeModel(
        access: EditorInitialNote.Access = .editable, drafts: NECovDraftRepository = NECovDraftRepository()
    ) async throws -> EditorViewModel {
        let document = try #require(NoteDocument(content: content))
        let note = EditorInitialNote(
            id: "note-1", title: "Plan", body: document.text, access: access, isNew: false, isFavorite: false,
            version: 1, content: content, bodyCodes: document.styledText.codes
        )
        let model = EditorViewModel(note: note, drafts: EditorDraftUseCase(repository: drafts, identity: identity),
                                    formulaService: NativeFormulaService(),
                                    highlighter: FakeCodeHighlighter(), onBack: {})
        await model.load()
        return model
    }

    private func settle(_ condition: () async -> Bool) async -> Bool {
        for _ in 0..<500 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return await condition()
    }

    /// code-blocks#AC-015 code-blocks#AC-017
    @Test func theCursorAndASelectionStayInTheirPart() async throws {
        let model = try await makeModel()

        model.partSelectionChanged("c1", TextSelection(start: 0, end: 2))
        #expect(model.state.selection == TextSelection(start: 3, end: 5))
        #expect(model.state.focusedPart == "c1")

        model.selectionChanged(TextSelection(start: 0, end: 5))
        #expect(model.state.selection == TextSelection(start: 0, end: 2))
    }

    /// code-blocks#AC-009 code-blocks#AC-010 code-blocks#AC-050
    @Test func inCodeOnlyUndoAndRedoWork() async throws {
        let model = try await makeModel()
        model.partSelectionChanged("c1", .caret(1))

        #expect(model.selectionInCode && !model.textToolsEnabled)
        model.toggle(.bold)
        model.toggleChecklist()
        model.openFormula()
        #expect(model.state.body.spans.isEmpty && model.state.body.blocks.isEmpty)
        #expect(model.state.formulaSheet == nil)

        model.partChanged("c1", text: "xzy", selection: .caret(2))
        #expect(model.canUndo)
        model.partSelectionChanged("text:head", .caret(0))
        #expect(model.textToolsEnabled)
    }

    /// code-blocks#AC-036 code-blocks#AC-025 code-blocks#AC-029
    @Test func typingInABlockChangesItAloneAndIsKeptInTheDraft() async throws {
        let drafts = NECovDraftRepository()
        let model = try await makeModel(drafts: drafts)

        model.partChanged("c1", text: "xyz\n  q", selection: .caret(7))

        let expected = [CodeRange(id: "c1", start: 3, end: 10, language: "kotlin")]
        #expect(model.state.body.text == "ab\nxyz\n  q")
        #expect(model.state.body.codes == expected)
        #expect(await settle { await drafts.entries["note-1"]?.bodyCodes == expected })
    }

    /// code-blocks#AC-001 code-blocks#AC-014 code-blocks#AC-024
    @Test func theCodeTileTakesTheCursorAndCanBeUndone() async throws {
        let model = try await makeModel()
        model.partSelectionChanged("text:head", .caret(2))
        model.showBlocksPanel(true)
        let request = model.state.keyboardRequest

        model.insertCode()

        #expect(model.state.body.codes.count == 2)
        #expect(!model.blocksPanelShown)
        #expect(model.state.keyboardRequest == request + 1)
        #expect(model.state.focusedPart == model.state.body.codes.first?.id)
        model.undo()
        #expect(model.state.body.codes.map(\.id) == ["c1"])
    }

    /// code-blocks#AC-023
    @Test func typingInABlockIsUndoneAndRedone() async throws {
        let model = try await makeModel()
        model.partSelectionChanged("c1", .caret(2))

        model.partChanged("c1", text: "xyz", selection: .caret(3))
        model.partChanged("c1", text: "xyzw", selection: .caret(4))
        model.undo()
        #expect(model.state.body.text == "ab\nxy")
        model.redo()
        #expect(model.state.body.text == "ab\nxyzw")
    }

    /// code-blocks#AC-005 code-blocks#AC-052 code-blocks#AC-053
    @Test func deletingClosesTheSheetAndReadOnlyNotesKeepTheirBlocks() async throws {
        let model = try await makeModel()
        model.showCodeOptions("c1")
        model.removeCode("c1")
        #expect(model.state.codeSheet == nil)
        #expect(model.state.body.codes.isEmpty && model.state.body.text == "ab")

        let readOnly = try await makeModel(access: .readOnly)
        readOnly.removeCode("c1")
        readOnly.insertCode()
        #expect(readOnly.state.body.codes.map(\.id) == ["c1"])
        #expect(readOnly.codeText("c1") == "xy")
    }

    /// code-blocks#AC-016
    @Test func theEmptySpaceBelowTheLastBlockStartsALine() async throws {
        let model = try await makeModel()

        model.startBodyLine(after: "c1")

        #expect(model.state.body.text == "ab\nxy\n")
        #expect(model.state.focusedPart == "text:c1")
        #expect(model.state.selection == .caret(6))
    }

    /// code-blocks#AC-019 code-blocks#AC-021
    @Test func backspaceAtAPartStartNeverRemovesABlock() async throws {
        let model = try await makeModel()
        model.partSelectionChanged("c1", .caret(0))

        #expect(!model.backspaceAtPartStart("c1"))
        #expect(model.state.body.codes.map(\.id) == ["c1"])
    }

    /// code-blocks#AC-047 code-blocks#AC-048
    @Test func copiedShowsForAMomentAndIsAnnouncedOnce() async throws {
        let model = try await makeModel()
        var announced: [EditorAnnouncement] = []
        model.onAnnouncement = { announced.append($0) }
        model.showCodeOptions("c1")

        model.codeCopied("c1", showingFor: .milliseconds(20))

        #expect(model.state.codeSheet == nil && model.state.copiedBlock == "c1")
        #expect(announced == [.codeCopied])
        await model.copiedDelay?.value
        #expect(model.state.copiedBlock == nil)
    }
}
