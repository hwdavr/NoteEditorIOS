import Foundation
import Testing
@testable import NotesTakingAppiOS

/// Answers each load with the next scripted outcome. `hold` keeps every answer in flight until `release`.
final class CollectionsRepositoryDouble: CollectionsRepository, @unchecked Sendable {
    private let lock = NSLock()
    private var outcomes: [Result<NoteCollections, NoteTitleError>]
    private var count = 0
    private var held = false

    init(_ outcomes: [Result<NoteCollections, NoteTitleError>], hold: Bool = false) {
        self.outcomes = outcomes
        held = hold
    }

    struct Create: Equatable {
        let isFolder: Bool
        let parentId: String?
        let name: String
        let sortKey: String
    }

    private var created: [Create] = []
    private var createOutcomes: [Result<Void, NoteTitleError>] = []
    private var createHeld = false

    var calls: Int { lock.withLock { count } }

    var creates: [Create] { lock.withLock { created } }

    /// Scripts the next create answers; `hold` keeps each in flight until `releaseCreate`.
    func scriptCreates(_ outcomes: [Result<Void, NoteTitleError>], hold: Bool = false) {
        lock.withLock {
            createOutcomes = outcomes
            createHeld = hold
        }
    }

    func releaseCreate() { lock.withLock { createHeld = false } }

    func createItem(
        isFolder: Bool,
        parentId: String?,
        name: String,
        sortKey: String,
        for identity: SessionIdentity
    ) async throws {
        let outcome: Result<Void, NoteTitleError> = lock.withLock {
            created.append(Create(isFolder: isFolder, parentId: parentId, name: name, sortKey: sortKey))
            return createOutcomes.isEmpty ? .success(()) : createOutcomes.removeFirst()
        }
        while lock.withLock({ createHeld }) { await Task.yield() }
        try outcome.get()
    }

    func release() { lock.withLock { held = false } }

    func loadCollections(for identity: SessionIdentity) async throws -> NoteCollections {
        let outcome: Result<NoteCollections, NoteTitleError> = lock.withLock {
            count += 1
            return outcomes.isEmpty ? .failure(.unavailable) : outcomes.removeFirst()
        }
        while lock.withLock({ held }) { await Task.yield() }
        return try outcome.get()
    }
}

@MainActor
struct FoldersViewModelTests {
    private let identity = SessionIdentity(subject: "fixture|account-one", generation: UUID())
    private let one = NoteCollections(allNotes: [CollectionItem(id: "a", kind: .note(preview: nil), name: "A")])

    private func model(
        _ repository: CollectionsRepository,
        ended: EndedSessionBox = EndedSessionBox()
    ) -> FoldersViewModel {
        FoldersViewModel(identity: identity, repository: repository, onSessionEnded: { ended.record($0) })
    }

    private func item(_ id: String, type: String = "note", name: String, updatedAt: String? = nil) -> NoteItemDTO {
        NoteItemDTO(id: id, type: type, name: name, parentId: nil, updatedAt: updatedAt, deletedAt: nil)
    }

    private func settle(_ condition: () -> Bool) async {
        for _ in 0..<10_000 where !condition() { await Task.yield() }
    }

    /// AC-013 / AC-018: one `includeDeleted=true` request feeds the three collections of the shared fixture.
    @Test func testCountsPerCollection() async throws {
        let scenario = try SharedScenario.load("folder-collections-items.json")
        let mock = try #require((scenario.json["apiMocks"] as? [[String: Any]])?.first)
        let body = try JSONSerialization.data(withJSONObject: try #require(mock["response"]))
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let account = try accountResult("authorizationCodeGrant", in: grants)
        let (service, script) = try makeNotesService([
            .init(authorization: account.credentials.accessToken, status: 200, body: body, hold: false)
        ])
        let (session, signedInIdentity) = try await signedIn(account, renewer: nil)
        let repository = DefaultCollectionsRepository(service: service, credentials: session)
        let model = FoldersViewModel(identity: signedInIdentity, repository: repository, onSessionEnded: { _ in })

        model.shown()
        for _ in 0..<500 where model.state == .loading { try await Task.sleep(for: .milliseconds(10)) }

        guard case .loaded(let collections) = model.state else {
            Issue.record("collections did not load: \(model.state)")
            return
        }
        #expect(script.requestReceipts.map(\.query) == ["includeDeleted=true"])
        #expect(Set(collections.allNotes.map(\.id)) == ["note-trip", "note-untitled"])
        #expect(Set(collections.favorites.map(\.id)) == ["note-trip", "folder-travel"])
        #expect(Set(collections.archive.map(\.id)) == ["note-old", "folder-old"])
        let trip = try #require(collections.allNotes.first { $0.id == "note-trip" })
        #expect(trip.kind == .note(preview: "Day 1: arrive and check in."))
        #expect(collections.allNotes.first { $0.id == "note-untitled" }?.name == nil)
        #expect(collections.favorites.first { $0.id == "folder-travel" }?.kind == .folder)
    }

    @Test func mappingDropsUnusableItemsAndOrdersNewestFirst() {
        let items = [
            item("old", name: "Old", updatedAt: "2026-01-01T00:00:00Z"),
            item("new", name: "New", updatedAt: "2026-02-01T00:00:00.000Z"),
            item("new", name: "Repeated", updatedAt: "2026-03-01T00:00:00Z"),
            item(" ", name: "Blank id"),
            item("other", type: "drawing", name: "Unknown type"),
            item("undated", name: "Undated")
        ]

        let collections = DefaultCollectionsRepository.map(items)

        #expect(collections.allNotes.map(\.id) == ["new", "old", "undated"])
        #expect(collections.favorites.isEmpty)
        #expect(collections.archive.isEmpty)
    }

    /// AC-014: while loading there is no count and a collection cannot be opened.
    @Test func testLoadingState() async {
        let repository = CollectionsRepositoryDouble([.success(one)], hold: true)
        let model = model(repository)

        model.shown()
        await settle { repository.calls == 1 }
        model.open(.allNotes)

        #expect(model.state == .loading)
        #expect(model.openCollection == nil)
        repository.release()
        await settle { model.state != .loading }
        model.open(.allNotes)
        #expect(model.openCollection == .allNotes)
        model.close()
        #expect(model.openCollection == nil)
    }

    /// AC-015: a failed load can be retried, and nothing opens until it succeeds.
    @Test func testFailureAndRetry() async {
        let repository = CollectionsRepositoryDouble([.failure(.unavailable), .success(one)])
        let model = model(repository)

        model.shown()
        await settle { model.state == .failed }
        model.open(.allNotes)
        #expect(model.openCollection == nil)

        model.retry()
        await settle { model.state == .loaded(one) }
        #expect(repository.calls == 2)
        model.retry()
        #expect(repository.calls == 2, "retry reloads only after a failure")
    }

    /// AC-016: leaving discards the content and showing the tab again loads it afresh, on the tiles.
    @Test func testReloadsOnOpen() async {
        let repository = CollectionsRepositoryDouble([.success(one), .success(NoteCollections())])
        let model = model(repository)

        model.shown()
        model.shown()
        await settle { model.state == .loaded(one) }
        model.open(.allNotes)
        #expect(repository.calls == 1)

        model.hidden()
        #expect(model.state == .loading)
        #expect(model.openCollection == nil)
        model.shown()
        await settle { model.state == .loaded(NoteCollections()) }
        #expect(repository.calls == 2)
    }

    /// AC-017: an ended or replaced session never shows content, and a late answer is ignored.
    @Test func testSessionChangeDiscards() async {
        let ended = EndedSessionBox()
        let endedModel = model(CollectionsRepositoryDouble([.failure(.sessionEnded)]), ended: ended)
        endedModel.shown()
        await settle { ended.count == 1 }
        #expect(ended.count == 1)
        #expect(endedModel.state == .loading)

        let changed = CollectionsRepositoryDouble([.failure(.sessionChanged)])
        let changedModel = model(changed, ended: ended)
        changedModel.shown()
        await settle { changed.calls == 1 }
        for _ in 0..<100 { await Task.yield() }
        #expect(changedModel.state == .loading)
        #expect(ended.count == 1)

        let late = CollectionsRepositoryDouble([.success(one)], hold: true)
        let lateModel = model(late)
        lateModel.shown()
        await settle { late.calls == 1 }
        lateModel.hidden()
        late.release()
        for _ in 0..<100 { await Task.yield() }
        #expect(lateModel.state == .loading)
    }

    @Test func rejectedRenewalEndsTheSession() async throws {
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let account = try accountResult("authorizationCodeGrant", in: grants)
        let (service, _) = try makeNotesService([
            .init(authorization: account.credentials.accessToken, status: 401, body: Data(), hold: false)
        ])
        let (session, signedInIdentity) = try await signedIn(account, renewer: TokenRenewalDouble(outcome: .rejected))
        let repository = DefaultCollectionsRepository(service: service, credentials: session)

        await #expect(throws: NoteTitleError.sessionEnded) {
            _ = try await repository.loadCollections(for: signedInIdentity)
        }
    }

    @Test func serverErrorIsReportedAsUnavailable() async throws {
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let account = try accountResult("authorizationCodeGrant", in: grants)
        let (service, _) = try makeNotesService([
            .init(authorization: account.credentials.accessToken, status: 500, body: Data(), hold: false)
        ])
        let (session, signedInIdentity) = try await signedIn(account, renewer: nil)
        let repository = DefaultCollectionsRepository(service: service, credentials: session)

        await #expect(throws: NoteTitleError.unavailable) {
            _ = try await repository.loadCollections(for: signedInIdentity)
        }
    }
}
