import Foundation
import Testing
@testable import NotesTakingAppiOS

/// A save whose outcome is unknown is reconciled with the stored note before it is replayed
/// (note-editor AC-020, AC-025), through `SyncEditorNote` and the production `EditorViewModel`.
@MainActor
struct NoteEditorUnknownSaveTests {
    private let identity = SessionIdentity(subject: "fixture|editor-unknown-save", generation: UUID())
    private let content = necovDocument(["First"])

    private func makeModel(repo: NECovSyncRepository, stored: NECovEditorNoteRepository) -> EditorViewModel {
        let loader = LoadEditorNote(repository: stored, identity: identity)
        return EditorViewModel(
            note: EditorInitialNote(
                id: "note-1", title: "Plan", body: "First", access: .editable, isNew: false, isFavorite: false,
                version: 1, content: content
            ),
            drafts: EditorDraftUseCase(repository: NECovDraftRepository(), identity: identity),
            send: SyncEditorNote(repository: repo, load: loader, identity: identity),
            loader: loader,
            onSessionEnded: {},
            onSaved: {},
            formulaService: NativeFormulaService(), highlighter: FakeCodeHighlighter(), diagrams: .fake(), onBack: {}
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

    /// note-editor#AC-020 (unknown outcome: the first save was committed but its answer was lost)
    @Test func retryAcknowledgesAnUnknownSaveThatTheServiceAlreadyCommitted() async {
        let repo = NECovSyncRepository(replies: [.failure(.unavailable)])
        let stored = NECovEditorNoteRepository(.failure(.unavailable))
        let model = makeModel(repo: repo, stored: stored)
        await model.load()

        model.setBody("First\nSecond")
        #expect(await settle { model.state.saveError })
        let sent = (await repo.calls)[0].snapshot
        await stored.setResult(.success(
            EditorNote(id: "note-1", title: sent.title, rawContent: sent.content, access: .full, version: 2)
        ))
        model.retrySave()

        #expect(await settle { model.sync.version == 2 })
        #expect((await repo.calls).count == 1)
        #expect(model.sync.sent == nil)
        #expect(model.state.conflict == nil)
        #expect(!model.state.saveError)
    }

    /// note-editor#AC-020 note-editor#AC-025 (unknown outcome: another device saved in between)
    @Test func retryReportsAConflictWhenTheStoredNoteMovedOnWithOtherText() async {
        let repo = NECovSyncRepository(replies: [.failure(.unavailable)])
        let stored = NECovEditorNoteRepository(.failure(.unavailable))
        let model = makeModel(repo: repo, stored: stored)
        await model.load()

        model.setBody("First\nSecond")
        #expect(await settle { model.state.saveError })
        await stored.setResult(.success(EditorNote(
            id: "note-1", title: "Plan", rawContent: necovDocument(["Elsewhere"]), access: .full, version: 3
        )))
        model.retrySave()

        #expect(await settle { model.state.conflict == .dialog })
        #expect((await repo.calls).count == 1)
        #expect(model.sync.conflict)
    }

    /// note-editor#AC-020 (the reconciliation read itself fails, so nothing is resent or claimed saved)
    @Test func retryKeepsTheRequestPendingWhenTheReconciliationReadFails() async {
        let repo = NECovSyncRepository(replies: [.failure(.unavailable)])
        let model = makeModel(repo: repo, stored: NECovEditorNoteRepository(.failure(.unavailable)))
        await model.load()

        model.setBody("First\nSecond")
        #expect(await settle { model.state.saveError })
        model.retrySave()

        #expect(await settle { model.state.saveError })
        #expect((await repo.calls).count == 1)
        #expect(model.sync.sent != nil)
    }

    /// note-editor#AC-020 (a replayed save is compared with the stored note before it is resent)
    @Test func replayedSaveIsAcknowledgedResentOrConflictedByTheStoredNote() async throws {
        let snapshot = NoteSnapshot(title: "Plan", content: necovDocument(["First"]))
        func outcome(
            stored: EditorNote, replies: [NECovSyncRepository.Reply] = [.saved(6)]
        ) async throws -> (NoteSaveOutcome, Int) {
            let repository = NECovSyncRepository(replies: replies)
            let load = LoadEditorNote(repository: NECovEditorNoteRepository(.success(stored)), identity: identity)
            let sync = SyncEditorNote(repository: repository, load: load, identity: identity)
            let result = try await sync(id: "note-1", snapshot, expectedVersion: 4, replay: true)
            return (result, await repository.calls.count)
        }
        let committed = EditorNote(id: "note-1", title: "Plan", rawContent: snapshot.content, access: .full, version: 5)
        let unchanged = EditorNote(id: "note-1", title: "Plan", rawContent: "{}", access: .full, version: 4)
        let moved = EditorNote(id: "note-1", title: "Plan", rawContent: "{}", access: .full, version: 5)

        #expect(try await outcome(stored: committed) == (.saved(SavedNote(version: 5)), 0))
        #expect(try await outcome(stored: unchanged) == (.saved(SavedNote(version: 6)), 1))
        #expect(try await outcome(stored: moved) == (.conflict, 0))
    }
}
