import Foundation
import Testing
@testable import NotesTakingAppiOS

extension NoteEditorFormattingViewModelTests {
    private func linkable(_ text: String = "Saved body\nNext", access: EditorInitialNote.Access = .editable)
        -> EditorViewModel {
        makeModel(note: EditorInitialNote(
            id: "note-1", title: "Plan", body: text, access: access, isNew: false, isFavorite: false,
            version: 1, content: ""
        ))
    }

    /// note-editor#AC-007
    @Test func pickingANoteLinksTheSelectedText() async {
        let model = linkable()
        await model.load()
        model.selectionChanged(TextSelection(start: 6, end: 10))
        model.insertLink(targetId: "other", title: "Release plan")
        #expect(model.state.body.text == "Saved body\nNext")
        #expect(model.state.body.links == [LinkSpan(start: 6, end: 10, targetId: "other")])
    }

    /// note-editor#AC-008 note-editor#AC-132
    @Test func pickingANoteAtACursorInsertsItsTitleAsOneUndoStep() async {
        let model = linkable()
        await model.load()
        model.selectionChanged(.caret(10))
        model.insertLink(targetId: "other", title: "Release plan")
        #expect(model.state.body.text == "Saved bodyRelease plan\nNext")
        #expect(model.state.selection == .caret(22))
        model.undo()
        #expect(model.state.body.text == "Saved body\nNext")
        #expect(model.state.body.links.isEmpty)
        model.redo()
        #expect(model.state.body.links == [LinkSpan(start: 10, end: 22, targetId: "other")])
    }

    /// note-editor#AC-128
    @Test func linkIsDisabledAcrossLinesAndOverAnotherLink() async {
        let model = linkable()
        await model.load()
        model.selectionChanged(TextSelection(start: 6, end: 13))
        #expect(!model.linkEnabled)
        model.selectionChanged(TextSelection(start: 0, end: 5))
        #expect(model.linkEnabled)
        model.insertLink(targetId: "other", title: "Release plan")
        model.selectionChanged(TextSelection(start: 3, end: 8))
        #expect(!model.linkEnabled)
    }

    /// note-editor#AC-128
    @Test func aReadOnlyNoteOffersNoLinkAndCannotGetOne() async {
        let model = linkable(access: .readOnly)
        await model.load()
        model.selectionChanged(TextSelection(start: 0, end: 5))
        model.insertLink(targetId: "other", title: "Release plan")
        #expect(!model.linkEnabled)
        #expect(model.state.body.links.isEmpty)
    }
}
