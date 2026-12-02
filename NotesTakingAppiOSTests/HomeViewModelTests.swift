import Foundation
import Testing
@testable import NotesTakingAppiOS

/// Scripted repository double: answers each `loadTitles` call with the next outcome and counts the calls.
final class NoteTitleRepositoryDouble: NoteTitleRepository, @unchecked Sendable {
    enum Outcome {
        case titles([NoteTitle])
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

        #expect(model.state == .empty)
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
}
