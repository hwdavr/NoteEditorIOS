import Foundation
import Testing
@testable import NotesTakingAppiOS

/// Home search rules on the shipping HomeViewModel, with the repository replaced by the scripted double.
@MainActor
struct HomeSearchViewModelTests {
    /// Records the sessions the model reports as ended.
    final class EndedRecorder {
        var ended: [SessionIdentity] = []
    }

    let identity = SessionIdentity(subject: "fixture|account-one", generation: UUID())

    // home-tab#AC-043
    @Test func matchesKeepTheOrderOfTheSelectedList() async throws {
        // Arrange
        let model = try await loadedModel([
            note("charlie", "Plan charlie"),
            note("alpha", "Plan alpha"),
            note("other", "Shopping")
        ])

        // Act
        model.updateSearchQuery("plan")

        // Assert
        #expect(loadedIDs(model) == ["charlie", "alpha"])
    }

    // home-tab#AC-037
    @Test func blankQueryShowsTheWholeSelectedList() async throws {
        // Arrange
        let model = try await loadedModel([note("one", "Plan one"), note("two", "Shopping")])

        // Act
        model.updateSearchQuery("   ")

        // Assert
        #expect(loadedIDs(model) == ["one", "two"])
        #expect(!model.isSearching)
    }

    // home-tab#AC-038
    @Test func queryNarrowsEachFilterAndStaysInTheField() async throws {
        // Arrange
        let work = FolderPreview(id: "work", name: "Work", updatedAt: Date(timeIntervalSince1970: 0), noteCount: 1)
        let model = try await loadedModel(
            [
                note("work-plan", "Plan work", folders: ["work"]),
                note("home-plan", "Plan home"),
                note("home-list", "Shopping")
            ],
            folders: [work]
        )
        model.updateSearchQuery("plan")

        // Act
        model.selectFolder("work")
        let inWorkFilter = loadedIDs(model)
        model.selectFolder(nil)

        // Assert
        #expect(inWorkFilter == ["work-plan"])
        #expect(model.searchQuery == "plan")
        #expect(loadedIDs(model) == ["work-plan", "home-plan"])
    }

    // home-tab#AC-039
    @Test func queryIsKeptWhileFailedAndAppliesAfterRetry() async throws {
        // Arrange
        let repository = NoteTitleRepositoryDouble([
            .failure(.unavailable),
            .preview(HomePreview(folders: [], titles: [try note("plan", "Plan"), try note("list", "Shopping")]))
        ])
        let model = HomeViewModel(identity: identity, repository: repository, onSessionEnded: { _ in })
        model.loadIfNeeded()
        await settle(model)
        model.updateSearchQuery("plan")

        // Act
        #expect(model.state == .failed)
        model.retry()
        await settle(model)

        // Assert
        #expect(model.searchQuery == "plan")
        #expect(loadedIDs(model) == ["plan"])
    }

    // home-tab#AC-040
    @Test func sessionEndDiscardsTheQueryAndReportsTheSession() async throws {
        // Arrange
        let recorder = EndedRecorder()
        let repository = NoteTitleRepositoryDouble([.failure(.unavailable), .failure(.sessionEnded)])
        let model = HomeViewModel(
            identity: identity, repository: repository, onSessionEnded: { recorder.ended.append($0) })
        model.loadIfNeeded()
        await settle(model)
        model.updateSearchQuery("plan")

        // Act
        model.retry()
        await settle(model)

        // Assert
        #expect(model.searchQuery == "")
        #expect(recorder.ended == [identity])
    }

    private func note(_ id: String, _ title: String?, folders: Set<String> = []) throws -> NoteTitle {
        try #require(NoteTitle(id: id, title: title, folderIds: folders))
    }

    private func loadedModel(_ titles: [NoteTitle], folders: [FolderPreview] = []) async throws -> HomeViewModel {
        let model = HomeViewModel(
            identity: identity,
            repository: NoteTitleRepositoryDouble([.preview(HomePreview(folders: folders, titles: titles))]),
            onSessionEnded: { _ in }
        )
        model.loadIfNeeded()
        await settle(model)
        return model
    }

    private func loadedIDs(_ model: HomeViewModel) -> [String] {
        guard case .loaded(let items) = model.state else { return [] }
        return items.map(\.id)
    }
}
