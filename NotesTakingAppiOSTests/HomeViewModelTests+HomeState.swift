import Foundation
import Testing
@testable import NotesTakingAppiOS

private actor SavedDraftRepository: EditorDraftRepository {
    private var entries: [EditorDraftEntry]

    init(entries: [EditorDraftEntry]) { self.entries = entries }

    func list(for identity: SessionIdentity) async throws -> [EditorDraftEntry] { entries }

    func load(id: String, for identity: SessionIdentity) async throws -> EditorDraft? {
        entries.first { $0.id == id }?.draft
    }

    func persist(_ draft: EditorDraft, id: String, for identity: SessionIdentity) async throws {
        entries.removeAll { $0.id == id }
        entries.append(EditorDraftEntry(id: id, draft: draft))
    }

    func discard(id: String, generation: UInt64, for identity: SessionIdentity) async throws -> Bool {
        guard let index = entries.firstIndex(where: { $0.id == id && $0.draft.generation == generation }) else {
            return false
        }
        entries.remove(at: index)
        return true
    }
    func archiveConflictDraft(id: String, for identity: SessionIdentity) async throws {}
}

@MainActor
extension HomeViewModelTests {
    @Test func testHomeShowsLoadedTitlesAndLabelsBlankTitles() async throws {
        let titled = try #require(NoteTitle(id: "note-1", title: "Groceries"))
        let untitled = try #require(NoteTitle(id: "note-2", title: nil))
        let repository = NoteTitleRepositoryDouble([.titles([titled, untitled])])
        let model = HomeViewModel(
            identity: identity,
            repository: repository,
            onSessionEnded: { _ in }
        )

        model.loadIfNeeded()
        await settle(model)

        #expect(model.state == .loaded([
            NoteTitleItem(id: "note-1", title: "Groceries"),
            NoteTitleItem(id: "note-2", title: String(localized: "home_untitled_note_label"))
        ]))
        #expect(repository.calls == 1)
    }

    @Test func testHomeWithoutNotesShowsTheEmptyState() async throws {
        let repository = NoteTitleRepositoryDouble([.titles([])])
        let model = HomeViewModel(
            identity: identity,
            repository: repository,
            onSessionEnded: { _ in }
        )

        model.loadIfNeeded()
        await settle(model)

        #expect(model.state == .loaded([]))
    }

    @Test func testHomeLoadIfNeededStartsOnlyOneLoadPerSession() async throws {
        let repository = NoteTitleRepositoryDouble([.titles([])])
        let model = HomeViewModel(
            identity: identity,
            repository: repository,
            onSessionEnded: { _ in }
        )

        model.loadIfNeeded()
        await settle(model)
        model.loadIfNeeded()
        await settle(model)

        #expect(repository.calls == 1)
    }

    @Test func testHomeRecoverableFailureOffersRetryThatLoadsAgain() async throws {
        let note = try #require(NoteTitle(id: "note-1", title: "Groceries"))
        let repository = NoteTitleRepositoryDouble([.failure(.unavailable), .titles([note])])
        let model = HomeViewModel(
            identity: identity,
            repository: repository,
            onSessionEnded: { _ in }
        )

        model.loadIfNeeded()
        await settle(model)
        #expect(model.state == .failed)

        model.retry()
        await settle(model)

        #expect(model.state == .loaded([NoteTitleItem(id: "note-1", title: "Groceries")]))
        #expect(repository.calls == 2)
    }

    // intent#SC-006
    @Test func testHomeRemoteFailureStillShowsRecoveredLocalDraft() async {
        let draftRepository = SavedDraftRepository(entries: [
            EditorDraftEntry(id: "draft-1", draft: EditorDraft(title: "Private notes", body: "Outline", generation: 1))
        ])
        let drafts = EditorDraftUseCase(repository: draftRepository, identity: identity)
        let repository = NoteTitleRepositoryDouble([.failure(.unavailable)])
        let model = HomeViewModel(
            identity: identity,
            repository: repository,
            drafts: drafts,
            onSessionEnded: { _ in }
        )

        model.loadIfNeeded()
        await settle(model)

        #expect(model.hasLoadError)
        #expect(model.state == .loaded([
            NoteTitleItem(id: "draft-1", title: "Private notes", body: "Outline", editable: true)
        ]))
        #expect(model.localDraftIDs == ["draft-1"])
        #expect(repository.calls == 1)
    }

    @Test func testHomeEndedSessionReturnsToIdleAndNotifiesTheOwner() async throws {
        let repository = NoteTitleRepositoryDouble([.failure(.sessionEnded)])
        var ended: [SessionIdentity] = []
        let model = HomeViewModel(
            identity: identity,
            repository: repository,
            onSessionEnded: { ended.append($0) }
        )

        model.loadIfNeeded()
        await settle(model)

        #expect(model.state == .idle)
        #expect(ended == [identity])
    }

    @Test func testHomeChangedSessionDropsTheResultQuietly() async throws {
        let repository = NoteTitleRepositoryDouble([.failure(.sessionChanged)])
        var ended: [SessionIdentity] = []
        let model = HomeViewModel(
            identity: identity,
            repository: repository,
            onSessionEnded: { ended.append($0) }
        )

        model.loadIfNeeded()
        await settle(model)

        #expect(model.state == .idle)
        #expect(ended.isEmpty)
    }

    @Test func testHomeRetryIsIgnoredUnlessTheLastLoadFailed() async throws {
        let note = try #require(NoteTitle(id: "note-1", title: "Groceries"))
        let repository = NoteTitleRepositoryDouble([.titles([note])])
        let model = HomeViewModel(
            identity: identity,
            repository: repository,
            onSessionEnded: { _ in }
        )

        model.loadIfNeeded()
        await settle(model)
        model.retry()
        await settle(model)

        #expect(repository.calls == 1)
        #expect(model.state == .loaded([NoteTitleItem(id: "note-1", title: "Groceries")]))
    }

    // home-tab AC-027
    @Test func testSelectingAFolderExposesItsName() async {
        let model = await loadedFolderModel()

        model.selectFolder("folder-1")

        #expect(model.selectedFolderName == "Work")
    }

    // home-tab AC-028
    @Test func testAllNotesExposesNoFolderName() async {
        let model = await loadedFolderModel()
        #expect(model.selectedFolderName == nil)

        model.selectFolder("folder-1")
        model.selectFolder(nil)

        #expect(model.selectedFolderName == nil)
    }

    // Fix Plan Decision 5: tapping the selected folder keeps it selected.
    @Test func testSelectingTheSelectedFolderKeepsItSelected() async throws {
        let model = try await loadedFilterModel()

        model.selectFolder("folder-1")
        model.selectFolder("folder-1")

        #expect(model.selectedFolderID == "folder-1")
        #expect(model.state == .loaded([NoteTitleItem(id: "filed", title: "Filed")]))
    }

    // Fix Plan Decision 1: the All Notes card keeps the total while a folder is selected.
    @Test func testAllNotesCountStaysTheTotalWhileAFolderIsSelected() async throws {
        let model = try await loadedFilterModel()

        model.selectFolder("folder-1")

        #expect(model.allNotesCount == 2)
        #expect(model.state == .loaded([NoteTitleItem(id: "filed", title: "Filed")]))
    }

    // Fix Plan Decision 5: a new load (retry after a failure) starts on All Notes with every note.
    @Test func testRetryAfterAFailedLoadSelectsAllNotes() async throws {
        let repository = NoteTitleRepositoryDouble([.failure(.unavailable), .preview(try filterPreview())])
        let model = HomeViewModel(
            identity: identity,
            repository: repository,
            onSessionEnded: { _ in }
        )
        model.loadIfNeeded()
        await settle(model)
        #expect(model.state == .failed)

        model.retry()
        await settle(model)

        #expect(model.selectedFolderID == nil)
        #expect(model.allNotesCount == 2)
        #expect(model.state == .loaded([
            NoteTitleItem(id: "filed", title: "Filed"),
            NoteTitleItem(id: "loose", title: "Loose")
        ]))
    }

    // A selection before the load finishes, or of a folder that is not on Home, changes nothing.
    @Test func testSelectingBeforeTheLoadOrAnUnknownFolderIsIgnored() async throws {
        let repository = NoteTitleRepositoryDouble([.preview(try filterPreview())])
        let model = HomeViewModel(
            identity: identity,
            repository: repository,
            onSessionEnded: { _ in }
        )

        model.selectFolder("folder-1")
        #expect(model.selectedFolderID == nil)
        #expect(model.state == .idle)
        model.loadIfNeeded()
        await settle(model)
        model.selectFolder("not-on-home")

        #expect(model.selectedFolderID == nil)
        #expect(model.state == .loaded([
            NoteTitleItem(id: "filed", title: "Filed"),
            NoteTitleItem(id: "loose", title: "Loose")
        ]))
    }

    private func filterPreview() throws -> HomePreview {
        let filed = try #require(NoteTitle(id: "filed", title: "Filed", folderIds: ["folder-1"]))
        let loose = try #require(NoteTitle(id: "loose", title: "Loose"))
        let updatedAt = Date(timeIntervalSince1970: 1)
        let folder = FolderPreview(id: "folder-1", name: "Work", updatedAt: updatedAt, noteCount: 1)
        return HomePreview(folders: [folder], titles: [filed, loose])
    }

    private func loadedFilterModel() async throws -> HomeViewModel {
        let repository = NoteTitleRepositoryDouble([.preview(try filterPreview())])
        let model = HomeViewModel(
            identity: identity,
            repository: repository,
            onSessionEnded: { _ in }
        )
        model.loadIfNeeded()
        await settle(model)
        return model
    }

    private func loadedFolderModel() async -> HomeViewModel {
        let updatedAt = Date(timeIntervalSince1970: 1)
        let folder = FolderPreview(id: "folder-1", name: "Work", updatedAt: updatedAt, noteCount: 0)
        let repository = NoteTitleRepositoryDouble([.preview(HomePreview(folders: [folder], titles: []))])
        let model = HomeViewModel(
            identity: identity,
            repository: repository,
            onSessionEnded: { _ in }
        )
        model.loadIfNeeded()
        await settle(model)
        return model
    }
}
