import Foundation
import Testing
import UIKit
import iosMath
@testable import NotesTakingAppiOS

extension NoteEditorFormattingViewModelTests {
    /// note-editor#AC-121
    @Test func formulaPreviewFollowsAnEmptyInvalidAndValidSource() async {
        let model = makeModel()
        await model.load()
        model.openFormula()
        #expect(isEmptyPreview(model))
        model.formulaSourceChanged(#"\frac{"#)
        #expect(await settle { model.state.formulaSheet?.validation == .invalid })
        #expect(previewSource(model) == #"\frac{"#)
        model.formulaSourceChanged("x^2")
        #expect(await settle { previewModel(model) != nil })
        model.formulaSourceChanged("")
        #expect(isEmptyPreview(model))
    }

    /// note-editor#AC-120
    @Test func formulaPreviewKeepsTheLastDrawingWhileCheckingAndThenFollowsTheSource() async {
        let model = makeModel()
        await model.load()
        model.openFormula()
        model.formulaSourceChanged("x^2")
        #expect(await settle { previewModel(model) != nil })
        let first = previewModel(model)
        model.formulaSourceChanged("x^3")
        #expect(previewModel(model) === first)
        #expect(await settle { model.state.formulaSheet?.validation == .valid })
        #expect(previewModel(model) !== first)
    }

    /// note-editor#AC-121
    @Test func formulaPreviewSaysWhenAnAcceptedSourceCannotBeDrawn() async {
        let model = makeModel(formulaService: UndrawableFormulaService())
        await model.load()
        model.openFormula()
        model.formulaSourceChanged("x")
        #expect(await settle { model.state.formulaSheet?.validation == .valid })
        guard case .unavailable = model.state.formulaSheet?.preview else {
            Issue.record("An accepted source without a render model was not reported as unavailable")
            return
        }
    }

    /// note-editor#AC-122
    @Test func matricesHoldingSumsIntegralsAndFractionsAreAcceptedAndDrawn() async throws {
        let matrices = [
            #"\begin{pmatrix}\sum_{i=1}^{n}x_i\\\int_{0}^{1}f(x)\,dx\\\frac{a}{b}\end{pmatrix}"#,
            #"\begin{bmatrix}1&0\\0&1\end{bmatrix}"#
        ]
        for source in matrices {
            let preparation = await NativeFormulaValidator.prepareForRendering(source)
            #expect(preparation.isSupported)
            let label = MTMathUILabel()
            label.mathList = try #require(preparation.renderModel as? MTMathList)
            #expect(label.sizeThatFits(.zero).height > label.fontSize * 1.5)
        }
    }

    /// note-editor#AC-120
    @Test func editingAnExistingFormulaOpensWithItsPreview() async throws {
        let raw = #"{"version":1,"blocks":[{"id":"p1","type":"paragraph","children":[{"text":"a"},"#
            + #"{"type":"formula","source":"x^2"}],"checked":false}]}"#
        let body = try #require(NoteDocument(content: raw)?.styledText)
        let model = makeModel(note: EditorInitialNote(
            id: "note-1", title: "Plan", body: body.text, access: .editable, isNew: false, isFavorite: false,
            version: 1, content: raw, bodyMarks: body.spans, bodyFormulas: body.formulas
        ))
        await model.load()
        model.openFormula(editingOffset: 1)
        #expect(await settle { previewModel(model) != nil })
    }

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

        let draft = try #require(model.state.draftText?.styledBody)
        let supported = await model.supportedFormulas(among: draft.formulas.map(\.source))
        let shown = MarkStyle(size: 14, lineSpacing: 7).swiftUIText(draft, supported: supported)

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

@MainActor private func previewModel(_ model: EditorViewModel) -> AnyObject? {
    guard case .rendered(let renderModel) = model.state.formulaSheet?.preview else { return nil }
    return renderModel
}

@MainActor private func previewSource(_ model: EditorViewModel) -> String? {
    guard case .source(let source) = model.state.formulaSheet?.preview else { return nil }
    return source
}

@MainActor private func isEmptyPreview(_ model: EditorViewModel) -> Bool {
    guard case .empty = model.state.formulaSheet?.preview else { return false }
    return true
}

private struct UndrawableFormulaService: FormulaService {
    func supports(_ source: String) async -> Bool { true }
    func prepareForRendering(_ source: String) async -> FormulaRenderPreparation {
        FormulaRenderPreparation(isSupported: true, renderModel: nil)
    }
    func preparedRenderModel(_ source: String) -> AnyObject? { nil }
    func payload(source: String, original: String?) throws -> String { source }
}
