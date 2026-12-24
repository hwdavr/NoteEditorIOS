import Foundation
import Testing
@testable import NotesTakingAppiOS

extension NoteEditorFormattingViewModelTests {
    private func linked(_ repository: NECovEditorNoteRepository, access: EditorInitialNote.Access = .editable,
                        onOpenNote: @escaping (String) -> Void = { _ in }) -> EditorViewModel {
        EditorViewModel(
            note: EditorInitialNote(
                id: "note-1", title: "Plan", body: "Roadmap and dates", access: access, isNew: false,
                isFavorite: false, version: 1, content: "",
                bodyLinks: [LinkSpan(start: 0, end: 7, targetId: "other")]
            ),
            drafts: EditorDraftUseCase(repository: NECovDraftRepository(), identity: linkIdentity),
            loader: LoadEditorNote(repository: repository, identity: linkIdentity),
            formulaService: NativeFormulaService(), onOpenNote: onOpenNote, onBack: {}
        )
    }

    private var linkIdentity: SessionIdentity { SessionIdentity(subject: "fixture|editor-links", generation: UUID()) }

    private var target: EditorNote {
        EditorNote(id: "other", title: "Roadmap", rawContent: necovDocument(["x"]), access: .full, version: 1)
    }

    /// note-editor#AC-135 note-editor#AC-137
    @Test func removingTheLinkUnderTheCursorKeepsItsTextAndCanBeUndone() async {
        let model = linked(NECovEditorNoteRepository(.failure(.notFound)))
        await model.load()
        model.selectionChanged(.caret(3))
        #expect(model.linkAtCursor == LinkSpan(start: 0, end: 7, targetId: "other"))
        model.removeLink()
        #expect(model.state.body.text == "Roadmap and dates")
        #expect(model.state.body.links.isEmpty)
        #expect(model.linkAtCursor == nil)
        model.undo()
        #expect(model.state.body.links == [LinkSpan(start: 0, end: 7, targetId: "other")])
    }

    /// note-editor#AC-136
    @Test func aTargetThatLoadsIsOpened() async {
        var opened: [String] = []
        let model = linked(NECovEditorNoteRepository(.success(target)), onOpenNote: { opened.append($0) })
        await model.load()
        await model.openLink("other")
        #expect(opened == ["other"])
        #expect(model.state.linkNotice == nil)
    }

    /// note-editor#AC-139
    @Test func aLostTargetIsReportedAndTheLinkStays() async {
        var opened: [String] = []
        let model = linked(NECovEditorNoteRepository(.failure(.notFound)), onOpenNote: { opened.append($0) })
        await model.load()
        await model.openLink("other")
        #expect(model.state.linkNotice == .unavailable)
        #expect(opened.isEmpty)
        #expect(model.state.body.links.count == 1)
        model.dismissLinkNotice()
        #expect(model.state.linkNotice == nil)
    }

    /// note-editor#AC-140
    @Test func aTargetThatCannotBeCheckedIsNotCalledUnavailable() async {
        let model = linked(NECovEditorNoteRepository(.failure(.unavailable)))
        await model.load()
        await model.openLink("other")
        #expect(model.state.linkNotice == .unreachable)
    }

    /// note-editor#AC-138
    @Test func aReadOnlyNoteOffersNoBarSoATapOpens() async {
        let model = linked(NECovEditorNoteRepository(.success(target)), access: .readOnly)
        await model.load()
        model.selectionChanged(.caret(3))
        #expect(!model.formatEnabled)
        #expect(model.linkAtCursor == nil)
    }

    /// note-editor#AC-138
    @Test func aLinkInTheRecoveredDraftCarriesItsTarget() throws {
        let url = try #require(NoteLinkURL.make("note with space"))
        #expect(NoteLinkURL.target(of: url) == "note with space")
    }
}
