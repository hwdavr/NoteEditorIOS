import Foundation
import Testing
@testable import NotesTakingAppiOS

/// A loaded editor over a note holding `blocks`, for the bookmark tests.
@MainActor
func makeBookmarkEditor(
    _ blocks: [String], access: EditorInitialNote.Access = .editable,
    drafts: NECovDraftRepository = NECovDraftRepository(), pageDetails: LookUpPageDetails? = nil,
    onSessionEnded: @escaping () -> Void = {}
) async throws -> EditorViewModel {
    let content = #"{"version":1,"blocks":[\#(blocks.joined(separator: ","))]}"#
    let body = try #require(NoteDocument(content: content)).styledText
    let note = EditorInitialNote(
        id: "note-1", title: "Plan", body: body.text, access: access, isNew: false, isFavorite: false,
        version: 1, content: content, bodyBlocks: body.blocks, bodyCodes: body.codes
    )
    let identity = SessionIdentity(subject: "fixture|web-bookmarks", generation: UUID())
    let model = EditorViewModel(note: note, drafts: EditorDraftUseCase(repository: drafts, identity: identity),
                                onSessionEnded: onSessionEnded, formulaService: NativeFormulaService(),
                                highlighter: FakeCodeHighlighter(), diagrams: .fake(), pageDetails: pageDetails,
                                onBack: {})
    await model.load()
    return model
}

/// Waits for what another task does, and fails the test when it never happens.
@MainActor
func eventually(_ condition: () -> Bool) async throws {
    for _ in 0..<2_000 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
    try #require(condition())
}
