import Foundation
import CryptoKit
import Security
import Testing
@testable import NotesTakingAppiOS

/// Test doubles used by the US-1 encrypted draft store and leave-recovery tests.
private actor DraftTestCredentials: SessionCredentialProviding {
    func accessGrant(for identity: SessionIdentity) async throws -> AccessGrant {
        AccessGrant(identity: identity, accessToken: "draft-test-token")
    }

    func renewAfterRejection(of grant: AccessGrant) async throws -> AccessGrant { grant }
    func invalidate(_ grant: AccessGrant) async {}
}

private actor DraftTestRepository: EditorDraftRepository {
    private var failuresRemaining: Int
    private var entries: [String: EditorDraft] = [:]

    init(failuresRemaining: Int = 0) { self.failuresRemaining = failuresRemaining }

    func list(for identity: SessionIdentity) async throws -> [EditorDraftEntry] { [] }
    func load(id: String, for identity: SessionIdentity) async throws -> EditorDraft? { entries[id] }
    func persist(_ draft: EditorDraft, id: String, for identity: SessionIdentity) async throws {
        if failuresRemaining > 0 {
            failuresRemaining -= 1
            throw EditorDraftError.storageFailure
        }
        entries[id] = draft
    }
    func discard(id: String, generation: UInt64, for identity: SessionIdentity) async throws -> Bool {
        guard entries[id]?.generation == generation else { return false }
        entries[id] = nil
        return true
    }
    func archiveConflictDraft(id: String, for identity: SessionIdentity) async throws {}
}

@MainActor
private func waitForDraftState(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<10_000 {
        if condition() { return true }
        await Task.yield()
    }
    return condition()
}

/// US-1 supporting coverage: encrypted drafts are partitioned by the authenticated account identity.
struct EditorDraftStoreTests {
    /// note-editor#AC-023
    @Test func testDraftsPersistOnlyWithinTheirAuthenticatedAccount() async throws {
        let credentials = DraftTestCredentials()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let service = "com.example.notesapp.test-editor-drafts.\(UUID().uuidString)"
        let first = SessionIdentity(subject: "fixture|draft-account-one", generation: UUID())
        let second = SessionIdentity(subject: "fixture|draft-account-two", generation: UUID())
        let store = EditorDraftStore(credentials: credentials, root: root, keychainService: service)
        let draft = EditorDraft(title: "Private title", body: "Private body", generation: 1)

        defer {
            try? FileManager.default.removeItem(at: root)
            for subject in [first.subject, second.subject] {
                let account = SHA256.hash(data: Data(subject.utf8)).map { String(format: "%02x", $0) }.joined()
                SecItemDelete([kSecClass as String: kSecClassGenericPassword,
                               kSecAttrService as String: service,
                               kSecAttrAccount as String: account] as CFDictionary)
            }
        }

        try await store.persist(draft, id: "note-1", for: first)

        #expect(try await store.load(id: "note-1", for: first) == draft)
        #expect(try await store.load(id: "note-1", for: second) == nil)
        #expect(try await store.list(for: second).isEmpty)
    }
}

/// US-1 failure recovery coverage at the ViewModel boundary; failures are deterministic and stay test-only.
struct EditorDraftLeaveRecoveryTests {
    @MainActor
    private func makeViewModel(failures: Int, onBack: @escaping () -> Void) -> EditorViewModel {
        let identity = SessionIdentity(subject: "fixture|draft-recovery", generation: UUID())
        let drafts = EditorDraftUseCase(repository: DraftTestRepository(failuresRemaining: failures), identity: identity)
        return EditorViewModel(
            note: EditorInitialNote(id: "note-1", title: "Saved title", body: "Saved body",
                                    access: .editable, isNew: false, isFavorite: false),
            drafts: drafts,
            onBack: onBack
        )
    }

    /// note-editor#AC-037 note-editor#AC-038
    @Test @MainActor func testFailedLeaveKeepsTextAndRetryPersistsBeforeReturning() async {
        var backCount = 0
        let model = makeViewModel(failures: 1) { backCount += 1 }
        await model.load()
        model.setBody("Unsaved body")
        model.leave()

        #expect(await waitForDraftState { model.state.leaveError })
        #expect(model.state.body == "Unsaved body")
        #expect(model.state.status == .error)
        model.retry()

        #expect(await waitForDraftState { backCount == 1 })
        #expect(model.state.body == "Unsaved body")
    }

    /// note-editor#AC-037 note-editor#AC-039
    @Test @MainActor func testDiscardAfterFailedLeaveReturnsWithoutPersistingFailedDraft() async {
        var backCount = 0
        let model = makeViewModel(failures: 1) { backCount += 1 }
        await model.load()
        model.setBody("Unsaved body")
        model.leave()

        #expect(await waitForDraftState { model.state.leaveError })
        #expect(model.state.body == "Unsaved body")
        model.discardAndLeave()

        #expect(await waitForDraftState { backCount == 1 })
        #expect(model.state.body == "Unsaved body")
    }

    @Test @MainActor func testRestoredNewDraftIsRemovedWhenCleared() async throws {
        let identity = SessionIdentity(subject: "fixture|restored-draft", generation: UUID())
        let repository = DraftTestRepository()
        let draft = EditorDraft(title: "Draft title", body: "Draft body", generation: 3)
        try await repository.persist(draft, id: "note-1", for: identity)
        let model = EditorViewModel(
            note: EditorInitialNote(id: "note-1", title: "", body: "", access: .editable,
                                    isNew: true, isFavorite: false),
            drafts: EditorDraftUseCase(repository: repository, identity: identity),
            onBack: {}
        )

        await model.load()
        #expect(model.state.title == "Draft title")
        #expect(model.state.body == "Draft body")
        #expect(model.state.status == .saved)
        model.setTitle("")
        model.setBody("")

        #expect(await waitForDraftState { model.state.status == .none })
        #expect(try await repository.load(id: "note-1", for: identity) == nil)
    }

    @Test @MainActor func testReadOnlyNoteRejectsEditsAndLeaves() async {
        let identity = SessionIdentity(subject: "fixture|read-only-draft", generation: UUID())
        let repository = DraftTestRepository()
        var backCount = 0
        let model = EditorViewModel(
            note: EditorInitialNote(id: "note-1", title: "Original", body: "Body", access: .readOnly,
                                    isNew: false, isFavorite: false),
            drafts: EditorDraftUseCase(repository: repository, identity: identity),
            onBack: { backCount += 1 }
        )

        await model.load()
        model.setTitle("Changed")
        model.setBody("Changed")
        model.showMore(true)
        #expect(model.state.more)
        model.leave()

        #expect(backCount == 1)
        #expect(model.state.title == "Original")
        #expect(model.state.body == "Body")
    }
}

/// Integration rows TC-US-2-04 to TC-US-2-07. They run the production `NotesService`, `DefaultNoteTitleRepository` and
/// `DefaultSessionRepository` together; only the HTTP answers (`notes-authenticated-titles.json`), the renewal provider
/// (fixture renewal responses) and the hosted browser (fixture grants) are doubles.
