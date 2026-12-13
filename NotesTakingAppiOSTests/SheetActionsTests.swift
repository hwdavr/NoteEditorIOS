import Foundation
import Testing
@testable import NotesTakingAppiOS

final class ItemChangerDouble: ItemChanging, @unchecked Sendable {
    struct Call: Equatable { let itemID: String; let version: Int64; let change: ItemChange }

    private let lock = NSLock()
    private var recorded: [Call] = []
    var handler: @Sendable () async throws -> Bool = { true }

    var calls: [Call] { lock.withLock { recorded } }

    func apply(
        _ change: ItemChange,
        itemID: String,
        version: Int64,
        for identity: SessionIdentity
    ) async throws -> Bool {
        lock.withLock { recorded.append(Call(itemID: itemID, version: version, change: change)) }
        return try await handler()
    }
}

private struct TreeRepositoryDouble: CollectionsRepository {
    let tree: [TreeItem]
    var fails = false

    func loadCollections(for identity: SessionIdentity) async throws -> NoteCollections {
        if fails { throw NoteTitleError.unavailable }
        return NoteCollections(tree: tree)
    }

    func createItem(
        isFolder: Bool,
        parentId: String?,
        name: String,
        sortKey: String,
        for identity: SessionIdentity
    ) async throws {}
}

/// Keeps the session-ended callbacks the model reports.
final class EndedSessionBox: @unchecked Sendable {
    private let lock = NSLock()
    private var identities: [SessionIdentity] = []

    var count: Int { lock.withLock { identities.count } }

    func record(_ identity: SessionIdentity) { lock.withLock { identities.append(identity) } }
}

@MainActor
struct SheetActionsTests {
    let identity = SessionIdentity(subject: "fixture|account-one", generation: UUID())

    private static let tree = [
        TreeItem(id: "work", isFolder: true, name: "Work", parentId: nil, sortKey: "a", version: 4),
        TreeItem(id: "plans", isFolder: true, name: "Plans", parentId: "work", sortKey: "a", version: 1),
        TreeItem(id: "ideas", isFolder: true, name: "Ideas", parentId: nil, sortKey: "b", version: 2),
        TreeItem(id: "trips", isFolder: true, name: "Trips", parentId: nil, sortKey: "c", version: 3),
        TreeItem(id: "plan", isFolder: false, name: "Plan", parentId: "trips", sortKey: "a", version: 7)
    ]

    private let folder = ItemTarget(
        id: "work", isFolder: true, name: "Work", version: 4, isFavorite: false, parentId: nil,
        description: "About work"
    )
    private let note = ItemTarget(
        id: "plan", isFolder: false, name: "Plan", version: 7, isFavorite: true, parentId: "trips"
    )

    private func model(
        _ changer: ItemChangerDouble,
        repository: TreeRepositoryDouble = TreeRepositoryDouble(tree: SheetActionsTests.tree),
        ended: EndedSessionBox = EndedSessionBox()
    ) -> ItemActionsViewModel {
        ItemActionsViewModel(
            identity: identity,
            changer: changer,
            collections: repository,
            onSessionEnded: { ended.record($0) }
        )
    }

    private func settled(_ condition: () -> Bool) async {
        for _ in 0..<10_000 where !condition() { await Task.yield() }
    }

    @Test func dismissingIdleNoteActionsClosesSheetWithoutChangingItem() {
        let changer = ItemChangerDouble()
        let items = model(changer)
        items.open(note)
        #expect(items.sheet == .actions(note, busy: nil))

        items.dismiss()

        #expect(items.sheet == nil)
        #expect(changer.calls.isEmpty)
    }

    @Test func favoriteSendsTheOppositeAndReportsTheChange() async {
        let changer = ItemChangerDouble()
        let items = model(changer)
        var reported: [String?] = []
        items.onChanged = { reported.append($0) }

        items.open(note)
        items.toggleFavorite()
        await settled { items.sheet == nil }

        #expect(changer.calls == [.init(itemID: "plan", version: 7, change: .favorite(false))])
        #expect(reported == [nil])
    }

    @Test func busyRowBlocksDismissAndSecondAction() async {
        let changer = ItemChangerDouble()
        let (answers, release) = AsyncStream<Void>.makeStream()
        changer.handler = {
            for await _ in answers { break }
            return true
        }
        let items = model(changer)

        items.open(folder)
        items.archive()
        await settled { !changer.calls.isEmpty }
        items.dismiss()
        items.toggleFavorite()
        items.openMove()
        #expect(items.sheet == .actions(folder, busy: .archive))
        #expect(changer.calls.count == 1)

        release.yield(())
        await settled { items.sheet == nil }
        #expect(items.sheet == nil)
    }

    @Test func failureShowsTheDialog() async {
        let changer = ItemChangerDouble()
        changer.handler = { false }
        let items = model(changer)

        items.open(folder)
        items.archive()
        await settled { items.errorDialog }

        #expect(items.sheet == nil)
        #expect(items.errorDialog)
        items.dismissError()
        #expect(!items.errorDialog)
    }

    @Test func readOnlyOrUnversionedTargetsDoNothing() {
        let changer = ItemChangerDouble()
        let items = model(changer)
        var readOnly = note
        readOnly.editable = false

        items.open(readOnly)
        items.archive()
        items.toggleFavorite()
        items.startRename()
        items.openMove()

        #expect(changer.calls.isEmpty)
        #expect(items.move == nil)
    }

    @Test func renameNeedsAChangedNameAndKeepsTheFieldOnFailure() async {
        let changer = ItemChangerDouble()
        changer.handler = { false }
        let items = model(changer)
        items.open(note)
        items.startRename()

        items.changeValue("   ")
        items.save()
        items.changeValue(" Plan ")
        items.save()
        #expect(changer.calls.isEmpty)

        items.changeValue("  Itinerary  ")
        items.save()
        await settled { if case .edit(let edit)? = items.sheet { return edit.failed } else { return false } }
        guard case .edit(let edit)? = items.sheet else {
            Issue.record("The rename step should stay open")
            return
        }
        #expect(edit.failed && !edit.saving)
        #expect(changer.calls == [.init(itemID: "plan", version: 7, change: .rename("Itinerary"))])

        changer.handler = { true }
        items.save()
        await settled { items.sheet == nil }
        #expect(changer.calls.count == 2)
    }

    @Test func descriptionIsFolderOnlyAndMayBeCleared() async {
        let changer = ItemChangerDouble()
        let items = model(changer)
        items.open(note)
        items.startDescription()
        #expect(items.sheet == .actions(note, busy: nil))
        items.dismiss()

        items.open(folder)
        items.startDescription()
        items.changeValue("")
        items.save()
        await settled { items.sheet == nil }

        #expect(changer.calls == [.init(itemID: "work", version: 4, change: .description(""))])
    }

    /// AC-040: a multi-line field hands back its unchanged text when it is re-enabled; the error must stay.
    @Test func unchangedTextKeepsTheSaveError() async {
        let changer = ItemChangerDouble()
        changer.handler = { false }
        let items = model(changer)
        items.open(folder)
        items.startDescription()
        items.changeValue("Team notes")
        items.save()
        await settled { if case .edit(let edit) = items.sheet { edit.failed } else { false } }

        items.changeValue("Team notes")

        guard case .edit(let edit) = items.sheet else { return #expect(Bool(false), "the sheet closed") }
        #expect(edit.failed)
    }

    @Test func moveListsDestinationsWithoutTheItemSubtree() async {
        let items = model(ItemChangerDouble())
        items.open(folder)
        items.openMove()
        await settled { items.move?.loading == false }

        let destinations = items.move?.destinations ?? []
        #expect(destinations.map(\.parentId) == [nil, "ideas", "trips"])
        #expect(destinations.map(\.current) == [true, false, false])
    }

    @Test func movePickerLoadsThenOffersOnlyMyNotesWithoutFolders() async {
        let items = model(ItemChangerDouble(), repository: TreeRepositoryDouble(tree: []))
        items.open(note)
        items.openMove()
        #expect(items.move?.loading == true)
        await settled { items.move?.loading == false }

        #expect(items.move?.destinations.map(\.parentId) == [nil])
        #expect(items.move?.canMove == false)
    }

    @Test func moveSelectsAnotherDestinationAndSendsOneRequest() async {
        let changer = ItemChangerDouble()
        let items = model(changer)
        var reported: [String?] = []
        items.onChanged = { reported.append($0) }
        items.open(note)
        items.openMove()
        await settled { items.move?.loading == false }

        items.select("trips")
        #expect(items.move?.hasSelection == false)
        items.select("ideas")
        items.confirmMove()
        await settled { items.move == nil }

        #expect(changer.calls == [.init(itemID: "plan", version: 7, change: .move(parentId: "ideas"))])
        #expect(reported == ["ideas"])
    }

    @Test func moveFailureStaysOnThePickerAndBackCloses() async {
        let changer = ItemChangerDouble()
        changer.handler = { false }
        let items = model(changer)
        items.open(note)
        items.openMove()
        await settled { items.move?.loading == false }

        items.select(nil)
        items.confirmMove()
        await settled { items.move?.failed == true }
        #expect(items.move?.moving == false)
        #expect(changer.calls.first?.change == .move(parentId: nil))

        items.closeMove()
        #expect(items.move == nil)
    }

    @Test func destinationLoadFailureCanRetry() async {
        let items = model(ItemChangerDouble(), repository: TreeRepositoryDouble(tree: [], fails: true))
        items.open(note)
        items.openMove()
        await settled { items.move?.loadFailed == true }
        #expect(items.move?.loadFailed == true)
        items.retryDestinations()
        await settled { items.move?.loadFailed == true }
        #expect(items.move?.loading == false)
    }

    @Test func endedSessionIsReported() async {
        let changer = ItemChangerDouble()
        changer.handler = { throw NoteTitleError.sessionEnded }
        let ended = EndedSessionBox()
        let items = model(changer, ended: ended)

        items.open(note)
        items.toggleFavorite()
        await settled { ended.count == 1 }

        #expect(ended.count == 1)
        #expect(!items.errorDialog)
    }

    @Test func homeTargetsCarryTheNoteFieldsAndRefreshReloads() async throws {
        let filed = try #require(NoteTitle(
            id: "filed", title: "Filed", version: 3, editable: true, isFavorite: true, parentId: "work"
        ))
        let repository = NoteTitleRepositoryDouble([
            .preview(HomePreview(folders: [], titles: [filed])),
            .preview(HomePreview(folders: [], titles: []))
        ])
        let home = HomeViewModel(identity: identity, repository: repository, onSessionEnded: { _ in })
        home.loadIfNeeded()
        await settle(home)

        let target = home.targetFor("filed")
        #expect(target?.version == 3)
        #expect(target?.isFavorite == true)
        #expect(target?.parentId == "work")
        #expect(home.targetFor("missing") == nil)

        home.refresh()
        await settled { home.allNotesCount == 0 }
        #expect(home.allNotesCount == 0)
    }
}
