import Foundation
import Testing
@testable import NotesTakingAppiOS

@MainActor
struct FoldersSearchViewModelTests {
    private let identity = SessionIdentity(subject: "fixture|account-one", generation: UUID())

    private func folder(_ id: String, name: String?, parent: String? = nil) -> TreeItem {
        TreeItem(id: id, isFolder: true, name: name, parentId: parent, sortKey: id)
    }

    private func note(_ id: String, name: String?, parent: String? = nil, body: String = "") -> TreeItem {
        TreeItem(id: id, isFolder: false, name: name, parentId: parent, sortKey: id, body: body)
    }

    private func model(_ repository: CollectionsRepository) -> FoldersViewModel {
        FoldersViewModel(identity: identity, repository: repository, onSessionEnded: { _ in })
    }

    /// Waits until the model leaves `loading`, the same bounded wait the other folder tests use.
    private func settle(_ model: FoldersViewModel) async throws {
        for _ in 0..<500 where model.state == .loading { try await Task.sleep(for: .milliseconds(10)) }
    }

    private var sample: NoteCollections {
        NoteCollections(tree: [
            folder("travel", name: "Travel Plans"),
            note("day-one", name: "Day 1 plan", parent: "travel"),
            note("roadmap", name: "Quarterly roadmap")
        ])
    }

    // folders-tab#AC-051
    @Test func collapsedFoldersAreSearchedWithoutOpeningThemInTheTree() async throws {
        let repository = CollectionsRepositoryDouble([.success(sample)])
        let model = model(repository)
        model.shown()
        try await settle(model)

        model.updateSearchQuery("day")

        #expect(model.search?.ownedRows.map(\.id) == ["travel", "day-one"])
        #expect(model.treeRows.map(\.id) == ["travel", "roadmap"])
    }

    // folders-tab#AC-054
    @Test func aQueryTypedWhileItemsLoadIsKeptAndShowsNoResultsYet() async throws {
        let repository = CollectionsRepositoryDouble([.success(sample)], hold: true)
        let model = model(repository)
        model.shown()

        model.updateSearchQuery("plan")

        #expect(model.searchQuery == "plan")
        #expect(model.search == nil)
        repository.release()
        try await settle(model)
        #expect(model.searchQuery == "plan")
        #expect(model.search?.ownedRows.map(\.id) == ["travel", "day-one"])
    }

    // folders-tab#AC-054
    @Test func aFailedLoadKeepsTheQueryAndRetryShowsTheResults() async throws {
        let repository = CollectionsRepositoryDouble([.failure(.unavailable), .success(sample)])
        let model = model(repository)
        model.shown()
        try await settle(model)
        #expect(model.state == .failed)

        model.updateSearchQuery("plan")
        #expect(model.searchQuery == "plan")

        model.retry()
        try await settle(model)
        #expect(model.search?.ownedRows.map(\.id) == ["travel", "day-one"])
        #expect(model.searchQuery == "plan")
    }

    // folders-tab#AC-055
    @Test func aSessionChangeDiscardsTheQueryAndItsResults() async throws {
        let repository = CollectionsRepositoryDouble([.success(sample)])
        let model = model(repository)
        model.shown()
        try await settle(model)
        model.updateSearchQuery("plan")
        #expect(model.search != nil)

        model.hidden()

        #expect(model.searchQuery == "")
        #expect(model.search == nil)
    }

    // folders-tab#AC-060
    @Test func aCreateFromTheResultsClearsTheQueryAndShowsTheNewItemInTheTree() async throws {
        let added = NoteCollections(tree: sample.tree + [folder("plans", name: "Plans")])
        let repository = CollectionsRepositoryDouble([.success(sample), .success(added)])
        let model = model(repository)
        model.shown()
        try await settle(model)
        model.updateSearchQuery("plan")

        model.openAdd(parentId: nil)
        model.chooseKind(isFolder: true)
        model.changeName("Plans")
        model.create()
        for _ in 0..<500 where !model.treeRows.contains(where: { $0.id == "plans" }) {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(model.searchQuery == "")
        #expect(model.search == nil)
        #expect(model.treeRows.map(\.id).contains("plans"))
    }

    // folders-tab#AC-055
    @Test func aSessionEndedOrChangedCreateDiscardsTheQueryAndResults() async throws {
        let repository = CollectionsRepositoryDouble([.success(sample)])
        repository.scriptCreates([.failure(.sessionChanged)])
        let model = model(repository)
        model.shown()
        try await settle(model)
        model.updateSearchQuery("plan")
        model.openAdd(parentId: nil)
        model.chooseKind(isFolder: false)
        model.changeName("Packing")
        model.create()
        for _ in 0..<500 where repository.creates.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        try await Task.sleep(for: .milliseconds(50))

        #expect(model.searchQuery == "")
        #expect(model.search == nil)
    }
}
