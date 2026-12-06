import Foundation
import Testing
@testable import NotesTakingAppiOS

@MainActor
extension HomeViewModelTests {
    @Test func testHomeShowsLoadedTitlesAndLabelsBlankTitles() async throws {
        let titled = try #require(NoteTitle(id: "note-1", title: "Groceries"))
        let untitled = try #require(NoteTitle(id: "note-2", title: nil))
        let repository = NoteTitleRepositoryDouble([.titles([titled, untitled])])
        let model = HomeViewModel(identity: identity, repository: repository, onSessionEnded: { _ in })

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
        let model = HomeViewModel(identity: identity, repository: repository, onSessionEnded: { _ in })

        model.loadIfNeeded()
        await settle(model)

        #expect(model.state == .loaded([]))
    }

    @Test func testHomeLoadIfNeededStartsOnlyOneLoadPerSession() async throws {
        let repository = NoteTitleRepositoryDouble([.titles([])])
        let model = HomeViewModel(identity: identity, repository: repository, onSessionEnded: { _ in })

        model.loadIfNeeded()
        await settle(model)
        model.loadIfNeeded()
        await settle(model)

        #expect(repository.calls == 1)
    }

    @Test func testHomeRecoverableFailureOffersRetryThatLoadsAgain() async throws {
        let note = try #require(NoteTitle(id: "note-1", title: "Groceries"))
        let repository = NoteTitleRepositoryDouble([.failure(.unavailable), .titles([note])])
        let model = HomeViewModel(identity: identity, repository: repository, onSessionEnded: { _ in })

        model.loadIfNeeded()
        await settle(model)
        #expect(model.state == .failed)

        model.retry()
        await settle(model)

        #expect(model.state == .loaded([NoteTitleItem(id: "note-1", title: "Groceries")]))
        #expect(repository.calls == 2)
    }

    @Test func testHomeEndedSessionReturnsToIdleAndNotifiesTheOwner() async throws {
        let repository = NoteTitleRepositoryDouble([.failure(.sessionEnded)])
        var ended: [SessionIdentity] = []
        let model = HomeViewModel(identity: identity, repository: repository, onSessionEnded: { ended.append($0) })

        model.loadIfNeeded()
        await settle(model)

        #expect(model.state == .idle)
        #expect(ended == [identity])
    }

    @Test func testHomeChangedSessionDropsTheResultQuietly() async throws {
        let repository = NoteTitleRepositoryDouble([.failure(.sessionChanged)])
        var ended: [SessionIdentity] = []
        let model = HomeViewModel(identity: identity, repository: repository, onSessionEnded: { ended.append($0) })

        model.loadIfNeeded()
        await settle(model)

        #expect(model.state == .idle)
        #expect(ended.isEmpty)
    }

    @Test func testHomeRetryIsIgnoredUnlessTheLastLoadFailed() async throws {
        let note = try #require(NoteTitle(id: "note-1", title: "Groceries"))
        let repository = NoteTitleRepositoryDouble([.titles([note])])
        let model = HomeViewModel(identity: identity, repository: repository, onSessionEnded: { _ in })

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

    private func loadedFolderModel() async -> HomeViewModel {
        let updatedAt = Date(timeIntervalSince1970: 1)
        let folder = FolderPreview(id: "folder-1", name: "Work", updatedAt: updatedAt, noteCount: 0)
        let repository = NoteTitleRepositoryDouble([.preview(HomePreview(folders: [folder], titles: []))])
        let model = HomeViewModel(identity: identity, repository: repository, onSessionEnded: { _ in })
        model.loadIfNeeded()
        await settle(model)
        return model
    }
}
