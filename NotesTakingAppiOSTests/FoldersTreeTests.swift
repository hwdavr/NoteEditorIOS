import Foundation
import Testing
@testable import NotesTakingAppiOS

/// folders-tree-sheets: the My Notes tree, the Add sheet and the actions sheets of the Folders tab.
@MainActor
struct FoldersTreeTests {
    private let identity = SessionIdentity(subject: "fixture|account-one", generation: UUID())

    private static func dto(
        _ id: String,
        type: String = "folder",
        name: String? = nil,
        parent: String? = nil,
        sortKey: String = "a0",
        shared: Bool = false,
        deleted: Bool = false
    ) -> NoteItemDTO {
        var item = NoteItemDTO(
            id: id,
            type: type,
            name: name ?? id,
            parentId: parent,
            updatedAt: "2026-01-01T00:00:00Z",
            deletedAt: deleted ? "2026-02-01T00:00:00Z" : nil
        )
        item.sortKey = sortKey
        item.isShared = shared
        return item
    }

    private static let items = [
        dto("work", sortKey: "a1"),
        dto("travel", sortKey: "a0"),
        dto("trip", type: "note", name: "Trip", parent: "travel"),
        dto("plans", parent: "travel", sortKey: "a1"),
        dto("lost", type: "note", name: "Lost", parent: "gone"),
        dto("shared", shared: true),
        dto("old", deleted: true)
    ]

    private func loadedModel(
        _ collections: NoteCollections = DefaultCollectionsRepository.map(items)
    ) async -> (FoldersViewModel, CollectionsRepositoryDouble) {
        let repository = CollectionsRepositoryDouble([.success(collections), .success(collections)])
        let model = FoldersViewModel(identity: identity, repository: repository, onSessionEnded: { _ in })
        model.shown()
        for _ in 0..<10_000 where model.state == .loading { await Task.yield() }
        return (model, repository)
    }

    private func settle(_ condition: () -> Bool) async {
        for _ in 0..<10_000 where !condition() { await Task.yield() }
    }

    /// AC-022: only owned, active items; siblings by sortKey; an orphan is listed at the top level.
    @Test func buildsOwnedActiveTree() {
        let tree = DefaultCollectionsRepository.map(Self.items).tree

        #expect(tree.map(\.id) == ["lost", "travel", "trip", "plans", "work"])
        #expect(tree.first { $0.id == "lost" }?.parentId == nil)
        #expect(tree.first { $0.id == "trip" }?.parentId == "travel")
        #expect(!tree.contains { $0.id == "shared" || $0.id == "old" })
    }

    /// AC-023/024: folders start collapsed, expand and collapse, children are indented one level, notes do nothing.
    @Test func expandCollapseAndResetOnOpen() async {
        let (model, _) = await loadedModel()
        #expect(model.treeRows.map(\.id) == ["lost", "travel", "work"])
        #expect(model.treeRows.allSatisfy { $0.depth == 0 && !$0.expanded })

        model.toggle("travel")
        #expect(model.treeRows.map(\.id) == ["lost", "travel", "trip", "plans", "work"])
        #expect(model.treeRows.first { $0.id == "trip" }?.depth == 1)
        #expect(model.treeRows.first { $0.id == "travel" }?.expanded == true)

        model.toggle("trip")
        model.toggle("unknown")
        #expect(model.treeRows.count == 5)

        model.toggle("travel")
        #expect(model.treeRows.map(\.id) == ["lost", "travel", "work"])

        model.toggle("travel")
        model.hidden()
        #expect(model.treeRows.isEmpty)
        model.shown()
        await settle { model.state != .loading }
        #expect(model.treeRows.map(\.id) == ["lost", "travel", "work"])
    }

    /// AC-025: an empty account shows no rows; loading and failed show none either and cannot add.
    @Test func emptyLoadingAndFailedTree() async {
        let (empty, _) = await loadedModel(NoteCollections())
        #expect(empty.treeRows.isEmpty)
        empty.openAdd(parentId: nil)
        #expect(empty.sheet == .add(parentId: nil, parentName: nil))

        let failing = FoldersViewModel(
            identity: identity,
            repository: CollectionsRepositoryDouble([.failure(.unavailable)]),
            onSessionEnded: { _ in }
        )
        failing.shown()
        await settle { failing.state == .failed }
        failing.openAdd(parentId: nil)
        #expect(failing.treeRows.isEmpty)
        #expect(failing.sheet == nil)
    }

    /// AC-042: after a move the tree reloads with the destination folder expanded.
    @Test func refreshAfterAMoveExpandsTheDestination() async {
        let (model, _) = await loadedModel()
        #expect(model.treeRows.first { $0.id == "travel" }?.expanded == false)

        model.refresh(expanding: "travel")
        await settle { model.treeRows.contains { $0.id == "trip" } }

        #expect(model.treeRows.first { $0.id == "travel" }?.expanded == true)
    }

    /// AC-026..029: Create stays disabled while blank, trims the name and appends after the last sibling.
    @Test func createRequiresNameAndAppends() async {
        let (model, repository) = await loadedModel()
        model.openAdd(parentId: "travel")
        #expect(model.sheet == .add(parentId: "travel", parentName: "travel"))
        model.chooseKind(isFolder: false)
        model.create()
        #expect(repository.creates.isEmpty)

        model.changeName("   ")
        model.create()
        #expect(repository.creates.isEmpty)

        model.changeName("  Packing  ")
        model.create()
        await settle { model.sheet == nil && !model.treeRows.isEmpty }
        #expect(repository.creates == [.init(isFolder: false, parentId: "travel", name: "Packing", sortKey: "a10")])
        #expect(model.sheet == nil)
        #expect(model.treeRows.contains { $0.id == "travel" && $0.expanded })
    }

    @Test func createAtTopLevelStartsAfterRoots() async {
        let (model, repository) = await loadedModel()
        model.openAdd(parentId: nil)
        model.chooseKind(isFolder: true)
        model.changeName("Home")
        model.create()
        await settle { model.sheet == nil }
        #expect(repository.creates == [.init(isFolder: true, parentId: nil, name: "Home", sortKey: "a10")])

        let (fresh, freshRepository) = await loadedModel(NoteCollections())
        fresh.openAdd(parentId: nil)
        fresh.chooseKind(isFolder: true)
        fresh.changeName("First")
        fresh.create()
        await settle { !freshRepository.creates.isEmpty }
        #expect(freshRepository.creates.first?.sortKey == "a0")
    }

    /// folders-tab#AC-029: a failed create keeps the sheet with the name and an error; Retry sends it again.
    @Test func createFailureKeepsSheetAndRetries() async {
        let (model, repository) = await loadedModel()
        repository.scriptCreates([.failure(.unavailable), .success(())])
        model.openAdd(parentId: nil)
        model.chooseKind(isFolder: true)
        model.changeName("Home")
        model.create()
        await settle { if case .name(let step)? = model.sheet { step.failed } else { false } }

        guard case .name(let step)? = model.sheet else {
            Issue.record("sheet closed after a failure")
            return
        }
        #expect(step.failed && !step.creating && step.name == "Home")
        #expect(step.canCreate)

        model.create()
        await settle { model.sheet == nil }
        #expect(repository.creates.count == 2)
    }

    /// AC-031: the session ending closes the sheet and reports once; typing is ignored while creating.
    @Test func sessionEndsDuringCreate() async {
        let ended = EndedSessionBox()
        let repository = CollectionsRepositoryDouble([.success(DefaultCollectionsRepository.map(Self.items))])
        repository.scriptCreates([.failure(.sessionEnded)], hold: true)
        let model = FoldersViewModel(identity: identity, repository: repository, onSessionEnded: { ended.record($0) })
        model.shown()
        await settle { model.state != .loading }
        model.openAdd(parentId: nil)
        model.chooseKind(isFolder: true)
        model.changeName("Home")
        model.create()
        model.changeName("Other")
        guard case .name(let step)? = model.sheet else {
            Issue.record("sheet missing")
            return
        }
        #expect(step.creating && step.name == "Home")

        repository.releaseCreate()
        await settle { ended.count == 1 }
        #expect(ended.count == 1)
    }

    // folders-tab#AC-030
    /// folders-tab AC-030 (approved unit coverage exception, TC-US-2-19): a session change while a create is in flight
    /// closes the sheet and discards the tree; the late create answer opens no note.
    @Test func sessionChangeDuringCreateDiscardsTreeAndLateResult() async {
        let (model, repository) = await loadedModel()
        let opened = CreatedNoteBox()
        model.onNoteCreated = { opened.record($0) }
        repository.scriptCreates([.failure(.sessionChanged)], hold: true)
        model.openAdd(parentId: nil)
        model.chooseKind(isFolder: false)
        model.changeName("Packing")
        model.create()
        guard case .name(let step)? = model.sheet, step.creating else {
            Issue.record("the create is not in flight")
            return
        }

        repository.releaseCreate()
        await settle { model.sheet == nil && model.state == .loading }

        #expect(model.sheet == nil)
        #expect(model.treeRows.isEmpty)
        #expect(model.state == .loading)
        #expect(opened.count == 0)
    }

    /// The tree rows give the shared actions sheet its target; an unknown id has none.
    @Test func targetsForTheActionsSheet() async {
        let (model, _) = await loadedModel()
        #expect(model.targetFor("travel")?.isFolder == true)
        model.toggle("travel")
        #expect(model.targetFor("trip")?.isFolder == false)
        #expect(model.targetFor("missing") == nil)
    }

    /// AC-026: the request bodies are the contracted ones: explicit null parent, content for notes only.
    @Test func testCreateBodies() async throws {
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let account = try accountResult("authorizationCodeGrant", in: grants)
        let token = account.credentials.accessToken
        let (service, script) = try makeNotesService([
            .init(authorization: token, status: 201, body: Data("{}".utf8), hold: false),
            .init(authorization: token, status: 201, body: Data("{}".utf8), hold: false)
        ])
        let (session, signedInIdentity) = try await signedIn(account, renewer: nil)
        let defaults = try #require(UserDefaults(suiteName: "folders-tree-\(UUID().uuidString)"))
        let repository = DefaultCollectionsRepository(
            service: service,
            credentials: session,
            deviceIDs: DeviceIdentifierStore(defaults: defaults)
        )

        try await repository.createItem(
            isFolder: true, parentId: nil, name: "Home", sortKey: "a0", for: signedInIdentity
        )
        try await repository.createItem(
            isFolder: false, parentId: "work", name: "Plan", sortKey: "a00", for: signedInIdentity
        )

        #expect(script.requestReceipts.map(\.path) == ["/v1/folders", "/v1/notes"])
        #expect(script.requestReceipts.map(\.method) == ["POST", "POST"])
        var bodies: [[String: Any]] = []
        for data in script.requestBodies {
            let raw = try #require(data)
            let object = try JSONSerialization.jsonObject(with: raw)
            bodies.append(try #require(object as? [String: Any]))
        }
        #expect(bodies[0]["parentId"] is NSNull)
        #expect(bodies[0]["content"] == nil)
        #expect(bodies[0]["name"] as? String == "Home")
        #expect(bodies[1]["parentId"] as? String == "work")
        #expect(bodies[1]["content"] as? String == "")
        #expect(bodies[1]["sortKey"] as? String == "a00")
        #expect((bodies[1]["deviceId"] as? String)?.hasPrefix("ios-") == true)
    }

    @Test func sortKeysAppendAfterSiblings() {
        #expect(SortKeys.after([]) == "a0")
        #expect(SortKeys.after(["a0", "a1", "a00"]) == "a10")
    }
}

/// Keeps the note ids the model hands to the editor.
final class CreatedNoteBox: @unchecked Sendable {
    private let lock = NSLock()
    private var ids: [String] = []

    var count: Int { lock.withLock { ids.count } }

    func record(_ id: String) { lock.withLock { ids.append(id) } }
}
