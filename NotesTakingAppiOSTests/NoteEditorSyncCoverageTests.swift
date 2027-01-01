import Foundation
import Testing
@testable import NotesTakingAppiOS

/// Autosave, edit during save, conflict recovery, account changes and leaving, driven through the production
/// `EditorViewModel` and `SyncEditorNote` with in-memory repositories (note-editor AC-015 to AC-027, AC-042).
@MainActor
struct NoteEditorSyncCoverageTests {
    private let identity = SessionIdentity(subject: "fixture|editor-sync", generation: UUID())
    private let content = necovDocument(["First"])

    /// A saved note at revision 1 whose body reads "First".
    private func existingNote() -> EditorInitialNote {
        EditorInitialNote(
            id: "note-1", title: "Plan", body: "First", access: .editable, isNew: false, isFavorite: false,
            version: 1, content: content
        )
    }

    private func makeModel(
        note: EditorInitialNote? = nil,
        drafts: NECovDraftRepository = NECovDraftRepository(),
        repo: NECovSyncRepository? = nil,
        latest: NECovEditorNoteRepository? = nil,
        onSessionEnded: @escaping () -> Void = {},
        onSaved: @escaping () -> Void = {},
        onBack: @escaping () -> Void = {}
    ) -> EditorViewModel {
        let loader = latest.map { LoadEditorNote(repository: $0, identity: identity) }
        // Create reconciliation reads the stored note; these tests only save existing notes, so a miss is enough.
        let stored = latest ?? NECovEditorNoteRepository(.failure(.notFound))
        let reconcile = LoadEditorNote(repository: stored, identity: identity)
        let send = repo.map { SyncEditorNote(repository: $0, load: reconcile, identity: identity) }
        return EditorViewModel(
            note: note ?? existingNote(),
            drafts: EditorDraftUseCase(repository: drafts, identity: identity),
            send: send,
            loader: loader,
            onSessionEnded: onSessionEnded,
            onSaved: onSaved,
            formulaService: NativeFormulaService(), highlighter: FakeCodeHighlighter(),
            diagrams: .fake(), onBack: onBack
        )
    }

    /// Polls the main actor until `condition` holds or about five seconds pass; autosave waits 800 ms by design.
    private func settle(_ condition: () async -> Bool) async -> Bool {
        for _ in 0..<500 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return await condition()
    }

    // MARK: New notes

    /// note-editor#AC-015 note-editor#AC-016
    @Test func newNoteSendsNothingUntilItHasNonblankText() async {
        let repo = NECovSyncRepository()
        let note = EditorInitialNote(
            id: "note-new", title: "", body: "", access: .editable, isNew: true, isFavorite: false
        )
        let model = makeModel(note: note, repo: repo)
        await model.load()

        model.setTitle("   ")
        try? await Task.sleep(for: .milliseconds(1_000))
        #expect((await repo.calls).isEmpty)

        model.setTitle("Plan")
        #expect(await settle { (await repo.calls).count == 1 })
        let call = (await repo.calls)[0]
        #expect(call.isCreate)
        #expect(call.id == "note-new")
        #expect(call.expectedVersion == nil)
        #expect(call.snapshot.title == "Plan")
    }

    // MARK: Autosave

    /// note-editor#AC-018 note-editor#AC-024
    @Test func successfulAutosaveAdoptsTheSavedRevisionAndRemovesItsDraft() async {
        let drafts = NECovDraftRepository()
        let repo = NECovSyncRepository(replies: [.saved(2)])
        let model = makeModel(drafts: drafts, repo: repo)
        await model.load()

        model.setBody("First\nSecond")

        #expect(await settle { model.sync.version == 2 })
        let call = (await repo.calls)[0]
        #expect(!call.isCreate)
        #expect(call.expectedVersion == 1)
        #expect(NoteDocument(content: call.snapshot.content)?.text == "First\nSecond")
        #expect(model.sync.content == call.snapshot.content)
        #expect(!model.isDirty)
        #expect(await settle { (await drafts.entries)["note-1"] == nil })
    }

    /// note-editor#AC-019
    @Test func editMadeWhileSavingIsSentAfterTheEarlierResponse() async {
        let repo = NECovSyncRepository(replies: [.saved(2), .saved(3)])
        let model = makeModel(repo: repo)
        await model.load()
        await repo.holdNextSave()

        model.setBody("First\nSecond")
        #expect(await settle { await repo.isHeld })
        model.setBody("First\nSecond\nThird")
        await repo.release()

        #expect(await settle { model.sync.version == 3 })
        let calls = await repo.calls
        #expect(calls.count == 2)
        #expect(calls[1].expectedVersion == 2)
        #expect(NoteDocument(content: calls[1].snapshot.content)?.text == "First\nSecond\nThird")
        #expect(model.state.body == "First\nSecond\nThird")
    }

    /// note-editor#AC-020
    @Test func failedSaveKeepsTheTextAndRetryReplaysTheSameSnapshot() async {
        let repo = NECovSyncRepository(replies: [.failure(.unavailable), .saved(2)])
        // The stored note still holds the earlier revision, so the replay is resent after its reconciliation read.
        let stored = NECovEditorNoteRepository(.success(
            EditorNote(id: "note-1", title: "Plan", rawContent: content, access: .full, version: 1)
        ))
        let model = makeModel(repo: repo, latest: stored)
        await model.load()

        model.setBody("First\nSecond")

        #expect(await settle { model.state.saveError })
        #expect(model.state.body == "First\nSecond")
        #expect(model.sync.sent != nil)
        model.retrySave()

        #expect(await settle { model.sync.version == 2 })
        let calls = await repo.calls
        #expect(calls.count == 2)
        #expect(calls[0].snapshot == calls[1].snapshot)
        #expect(calls[1].expectedVersion == 1)
        #expect(!model.state.saveError)
    }

    /// note-editor#AC-021
    @Test func sessionEndingDuringSaveReportsTheEndWithoutAnError() async {
        let ended = NECovCounter()
        let repo = NECovSyncRepository(replies: [.failure(.sessionEnded)])
        let model = makeModel(repo: repo, onSessionEnded: { ended.value += 1 })
        await model.load()

        model.setBody("First\nSecond")

        #expect(await settle { ended.value == 1 })
        #expect(!model.state.saveError)
        #expect(model.sync.version == 1)
    }

    /// note-editor#AC-021
    @Test func sessionChangingDuringSaveDropsTheResultQuietly() async {
        let ended = NECovCounter()
        let repo = NECovSyncRepository(replies: [.failure(.sessionChanged)])
        let model = makeModel(repo: repo, onSessionEnded: { ended.value += 1 })
        await model.load()

        model.setBody("First\nSecond")

        #expect(await settle { (await repo.calls).count == 1 })
        try? await Task.sleep(for: .milliseconds(100))
        #expect(ended.value == 0)
        #expect(!model.state.saveError)
    }

    // MARK: Conflicts

    /// note-editor#AC-025
    @Test func conflictStopsAutosaveAndKeepsTheDraftTextForRecovery() async {
        let repo = NECovSyncRepository(replies: [.conflict])
        let model = makeModel(repo: repo)
        await model.load()

        model.setBody("Local body")

        #expect(await settle { model.state.conflict == .dialog })
        #expect(model.state.draftText == DraftText(title: "Plan", body: "Local body"))
        #expect(model.sync.conflict)
        #expect(!model.editable)

        model.setBody("Ignored while the dialog is open")
        #expect(model.state.body == "Local body")
        #expect((await repo.calls).count == 1)
    }

    /// note-editor#AC-026 note-editor#AC-042
    @Test func latestVersionIsShownAndTheFirstEditAdoptsItWhileKeepingTheLosingDraft() async {
        let drafts = NECovDraftRepository()
        let repo = NECovSyncRepository(replies: [.conflict, .saved(4)])
        let latest = NECovEditorNoteRepository(.success(EditorNote(
            id: "note-1", title: "Server title", rawContent: necovDocument(["Server text"]), access: .full, version: 3
        )))
        let model = makeModel(drafts: drafts, repo: repo, latest: latest)
        await model.load()
        model.setBody("Local body")
        #expect(await settle { model.state.conflict == .dialog })

        model.viewLatest()

        #expect(await settle { model.state.conflict == .latest })
        #expect(model.state.title == "Server title")
        #expect(model.state.body == "Server text")
        #expect(model.editable)

        model.setBody("Merged by hand")

        #expect(await settle { model.sync.version == 4 })
        let calls = await repo.calls
        #expect(calls.last?.expectedVersion == 3)
        #expect(calls.last.flatMap { NoteDocument(content: $0.snapshot.content)?.text } == "Merged by hand")
        #expect(await drafts.archivedIDs == ["note-1"])
        #expect(model.sync.kept == nil)
        #expect(model.state.draftText == nil)
    }

    /// note-editor#AC-027
    @Test func unavailableLatestVersionKeepsTheDraftAndOffersRetry() async {
        let latest = NECovEditorNoteRepository(.failure(.unavailable))
        let repo = NECovSyncRepository(replies: [.conflict])
        let model = makeModel(repo: repo, latest: latest)
        await model.load()
        model.setBody("Local body")
        #expect(await settle { model.state.conflict == .dialog })

        model.viewLatest()

        #expect(await settle { model.state.conflict == .latestError })
        #expect(model.state.draftText == DraftText(title: "Plan", body: "Local body"))
        #expect(model.sync.conflict)
    }

    /// note-editor#AC-021
    @Test func sessionEndingWhileLoadingTheLatestVersionReportsTheEnd() async {
        let ended = NECovCounter()
        let latest = NECovEditorNoteRepository(.failure(.sessionEnded))
        let repo = NECovSyncRepository(replies: [.conflict])
        let model = makeModel(repo: repo, latest: latest, onSessionEnded: { ended.value += 1 })
        await model.load()
        model.setBody("Local body")
        #expect(await settle { model.state.conflict == .dialog })

        model.viewLatest()

        #expect(await settle { ended.value == 1 })
    }

    // MARK: Drafts and leaving

    /// note-editor#AC-022
    @Test func leavingWithUnsavedTextKeepsItInALocalDraftAndReturns() async {
        let drafts = NECovDraftRepository()
        let back = NECovCounter()
        let model = makeModel(drafts: drafts, onBack: { back.value += 1 })
        await model.load()
        model.setBody("First\nSecond")

        model.leave()

        #expect(await settle { back.value == 1 })
        #expect((await drafts.entries)["note-1"]?.body == "First\nSecond")
    }

    /// note-editor#AC-023
    @Test func restoredDraftWithAKnownBaseIsRecoveredAndSaved() async {
        let base = DraftSync(version: 1, title: "Plan", content: content)
        let draft = EditorDraft(title: "Plan", body: "First\nSecond", generation: 2, sync: base)
        let drafts = NECovDraftRepository(entries: ["note-1": draft])
        let repo = NECovSyncRepository(replies: [.saved(2)])
        let model = makeModel(drafts: drafts, repo: repo)

        await model.load()

        #expect(model.state.body == "First\nSecond")
        #expect(model.state.status == .saved)
        #expect(await settle { model.sync.version == 2 })
        let call = (await repo.calls)[0]
        #expect(call.expectedVersion == 1)
        #expect(NoteDocument(content: call.snapshot.content)?.text == "First\nSecond")
    }

    /// note-editor#AC-023
    @Test func restoredDraftWithoutAKnownBaseIsKeptAsAConflictAndNotSent() async {
        let draft = EditorDraft(title: "Draft title", body: "Draft body", generation: 2)
        let drafts = NECovDraftRepository(entries: ["note-1": draft])
        let repo = NECovSyncRepository()
        let model = makeModel(drafts: drafts, repo: repo)

        await model.load()

        #expect(model.state.title == "Draft title")
        #expect(model.state.conflict == .dialog)
        #expect(model.sync.conflict)
        try? await Task.sleep(for: .milliseconds(300))
        #expect((await repo.calls).isEmpty)
    }

    /// note-editor#AC-026
    @Test func savedNoteIsShownBesideAKeptConflictDraftThatHoldsNoEdits() async {
        let kept = DraftText(title: "Plan", body: "Old text")
        let base = DraftSync(version: 1, title: "Plan", content: content, kept: kept)
        let draft = EditorDraft(title: "Plan", body: "First", generation: 2, sync: base)
        let drafts = NECovDraftRepository(entries: ["note-1": draft])
        let model = makeModel(drafts: drafts, repo: NECovSyncRepository())

        await model.load()

        #expect(model.state.body == "First")
        #expect(model.sync.kept == kept)
        #expect(model.sync.version == 1)
    }

    /// Local draft storage failing on load leaves the editor in its load-error phase instead of showing stale text.
    @Test func draftLoadFailureShowsTheLoadError() async {
        let model = makeModel(drafts: NECovDraftRepository(loadFails: true))

        await model.load()

        #expect(model.state.phase == .loadError)
    }
}

extension NoteEditorSyncCoverageTests {
    @Test func editingAroundUnavailableFormulaPreservesItsPayloadDuringAutosave() async throws {
        let payload = #"{"type":"formula","source":"a \\ll b","unknown":{"large":12345678901234567890}}"#
        let raw = #"{"version":1,"blocks":[{"id":"a","type":"paragraph","children":[{"text":"Before "},"#
            + payload + #",{"text":" after"}],"checked":false}]}"#
        let document = try #require(NoteDocument(content: raw))
        let body = document.styledText
        let note = EditorInitialNote(
            id: "note-1", title: "Plan", body: body.text, access: .editable, isNew: false, isFavorite: false,
            version: 1, content: raw, bodyMarks: body.spans, bodyFormulas: body.formulas
        )
        let repo = NECovSyncRepository(replies: [.saved(2)])
        let model = makeModel(note: note, repo: repo)
        await model.load()
        #expect(model.state.body == body)
        model.setBody("Revised " + body.text)
        #expect(await settle { model.sync.version == 2 })
        let calls = await repo.calls
        #expect(calls.count == 1)
        #expect(calls[0].snapshot.content.contains(payload))
        #expect(NoteDocument(content: calls[0].snapshot.content)?.styledText == model.state.body)
        #expect(!model.isDirty)
    }
}
