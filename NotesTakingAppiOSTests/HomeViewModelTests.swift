import Foundation
import Testing
@testable import NotesTakingAppiOS

/// Scripted repository double: answers each `loadTitles` call with the next outcome and counts the calls.
final class NoteTitleRepositoryDouble: NoteTitleRepository, @unchecked Sendable {
    enum Outcome {
        case titles([NoteTitle])
        case preview(HomePreview)
        case failure(NoteTitleError)
    }

    private let lock = NSLock()
    private var outcomes: [Outcome]
    private var count = 0

    init(_ outcomes: [Outcome]) {
        self.outcomes = outcomes
    }

    var calls: Int { lock.withLock { count } }

    func loadTitles(for identity: SessionIdentity) async throws -> [NoteTitle] {
        let next: Outcome = lock.withLock { () -> Outcome in
            count += 1
            return outcomes.isEmpty ? .failure(.unavailable) : outcomes.removeFirst()
        }
        switch next {
        case .titles(let titles): return titles
        case .preview(let preview): return preview.titles
        case .failure(let error): throw error
        }
    }

    func loadHome(for identity: SessionIdentity) async throws -> HomePreview {
        let next: Outcome = lock.withLock {
            count += 1
            return outcomes.isEmpty ? .failure(.unavailable) : outcomes.removeFirst()
        }
        switch next {
        case .titles(let titles): return HomePreview(folders: [], titles: titles)
        case .preview(let preview): return preview
        case .failure(let error): throw error
        }
    }
}

/// Lets the model's load task run to its result without sleeping: yields until the state leaves `.loading`.
@MainActor
private func settle(_ model: HomeViewModel) async {
    for _ in 0..<10_000 where model.state == .loading {
        await Task.yield()
    }
}

@MainActor
struct HomeViewModelTests {
    private let identity = SessionIdentity(subject: "fixture|account-one", generation: UUID())

    @Test func sharedLoading() async {
        let repository = NoteTitleRepositoryDouble([.preview(HomePreview(folders: [], titles: []))])
        let model = HomeViewModel(identity: identity, repository: repository, onSessionEnded: { _ in })

        model.loadIfNeeded()

        #expect(model.state == .loading)
        await settle(model)
        #expect(repository.calls == 1)
    }

    @Test func sameSharedLoading() async {
        let repository = NoteTitleRepositoryDouble([.preview(HomePreview(folders: [], titles: []))])
        let model = HomeViewModel(identity: identity, repository: repository, onSessionEnded: { _ in })

        model.loadIfNeeded()

        #expect(model.state == .loading)
        await settle(model)
        #expect(repository.calls == 1)
    }

    @Test func allNotePreviews() async throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        let mock = try #require((scenario.json["apiMocks"] as? [[String: Any]])?.first)
        let response = try #require(mock["response"] as? [[String: Any]])
        let dtos = try response.map { item -> NoteItemDTO in
            let data = try JSONSerialization.data(withJSONObject: item)
            return try JSONDecoder().decode(NoteItemDTO.self, from: data)
        }
        let expected = DefaultNoteTitleRepository.mapHome(dtos)
        let model = HomeViewModel(
            identity: identity,
            repository: NoteTitleRepositoryDouble([.preview(expected)]),
            onSessionEnded: { _ in }
        )

        model.loadIfNeeded()
        await settle(model)

        #expect(model.state == .loaded([
            NoteTitleItem(id: "note-1", title: "Direct", body: "Direct body"),
            NoteTitleItem(id: "note-2", title: "Nested", body: "Nested body")
        ]))
        #expect(model.folders.map(\.name) == ["Empty", "Projects", "Plans"])
        #expect(model.state != .loaded([NoteTitleItem(id: "root", title: "Projects")]))
    }

    @Test func noNotes() async {
        let model = HomeViewModel(
            identity: identity,
            repository: NoteTitleRepositoryDouble([.preview(HomePreview(folders: [], titles: []))]),
            onSessionEnded: { _ in }
        )

        model.loadIfNeeded()
        await settle(model)

        #expect(model.state == .loaded([]))
    }

    @Test func retrySharedLoad() async throws {
        let note = try #require(NoteTitle(id: "note-1", title: "Groceries", body: "Milk, eggs, bread"))
        let folder = FolderPreview(id: "folder-1", name: "Work", updatedAt: Date(timeIntervalSince1970: 0), noteCount: 1)
        let repository = NoteTitleRepositoryDouble([
            .failure(.unavailable),
            .preview(HomePreview(folders: [folder], titles: [note]))
        ])
        let model = HomeViewModel(identity: identity, repository: repository, onSessionEnded: { _ in })

        model.loadIfNeeded()
        await settle(model)
        #expect(model.state == .failed)
        model.retry()
        await settle(model)

        #expect(model.state == .loaded([NoteTitleItem(id: "note-1", title: "Groceries", body: "Milk, eggs, bread")]))
        #expect(model.folders == [folder])
        #expect(repository.calls == 2)
    }

    @Test func sessionChangeRejectsStale() async {
        let repository = NoteTitleRepositoryDouble([.failure(.sessionChanged)])
        var ended: [SessionIdentity] = []
        let model = HomeViewModel(identity: identity, repository: repository, onSessionEnded: { ended.append($0) })

        model.loadIfNeeded()
        await settle(model)

        #expect(model.state == .idle)
        #expect(ended.isEmpty)
        #expect(repository.calls == 1)
    }

    @Test func emptyBody() async throws {
        let title = try #require(NoteTitle(id: "note-empty-body", title: "Empty body", body: ""))
        let model = HomeViewModel(
            identity: identity,
            repository: NoteTitleRepositoryDouble([.titles([title])]),
            onSessionEnded: { _ in }
        )

        model.loadIfNeeded()
        await settle(model)

        #expect(model.state == .loaded([NoteTitleItem(id: title.id, title: "Empty body", body: "")]))
    }

    @Test func blankTitle() async throws {
        let title = try #require(NoteTitle(id: "note-blank-title", title: "   ", body: "Body"))
        let model = HomeViewModel(
            identity: identity,
            repository: NoteTitleRepositoryDouble([.titles([title])]),
            onSessionEnded: { _ in }
        )

        model.loadIfNeeded()
        await settle(model)

        #expect(model.state == .loaded([
            NoteTitleItem(id: "note-blank-title", title: String(localized: "home_untitled_note_label"), body: "Body")
        ]))
    }

    @Test func foldersNewestFirst() async throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        let apiMock = try #require((scenario.json["apiMocks"] as? [[String: Any]])?.first)
        let items = try #require(apiMock["response"] as? [[String: Any]])
        let dtos = try items.map { item -> NoteItemDTO in
            let data = try JSONSerialization.data(withJSONObject: item)
            return try JSONDecoder().decode(NoteItemDTO.self, from: data)
        }
        let preview = DefaultNoteTitleRepository.mapHome(dtos)
        let model = HomeViewModel(
            identity: identity,
            repository: NoteTitleRepositoryDouble([.preview(preview)]),
            onSessionEnded: { _ in }
        )

        model.loadIfNeeded()
        await settle(model)

        #expect(model.folders.map(\.name) == ["Empty", "Projects", "Plans"])
        #expect(model.folders.map(\.updatedAt) == preview.folders.map(\.updatedAt))
        let singularCount = String.localizedStringWithFormat(String(localized: "home_folder_note_count"), 1)
        let pluralCount = String.localizedStringWithFormat(String(localized: "home_folder_note_count"), 2)
        #expect(singularCount == "1 note")
        #expect(pluralCount == "2 notes")
    }

    @Test func noFolders() async {
        let model = HomeViewModel(
            identity: identity,
            repository: NoteTitleRepositoryDouble([.preview(HomePreview(folders: [], titles: []))]),
            onSessionEnded: { _ in }
        )

        model.loadIfNeeded()
        await settle(model)

        #expect(model.folders.isEmpty)
        #expect(model.state == .loaded([]))
        #expect(String(localized: "home_no_folders_label") == "No folders yet.")
    }

    @Test func sharedFailure() async {
        let model = HomeViewModel(
            identity: identity,
            repository: NoteTitleRepositoryDouble([.failure(.unavailable)]),
            onSessionEnded: { _ in }
        )

        model.loadIfNeeded()
        await settle(model)

        #expect(model.state == .failed)
    }

    @Test func recursiveCounts() async throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        let apiMock = try #require((scenario.json["apiMocks"] as? [[String: Any]])?.first)
        let items = try #require(apiMock["response"] as? [[String: Any]])
        let dtos = try items.map { item -> NoteItemDTO in
            let data = try JSONSerialization.data(withJSONObject: item)
            return try JSONDecoder().decode(NoteItemDTO.self, from: data)
        }
        let expected = DefaultNoteTitleRepository.mapHome(dtos)

        #expect(expected.folders.map(\.id) == ["empty", "root", "nested"])
        #expect(expected.folders.map(\.noteCount) == [0, 2, 1])
        #expect(expected.titles.map(\.id) == ["note-1", "note-2"])
    }

    @Test func zeroCount() async throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        let apiMock = try #require((scenario.json["apiMocks"] as? [[String: Any]])?.first)
        let items = try #require(apiMock["response"] as? [[String: Any]])
        let dtos = try items.map { item -> NoteItemDTO in
            let data = try JSONSerialization.data(withJSONObject: item)
            return try JSONDecoder().decode(NoteItemDTO.self, from: data)
        }
        let emptyFolder = try #require(DefaultNoteTitleRepository.mapHome(dtos).folders.first { $0.id == "empty" })
        let model = HomeViewModel(
            identity: identity,
            repository: NoteTitleRepositoryDouble([.preview(HomePreview(folders: [emptyFolder], titles: []))]),
            onSessionEnded: { _ in }
        )

        model.loadIfNeeded()
        await settle(model)

        #expect(model.folders.map(\.noteCount) == [0])
        let zeroCount = String.localizedStringWithFormat(String(localized: "home_folder_note_count"), 0)
        #expect(zeroCount == "0 notes")
    }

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
