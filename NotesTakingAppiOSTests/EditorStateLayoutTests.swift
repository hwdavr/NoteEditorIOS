import SwiftUI
import Testing
@testable import NotesTakingAppiOS

/// Structural checks, in process, for the note editor's basic, save-failure and conflict states.
@MainActor @Suite(.serialized)
struct EditorStateLayoutTests {
    // state:editor-ready
    @Test func savedNoteShowsItsTextBelowItsTitle() async throws {
        let fixture = EditorReviewFixture()
        let screen = try HostedScreen(editorReview(fixture))
        defer { screen.close() }

        let title = try await screen.element("editor_title")
        let body = try await screen.element("editor_body")
        let more = try await screen.element("editor_more")

        #expect(title.value == fixture.title, "The title is not the stored title")
        #expect(body.value == fixture.body, "The body is not the stored body")
        #expect(screen.isHittable(title), "The title is not hittable")
        #expect(screen.isHittable(body), "The body is not hittable")
        #expect(title.frame.minY < body.frame.minY, "The body is not below the title")
        #expect(!screen.exists("editor_sync_status"), "A sync status shows before any edit")
        #expect(more.isEnabled, "More is disabled on an editable note")
        #expect(abs(more.frame.width - 48) <= 1 && abs(more.frame.height - 48) <= 1, "More is not a 48 pt target")
        try await screen.expectTopBar()
        try await screen.expectHistoryDisabled()
    }

    // state:editor-new
    @Test func newNoteOffersAnEmptyTitleAboveAnEmptyBody() async throws {
        let screen = try HostedScreen(
            editorReview(EditorReviewFixture(title: "", body: "", isNew: true, parentId: nil))
        )
        defer { screen.close() }

        let title = try await screen.element("editor_title")
        let body = try await screen.element("editor_body")

        #expect(screen.isHittable(title), "The empty title is not hittable")
        #expect(screen.isHittable(body), "The empty body is not hittable")
        #expect(title.frame.minY < body.frame.minY, "The body is not below the title")
        #expect(!screen.exists("editor_sync_status"), "A sync status shows before the first edit")
        try await screen.expectTopBar()
        try await screen.expectHistoryDisabled()
    }

    // state:editor-readonly
    @Test func readOnlyNoteKeepsItsTextAndCannotBeEdited() async throws {
        let fixture = EditorReviewFixture(access: .readOnly)
        let screen = try HostedScreen(editorReview(fixture))
        defer { screen.close() }

        let title = try await screen.element("editor_title")
        let body = try await screen.element("editor_body")

        #expect(!title.isEnabled, "A read-only title is editable")
        #expect(!body.isEnabled, "A read-only body is editable")
        #expect(title.value == fixture.title, "The read-only title is not the stored title")
        #expect(body.value == fixture.body, "The read-only body is not the stored body")
        let status = try await screen.element("editor_sync_status")
        #expect(status.label.contains("Read-only"), "The read-only status is missing")
        try await screen.expectTopBar()
        try await screen.expectHistoryDisabled()
    }

    // state:editor-save-error
    @Test func failedSaveOffersATrailingRetryAndKeepsTheDraft() async throws {
        let fixture = EditorReviewFixture(drafts: EditorReviewFixture.draft(body: "Edited"), savesFail: true)
        let screen = try HostedScreen(editorReview(fixture))
        defer { screen.close() }

        let retry = try await screen.element("editor_retry")

        #expect(screen.showsText("save changes"), "The save failure title is missing")
        #expect(screen.showsText("draft is kept"), "The kept-draft message is missing")
        #expect(abs(retry.frame.maxX - 336) <= 4, "Retry is not at the trailing edge of the failure dialog")
    }

    // state:editor-unsupported
    @Test func unsupportedNoteShowsItsRawContentWithoutEditing() async throws {
        let raw = #"{"version":1,"blocks":[{"id":"block-1","type":"unknown"}]}"#
        let screen = try HostedScreen(editorReview(EditorReviewFixture(body: raw, access: .unsupported)))
        defer { screen.close() }

        let title = try await screen.element("editor_title")
        let body = try await screen.element("editor_body")

        #expect(screen.showsText("Editing unavailable"), "The unsupported notice is missing")
        #expect(!title.isEnabled, "The unsupported title is editable")
        #expect(!body.isEnabled, "The unsupported body is editable")
        #expect(body.value == raw, "The raw unsupported document was modified")
        #expect(!screen.exists("editor_document_outline"), "The retired document outline shows")
        try await screen.expectHistoryDisabled()
        try await screen.expectTopBar()
    }

    // state:editor-conflict-draft
    @Test func conflictDraftShowsTheKeptTextWithCopyAndViewLatest() async throws {
        let fixture = EditorReviewFixture.conflicted()
        let kept = try #require(fixture.drafts.draft)
        let screen = try HostedScreen(editorReview(fixture) { $0.viewDraft() })
        defer { screen.close() }

        let copy = try await screen.element("editor_copy_draft")
        let latest = try await screen.element("editor_view_latest")

        #expect(try await screen.element("editor_draft_title").label == kept.title, "The draft title differs")
        #expect(try await screen.element("editor_draft_body").label == kept.body, "The draft body differs")
        #expect(copy.isEnabled && latest.isEnabled, "Copy or View latest is disabled")
        #expect(abs(copy.frame.width - 171) <= 9, "Copy is not half of the content row")
        screen.expectPairedActions(copy, latest)
        #expect(try await screen.disappears("editor_tool_undo"), "The draft view shows the bottom toolbar")
        try await screen.expectTopBar()
    }

    // state:editor-conflict-latest
    @Test func latestVersionShowsTheSavedTextAboveViewDraft() async throws {
        let fixture = EditorReviewFixture.conflicted()
        let saved = try #require(fixture.latest)
        let screen = try HostedScreen(editorReview(fixture) { $0.viewLatest() })
        defer { screen.close() }

        let draft = try await screen.element("editor_view_draft")

        #expect(screen.showsText("Latest"), "The latest version is not named")
        #expect(try await screen.element("editor_title").value == saved.title, "The latest title is not saved")
        #expect(try await screen.element("editor_body").value == saved.rawContent, "The latest body is not saved")
        #expect(draft.isEnabled, "View draft is disabled")
        #expect(abs(draft.frame.width - 358) <= 18, "View draft does not span the content width")
        try await screen.expectHistoryDisabled()
        try await screen.expectTopBar()
    }

    // note-editor#AC-040
    /// Every stored content of the shared scenario: editable with its lines, or read-only with its raw content kept.
    /// `EditorSaveJourneyTests` opens a few of them through the app.
    @Test func storedContentOpensEditableOrReadOnlyAndSavesNothing() async throws {
        let scenario = try SharedScenario.load("note-editor-content-classification.json")
        let cases = try #require(scenario.json["cases"] as? [[String: Any]])
        #expect(!cases.isEmpty)
        let drafts = NECovDraftRepository()
        let sync = NECovSyncRepository()
        for entry in cases {
            let name = try #require(entry["name"] as? String)
            let content = try #require(entry["content"] as? String)
            let editable = try #require(entry["editable"] as? Bool)
            let model = storedNoteModel(title: name, content: content, drafts: drafts, sync: sync)
            let screen = try HostedScreen(NavigationStack { EditorScreen(model: model) })
            defer { screen.close() }

            let body = try await screen.element("editor_body")

            #expect(screen.elements()["editor_title"]?.value == name, "\(name): the title differs")
            #expect(body.isEnabled == editable, "\(name): editable is \(body.isEnabled)")
            if editable {
                let lines = try #require(entry["lines"] as? [String]).joined(separator: "\n")
                #expect((body.value ?? "") == lines, "\(name): the text differs from its lines")
                #expect(!screen.showsText("Editing unavailable"), "\(name): unexpectedly locked")
                for source in entry["formulaSources"] as? [String] ?? [] {
                    let formula = try await screen.element("editor_formula_rendered")
                    #expect(formula.value == source, "\(name): the formula's source is not accessible")
                }
            } else {
                #expect((body.value ?? "") == content, "\(name): the raw content was modified")
                let status = try await screen.element("editor_sync_status")
                #expect(status.label.contains("Editing unavailable"), "\(name): the notice is missing")
            }
        }
        // Autosave starts 800 ms after a change.
        try await Task.sleep(for: .milliseconds(1200))
        #expect(await drafts.persistCount == 0, "Opening a note stored a draft")
        #expect(await sync.calls.isEmpty, "Opening a note sent a save")
    }

    /// A stored note as `MainTabView` hands it to the editor.
    private func storedNoteModel(
        title: String, content: String, drafts: NECovDraftRepository, sync: NECovSyncRepository
    ) -> EditorViewModel {
        let document = NoteDocument(content: content)
        let text = document?.styledText
        let note = EditorInitialNote(
            id: title, title: title, body: document?.text ?? content,
            access: document == nil ? .unsupported : .editable, isNew: false, isFavorite: false, version: 1,
            content: content, parentId: nil,
            bodyMarks: text?.spans ?? [], bodyFormulas: text?.formulas ?? [], bodyLinks: text?.links ?? [],
            bodyBlocks: text?.blocks ?? []
        )
        let identity = SessionIdentity(subject: "stored-content", generation: UUID())
        let loader = LoadEditorNote(repository: NECovEditorNoteRepository(.failure(.unavailable)), identity: identity)
        return EditorViewModel(
            note: note, drafts: EditorDraftUseCase(repository: drafts, identity: identity),
            send: SyncEditorNote(repository: sync, load: loader, identity: identity), loader: loader,
            formulaService: NativeFormulaService(), highlighter: FakeCodeHighlighter(), diagrams: .fake(), onBack: {}
        )
    }
}
