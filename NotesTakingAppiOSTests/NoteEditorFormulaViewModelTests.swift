import Foundation
import Testing
import UIKit
import iosMath
@testable import NotesTakingAppiOS

extension NoteEditorFormattingViewModelTests {
    @Test func formulaSheetValidatesInsertsAndUndoRestoresSelection() async {
        let model = makeModel()
        await model.load()
        model.selectionChanged(TextSelection(start: 0, end: 5))
        model.openFormula()
        #expect(model.state.formulaSheet?.validation == .empty)
        model.formulaSourceChanged(#"\frac{"#)
        #expect(await settle { model.state.formulaSheet?.validation == .invalid })
        model.confirmFormula()
        #expect(model.state.body.text == "Hello world")
        model.formulaSourceChanged("x^2")
        #expect(await settle { model.state.formulaSheet?.validation == .valid })
        model.confirmFormula()
        #expect(model.state.body.text == "\u{FFFC} world")
        #expect(model.state.body.formulas.first?.source == "x^2")
        #expect(model.state.formulaSheet == nil)
        model.undo()
        #expect(model.state.body.text == "Hello world")
        #expect(model.state.selection == TextSelection(start: 0, end: 5))
    }

    @Test func editedFormulaUndoRestoresPayloadAndNativeRendering() async throws {
        let payload = #"{"type":"formula","source":"x","extra":12345678901234567890}"#
        let raw = #"{"version":1,"blocks":[{"id":"p1","type":"paragraph","children":[{"text":"a"},"#
            + payload + #",{"text":"b"}],"checked":false}]}"#
        let body = try #require(NoteDocument(content: raw)?.styledText)
        let note = EditorInitialNote(
            id: "note-1", title: "Plan", body: body.text, access: .editable, isNew: false, isFavorite: false,
            version: 1, content: raw, bodyMarks: body.spans, bodyFormulas: body.formulas
        )
        let model = makeModel(note: note)
        await model.load()
        #expect(await settle { model.preparedFormulaRenderModel("x") != nil })
        model.openFormula(editingOffset: 1)
        #expect(await settle { model.state.formulaSheet != nil })
        model.formulaSourceChanged("y^2")
        #expect(await settle { model.state.formulaSheet?.validation == .valid })
        model.confirmFormula()
        #expect(model.state.body.formulas.first?.source == "y^2")
        #expect(model.state.body.formulas.first?.originalPayload.contains("12345678901234567890") == true)
        #expect(await settle { model.preparedFormulaRenderModel("y^2") != nil })
        model.undo()
        #expect(model.state.body.formulas.first?.originalPayload == payload)
        #expect(await settle { model.preparedFormulaRenderModel("x") != nil })

        let view = PlainTextView.makeTextKit2()
        view.frame = CGRect(x: 0, y: 0, width: 320, height: 180)
        view.textStorage.setAttributedString(MarkStyle(
            size: 14, lineSpacing: 7, formulaModelForSource: model.preparedFormulaRenderModel
        ).attributedString(model.state.body))
        let layout = try #require(view.textLayoutManager)
        let content = try #require(layout.textContentManager)
        layout.ensureLayout(for: content.documentRange)
        view.layoutIfNeeded()
        func descendants(_ parent: UIView) -> [UIView] {
            parent.subviews.flatMap { [$0] + descendants($0) }
        }
        #expect(descendants(view).filter { $0 is MTMathUILabel }.count == 1)
    }

    /// note-editor#AC-026 note-editor#AC-111
    @Test func copiedDraftTextCarriesEachFormulaSource() {
        let draft = DraftText(
            title: "Plan", body: "a\u{FFFC}b\u{FFFC}",
            bodyFormulas: [
                FormulaElement(offset: 1, source: "x^2", originalPayload: "one"),
                FormulaElement(offset: 3, source: #"a \ll b"#, originalPayload: "two")
            ]
        )

        #expect(draft.copyText == #"ax^2ba \ll b"#)
    }

    /// note-editor#AC-111
    @Test func theRecoveryViewMarksOnlyTheFormulaItCannotDraw() async throws {
        let body = StyledText(
            text: "a\u{FFFC} \u{FFFC}",
            spans: [],
            formulas: [
                FormulaElement(offset: 1, source: "x^2", originalPayload: #"{"type":"formula","source":"x^2"}"#),
                FormulaElement(offset: 3, source: #"a \ll b"#,
                               originalPayload: #"{"type":"formula","source":"a \\ll b"}"#)
            ]
        )
        let note = EditorInitialNote(
            id: "note-1", title: "Plan", body: body.text, access: .editable, isNew: false, isFavorite: false,
            version: 1, content: "", bodyMarks: [], bodyFormulas: body.formulas
        )
        let model = makeModel(note: note, repo: NECovSyncRepository(replies: [.conflict]))
        await model.load()
        model.bodyChanged(text: body.text + "!", selection: .caret(5))
        #expect(await settle { model.state.draftText != nil })

        let shown = await ConflictDraftView.draftBody(of: model, size: 14)

        let unavailable = String(localized: "editor_formula_unavailable")
        #expect(String(shown.characters) == "ax^2 \n\(unavailable)\n" + #"a \ll b"# + "\n!")
    }

    /// Design system, Bottom Buttons: the space under the sheet's buttons with and without a home indicator.
    @Test func formulaSheetBottomSpaceFollowsTheRealSafeArea() {
        #expect(FormulaSheetLayout.bottomSpace(keyboardShown: false, safeArea: 34) == 34)
        #expect(FormulaSheetLayout.bottomSpace(keyboardShown: false, safeArea: 0) == 12)
        #expect(FormulaSheetLayout.bottomSpace(keyboardShown: true, safeArea: 34) == 12)
    }

    @Test func cancellingFormulaSheetKeepsTextAndSelection() async {
        let model = makeModel()
        await model.load()
        model.selectionChanged(TextSelection(start: 1, end: 4))
        model.openFormula()
        model.cancelFormula()
        #expect(model.state.body.text == "Hello world")
        #expect(model.state.selection == TextSelection(start: 1, end: 4))
        #expect(model.state.formulaSheet == nil)
    }

    // note-editor#AC-110 note-editor#AC-112 note-editor#AC-117 intent#SC-001
    @Test func moreThanThirtyTwoDistinctFormulasRemainPreparedAndRendered() async throws {
        let sources = (1...33).map { "x+\($0)" }
        var text = ""
        var formulas: [FormulaElement] = []
        for (index, source) in sources.enumerated() {
            if index > 0 { text += "\n" }
            let offset = text.utf16.count
            text += "\u{FFFC}"
            formulas.append(FormulaElement(offset: offset, source: source, originalPayload: "payload-\(index)"))
        }
        let body = StyledText(text: text, formulas: formulas)
        let model = makeModel()
        model.replaceBody(body)

        #expect(await settle { model.state.formulaRenderRevision == 1 })
        #expect(sources.allSatisfy { model.preparedFormulaRenderModel($0) != nil })

        let view = PlainTextView.makeTextKit2()
        view.frame = CGRect(x: 0, y: 0, width: 320, height: 1400)
        view.textStorage.setAttributedString(MarkStyle(
            size: 14, lineSpacing: 7, formulaModelForSource: model.preparedFormulaRenderModel
        ).attributedString(body))
        let layout = try #require(view.textLayoutManager)
        let content = try #require(layout.textContentManager)
        layout.ensureLayout(for: content.documentRange)
        view.layoutIfNeeded()

        func descendants(_ parent: UIView) -> [UIView] {
            parent.subviews.flatMap { [$0] + descendants($0) }
        }
        #expect(descendants(view).filter { $0 is MTMathUILabel }.count == sources.count)
    }
}
