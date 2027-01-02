import Foundation
import Testing
@testable import NotesTakingAppiOS

/// A bookmark through the local draft, a restart, a failed save and a conflict.
@MainActor
struct BookmarkRecoveryTests {
    private let identity = SessionIdentity(subject: "fixture|bookmark-recovery", generation: UUID())
    private let content = #"{"version":1,"blocks":[{"id":"p1","type":"paragraph","children":[{"text":"one","#
        + #""marks":[]}],"checked":false}]}"#

    private func makeModel(
        drafts: any EditorDraftRepository, sync: NECovSyncRepository? = nil, latestVersion: Int64 = 7
    ) async throws -> EditorViewModel {
        let document = try #require(NoteDocument(content: content))
        let note = EditorInitialNote(
            id: "note-1", title: "Plan", body: document.text, access: .editable, isNew: false, isFavorite: false,
            version: 1, content: content
        )
        let loader = LoadEditorNote(
            repository: NECovEditorNoteRepository(.success(EditorNote(
                id: "note-1", title: "Plan", rawContent: content, access: .full, version: latestVersion
            ))),
            identity: identity
        )
        let model = EditorViewModel(
            note: note, drafts: EditorDraftUseCase(repository: drafts, identity: identity),
            send: sync.map { SyncEditorNote(repository: $0, load: loader, identity: identity) }, loader: loader,
            formulaService: NativeFormulaService(), highlighter: FakeCodeHighlighter(), diagrams: .fake(),
            onBack: {}
        )
        await model.load()
        return model
    }

    private func add(_ model: EditorViewModel) {
        model.addBookmark()
        model.setBookmarkDraft("https://example.com/guide")
        model.saveBookmark()
    }

    private func settle(_ condition: () async -> Bool) async -> Bool {
        for _ in 0..<1_000 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return await condition()
    }

    /// TC-US-1-04. web-bookmarks#AC-021
    @Test func aBookmarkSurvivesARestartOfTheStoredDraft() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let service = "com.example.notesapp.test-bookmark-drafts.\(UUID().uuidString)"
        let credentials = NECovCredentials(token: "draft-token")
        let first = try await makeModel(drafts: EditorDraftStore(credentials: credentials, root: root,
                                                                 keychainService: service))
        add(first)
        #expect(await first.flush())

        let restarted = try await makeModel(drafts: EditorDraftStore(credentials: credentials, root: root,
                                                                     keychainService: service))
        #expect(restarted.state.body == first.state.body)
        #expect(restarted.state.body.codes.first?.bookmark?.title == "example.com")
    }

    /// TC-US-1-04. web-bookmarks#AC-021
    @Test func aStoredDraftWithABrokenBookmarkFailsClosed() throws {
        let draft = #"{"title":"t","body":"not an address","bodyBookmarks":[{"id":"b1","start":0,"end":14,"#
            + #""title":"x"}]}"#
        #expect(throws: (any Error).self) { try JSONDecoder().decode(DraftText.self, from: Data(draft.utf8)) }
        let older = try JSONDecoder().decode(DraftText.self, from: Data(#"{"title":"t","body":"b"}"#.utf8))
        #expect(older.bodyCodes.isEmpty)
    }

    /// TC-US-1-04. web-bookmarks#AC-022
    @Test func aFailedSaveKeepsTheBookmarkAndSendsItAgain() async throws {
        let drafts = NECovDraftRepository()
        let sync = NECovSyncRepository(replies: [.failure(.unavailable), .saved(2)])
        let model = try await makeModel(drafts: drafts, sync: sync, latestVersion: 1)

        add(model)
        #expect(await settle { await sync.calls.count == 1 && model.state.saveError })
        #expect(await drafts.entries["note-1"]?.styledBody.codes.count == 1)
        model.retrySave()
        #expect(await settle { await sync.calls.count == 2 })

        let sent = await sync.calls.map(\.snapshot.content)
        #expect(sent.first == sent.last)
        #expect(sent.last?.contains(#""type":"web_bookmark""#) == true)
        #expect(sent.last?.contains(#""url":"https://example.com/guide""#) == true)
    }

    /// TC-US-1-04. web-bookmarks#AC-023
    @Test func aConflictingDraftKeepsItsCardAndCopiesItsAddress() async throws {
        let sync = NECovSyncRepository(replies: [.conflict])
        let model = try await makeModel(drafts: NECovDraftRepository(), sync: sync)

        add(model)
        #expect(await settle { model.state.conflict == .dialog })
        model.viewDraft()

        #expect(model.shownBody.codes.first?.bookmark != nil)
        #expect(model.state.draftText?.copyText == "one\nhttps://example.com/guide")
        model.viewLatest()
        #expect(await settle { model.state.conflict == .latest })
        #expect(model.state.body.text == "one")
    }
}
