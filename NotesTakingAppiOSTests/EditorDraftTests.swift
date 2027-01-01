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
        let repository = DraftTestRepository(failuresRemaining: failures)
        let drafts = EditorDraftUseCase(repository: repository, identity: identity)
        return EditorViewModel(
            note: EditorInitialNote(id: "note-1", title: "Saved title", body: "Saved body",
                                    access: .editable, isNew: false, isFavorite: false),
            drafts: drafts,
            formulaService: NativeFormulaService(), highlighter: FakeCodeHighlighter(),
            diagrams: .fake(), onBack: onBack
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
            formulaService: NativeFormulaService(), highlighter: FakeCodeHighlighter(), diagrams: .fake(), onBack: {}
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
            formulaService: NativeFormulaService(), highlighter: FakeCodeHighlighter(),
            diagrams: .fake(), onBack: { backCount += 1 }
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

/// US-1 editor status and loading (TC-US-1-AC-###) at the ViewModel and presentation boundary: status derivation and
/// precedence, the loading state, the one-shot announcements and draft cleanup. The accessibility post itself and the
/// shipped screen are covered by the XCUITest rows in EditorStateStructureTests.

/// Records the one-shot announcements the ViewModel emits; the screen forwards them to the accessibility API.
@MainActor
private final class EditorAnnouncementLog {
    private(set) var items: [EditorAnnouncement] = []
    func record(_ announcement: EditorAnnouncement) { items.append(announcement) }
}

@MainActor
private func makeStatusModel(
    access: EditorInitialNote.Access = .editable,
    drafts repository: NECovDraftRepository = NECovDraftRepository(),
    isNew: Bool = false
) -> EditorViewModel {
    let identity = SessionIdentity(subject: "fixture|editor-status", generation: UUID())
    let note = EditorInitialNote(id: "note-1", title: "Saved title", body: "Saved body",
                                 access: access, isNew: isNew, isFavorite: false)
    return EditorViewModel(note: note, drafts: EditorDraftUseCase(repository: repository, identity: identity),
                           formulaService: NativeFormulaService(), highlighter: FakeCodeHighlighter(),
                           diagrams: .fake(), onBack: {})
}

private func presentationInput(
    phase: EditorState.Phase = .ready,
    access: EditorInitialNote.Access = .editable,
    saveStatus: EditorState.SaveStatus = .none,
    conflict: EditorState.Conflict? = nil,
    keptDraft: Bool = false,
    leaveError: Bool = false,
    saveError: Bool = false,
    sheetOpen: Bool = false
) -> EditorPresentationInput {
    EditorPresentationInput(phase: phase, access: access, saveStatus: saveStatus, conflict: conflict,
                            keptDraft: keptDraft, leaveError: leaveError, saveError: saveError, sheetOpen: sheetOpen)
}

@Suite struct EditorDraftTests {
    /// note-editor#AC-103 TC-US-1-AC-103
    @Test func testSharedShimmerKeepsTheHomeSweepAndTiming() {
        #expect(ShimmerSpec.duration == 1.5)
        #expect(ShimmerSpec.minimumTravel == 100)
    }

    /// note-editor#AC-014 TC-US-1-AC-014
    @Test @MainActor func testReadOnlyNoteShowsReadOnlyStatusAndRefusesEdits() async {
        let repository = NECovDraftRepository()
        let model = makeStatusModel(access: .readOnly, drafts: repository)
        await model.load()
        model.setBody("Changed body")
        let persisted = await repository.persistCount
        #expect(model.topBarStatus == .readOnly)
        #expect(!model.showsDraftBanner)
        #expect(!model.editable)
        #expect(model.state.body == "Saved body")
        #expect(persisted == 0)
    }

    /// note-editor#AC-087 TC-US-1-AC-087
    @Test @MainActor func testLoadedNoteReplacesTheSkeletonWithTitleAndBodyTogether() async {
        let model = makeStatusModel()
        #expect(model.state.phase == .loading)
        await model.load()
        #expect(model.state.phase == .ready)
        #expect(model.state.title == "Saved title")
        #expect(model.state.body == "Saved body")
    }

    /// note-editor#AC-087 TC-US-1-AC-087
    @Test @MainActor func testFailedLoadShowsTheErrorWithoutAnyNoteText() async {
        let model = makeStatusModel(drafts: NECovDraftRepository(loadFails: true))
        await model.load()
        #expect(model.state.phase == .loadError)
        #expect(model.state.title.isEmpty)
        #expect(model.state.body.isEmpty)
    }

    /// note-editor#AC-106 TC-US-1-AC-106
    @Test @MainActor func testTitleIsNotInTheStateUntilTheNoteLoads() {
        let model = makeStatusModel()
        #expect(model.state.phase == .loading)
        #expect(model.state.title.isEmpty)
        #expect(model.state.body.isEmpty)
    }

    /// note-editor#AC-089 TC-US-1-AC-089
    @Test @MainActor func testPendingSyncShowsOnlyOnceTheDraftIsStored() async {
        let model = makeStatusModel(drafts: NECovDraftRepository(persistFailures: 1))
        await model.load()
        model.setBody("Edited body")
        await model.flush()
        #expect(model.topBarStatus != .pendingSync)
        model.setBody("Edited again")
        await model.flush()
        #expect(model.topBarStatus == .pendingSync)
    }

    /// note-editor#AC-093 TC-US-1-AC-093
    @Test @MainActor func testSavingShowsOnlyDuringTheWriteAndPendingSyncAfterIt() async {
        let model = makeStatusModel()
        await model.load()
        #expect(model.topBarStatus == .none)
        model.setBody("Edited body")
        #expect(model.topBarStatus == .saving)
        await model.flush()
        #expect(model.topBarStatus == .pendingSync)
    }

    /// note-editor#AC-095 TC-US-1-AC-095
    @Test @MainActor func testNoStatusForAnUntouchedNoteWhileLoadingAndAfterAFailedLoad() async {
        let loading = makeStatusModel()
        #expect(loading.topBarStatus == .none)
        await loading.load()
        #expect(loading.topBarStatus == .none)
        let failed = makeStatusModel(drafts: NECovDraftRepository(loadFails: true))
        await failed.load()
        #expect(failed.topBarStatus == .none)
        #expect(!failed.showsDraftBanner)
    }

    /// note-editor#AC-095 TC-US-1-AC-095
    @Test func testConflictRecoveryAndLoadingShowNoStatusInThePresentation() {
        let conflict = EditorPresentation(presentationInput(saveStatus: .writing, conflict: .dialog))
        #expect(conflict.status == .none)
        let loading = EditorPresentation(presentationInput(phase: .loading, saveStatus: .writing))
        #expect(loading.status == .none)
    }

    /// note-editor#AC-108 TC-US-1-AC-108
    @Test func testOneStatusAtATimeFollowsThePrecedence() {
        #expect(EditorPresentation(presentationInput(access: .readOnly, saveStatus: .writing)).status == .readOnly)
        let presentation = EditorPresentation(presentationInput(access: .unsupported, saveStatus: .saved))
        #expect(presentation.status == .editingUnavailable)
        #expect(EditorPresentation(presentationInput(saveStatus: .writing)).status == .saving)
        #expect(EditorPresentation(presentationInput(saveStatus: .saved)).status == .pendingSync)
        #expect(EditorPresentation(presentationInput(saveStatus: .none)).status == .none)
    }

    /// note-editor#AC-100 TC-US-1-AC-100
    @Test func testBannerAndDialogsSuppressTheDraftStatus() {
        let banner = EditorPresentation(presentationInput(saveStatus: .error))
        #expect(banner.showsBanner)
        #expect(banner.status == .none)
        #expect(EditorPresentation(presentationInput(saveStatus: .writing, saveError: true)).status == .none)
        #expect(EditorPresentation(presentationInput(saveStatus: .saved, leaveError: true)).status == .none)
        #expect(EditorPresentation(presentationInput(saveStatus: .saved, conflict: .dialog)).status == .none)
        #expect(EditorPresentation(presentationInput(saveStatus: .writing, sheetOpen: true)).status == .none)
    }

    /// note-editor#AC-100 TC-US-1-AC-100
    @Test @MainActor func testDraftStatusReturnsOnceTheMoreSheetCloses() async {
        let model = makeStatusModel()
        await model.load()
        model.showMore(true)
        model.setBody("Edited body")
        await model.flush()
        #expect(model.topBarStatus == .none)
        model.showMore(false)
        #expect(model.topBarStatus == .pendingSync)
    }

    /// note-editor#AC-094 TC-US-1-AC-094
    @Test @MainActor func testSettledStatusIsAnnouncedOnceAndSavingIsNot() async {
        let log = EditorAnnouncementLog()
        let model = makeStatusModel()
        model.onAnnouncement = { log.record($0) }
        await model.load()
        model.setBody("Edited body")
        #expect(log.items.isEmpty)
        await model.flush()
        model.showMore(true)
        model.showMore(false)
        #expect(log.items == [.status(.pendingSync)])
    }

    /// note-editor#AC-101 TC-US-1-AC-101
    @Test @MainActor func testDraftBannerIsAnnouncedOnceWhenItAppears() async {
        let log = EditorAnnouncementLog()
        let model = makeStatusModel(drafts: NECovDraftRepository(persistFailures: 1))
        model.onAnnouncement = { log.record($0) }
        await model.load()
        model.setBody("Edited body")
        await model.flush()
        model.showMore(true)
        model.showMore(false)
        #expect(model.showsDraftBanner)
        #expect(log.items == [.draftBanner])
    }

    /// note-editor#AC-109 TC-US-1-AC-109
    @Test @MainActor func testReadOnlyStatusIsAnnouncedOnceWhenItAppears() async {
        let log = EditorAnnouncementLog()
        let model = makeStatusModel(access: .readOnly)
        model.onAnnouncement = { log.record($0) }
        await model.load()
        model.showMore(true)
        model.showMore(false)
        #expect(log.items == [.status(.readOnly)])
    }

    /// note-editor#AC-024 TC-US-1-AC-024
    @Test @MainActor func testDraftCleanupRemovesOnlyTheExactSavedDraft() async {
        let repository = NECovDraftRepository(entries: [
            "note-1": EditorDraft(title: "Draft one", body: "", generation: 3, sync: nil),
            "note-2": EditorDraft(title: "Other", body: "Other body", generation: 1, sync: nil)
        ])
        let model = makeStatusModel(drafts: repository, isNew: true)
        await model.load()
        #expect(model.state.title == "Draft one")
        model.setTitle("")
        await model.flush()
        let first = await repository.entries["note-1"]
        let second = await repository.entries["note-2"]
        #expect(first == nil)
        #expect(second?.title == "Other")
    }

}

/// Integration rows TC-US-2-04 to TC-US-2-07. They run the production `NotesService`, `DefaultNoteTitleRepository` and
/// `DefaultSessionRepository` together; only the HTTP answers (`notes-authenticated-titles.json`), the renewal provider
/// (fixture renewal responses) and the hosted browser (fixture grants) are doubles.
