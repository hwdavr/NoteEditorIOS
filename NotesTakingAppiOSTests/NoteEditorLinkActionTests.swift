import Foundation
import SwiftUI
import Testing
import UIKit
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
            formulaService: NativeFormulaService(),
            highlighter: FakeCodeHighlighter(), diagrams: .fake(), onOpenNote: onOpenNote, onBack: {}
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

@MainActor
@Suite struct NoteLinkAccessibilityTests {
    private let body = StyledText(
        text: "Roadmap and dates",
        links: [LinkSpan(start: 0, end: 7, targetId: "other"), LinkSpan(start: 12, end: 17, targetId: "second")]
    )

    /// note-editor#AC-141
    @Test func eachLinkOfAReadOnlyBodyIsALinkThatOpensItsTarget() throws {
        var opened: [String] = []
        let (window, view) = try hosted(editable: false) { opened.append($0) }
        defer { window.isHidden = true }

        #expect(!view.isAccessibilityElement)
        let elements = try #require(view.accessibilityElements as? [UIAccessibilityElement])
        #expect(elements.first?.accessibilityValue == "Roadmap and dates")
        let links = elements.filter { $0.accessibilityTraits.contains(.link) }
        #expect(links.map(\.accessibilityLabel) == ["Roadmap", "dates"])
        #expect(links.allSatisfy { !$0.accessibilityFrame.isEmpty })
        #expect(links.allSatisfy { $0.accessibilityActivate() })
        #expect(opened == ["other", "second"])
    }

    /// note-editor#AC-141
    @Test func anEditableBodyStaysOneTextElement() throws {
        let (window, view) = try hosted(editable: true, onLinkTap: nil)
        defer { window.isHidden = true }

        #expect((view.accessibilityElements ?? []).isEmpty)
    }

    private func hosted(editable: Bool, onLinkTap: ((String) -> Void)?) throws -> (UIWindow, PlainTextView) {
        let field = FormattedTextView(
            body: body, selection: .caret(0), typingMarks: [], replaceToken: 0, editable: editable, size: 14,
            lineSpacing: 7, formulaRenderRevision: 0, formulaModelForSource: { _ in nil }, focused: .constant(false),
            onEdit: { _, _, _ in }, onSelection: { _ in }, onFormulaTap: { _ in }, canUndo: false, canRedo: false,
            onUndo: {}, onRedo: {}, onLinkTap: onLinkTap
        )
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        window.rootViewController = UIHostingController(rootView: field)
        window.isHidden = false
        window.layoutIfNeeded()
        return (window, try #require(textView(in: window)))
    }

    private func textView(in view: UIView) -> PlainTextView? {
        (view as? PlainTextView) ?? view.subviews.lazy.compactMap { textView(in: $0) }.first
    }
}
