import Foundation
import Testing
@testable import NotesTakingAppiOS

/// Folders search over the production stack: the shared search-items.json response (apiMocks[1], includeDeleted=true)
/// reaches FoldersViewModel through the real NotesService and DefaultCollectionsRepository. Only the HTTP answers and
/// the browser are stubs.
@MainActor
struct FoldersSearchIntegrationTests {
    // folders-tab#AC-048
    @Test func matchesAppearUnderTheirParentFoldersAndSharedMatchesUnderShared() async throws {
        let scenario = try SharedScenario.load("search-items.json")
        try scenario.requireScenarioID("search-items")
        let (model, _) = try await signedInFolders(scenario)
        let root = try #require(scenario.json["expected"] as? [String: Any])
        let folders = try #require(root["folders"] as? [String: Any])
        let searches = try #require(folders["searches"] as? [[String: Any]])

        for search in searches {
            let query = try #require(search["query"] as? String)
            model.updateSearchQuery(query)
            let owned = try #require(search["owned"] as? [[String: Any]])
            let shared = try #require(search["shared"] as? [[String: Any]])
            #expect(rows(model.search?.ownedRows ?? []) == owned.map(expectedRow), "owned rows for \(query)")
            #expect(rows(model.search?.sharedRows ?? []) == shared.map(expectedRow), "shared rows for \(query)")
        }
    }

    // folders-tab#AC-052
    @Test func anItemAppearsOnceAndFolderDescriptionsAreNotSearched() async throws {
        let scenario = try SharedScenario.load("search-items.json")
        try scenario.requireScenarioID("search-items")
        let (model, _) = try await signedInFolders(scenario)

        // The server repeats the roadmap note; it is listed once.
        model.updateSearchQuery("quarterly")
        #expect((model.search?.ownedRows ?? []).map(\.id).filter { $0 == "roadmap" }.count == 1)

        // The Ideas folder's description says "Plan ideas for later"; the description is not searched.
        model.updateSearchQuery("later")
        #expect(model.search?.ownedRows.isEmpty == true)
        #expect(model.search?.sharedRows.isEmpty == true)
    }

    // folders-tab#AC-053
    @Test func archivedFoldersAndNotesAreExcludedFromResults() async throws {
        let scenario = try SharedScenario.load("search-items.json")
        try scenario.requireScenarioID("search-items")
        let (model, script) = try await signedInFolders(scenario)

        model.updateSearchQuery("old")
        #expect(model.search?.isEmpty == true)
        model.updateSearchQuery("archived")
        #expect(model.search?.isEmpty == true)
        #expect(script.requestReceipts.map(\.query) == ["includeDeleted=true"])
    }

    /// Loads the Folders model from apiMocks[1] of the shared table through the production stack.
    private func signedInFolders(_ scenario: SharedScenario) async throws -> (FoldersViewModel, NotesStubScript) {
        let mocks = try #require(scenario.json["apiMocks"] as? [[String: Any]])
        let mock = mocks[1]
        let body = try JSONSerialization.data(withJSONObject: try #require(mock["response"]))
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let account = try accountResult("authorizationCodeGrant", in: grants)
        let (session, identity) = try await signedIn(account, renewer: nil)
        let (service, script) = try makeNotesService([
            NotesStubScript.Step(authorization: account.credentials.accessToken, status: 200, body: body, hold: false)
        ])
        let model = FoldersViewModel(
            identity: identity,
            repository: DefaultCollectionsRepository(service: service, credentials: session),
            onSessionEnded: { _ in }
        )
        model.shown()
        for _ in 0..<500 where model.state == .loading { try await Task.sleep(for: .milliseconds(10)) }
        return (model, script)
    }

    /// One row as "id depth expandable expanded", the same text the shared table holds for each row.
    private func rows(_ rows: [TreeRowUi]) -> [String] {
        rows.map { "\($0.id) \($0.depth) \($0.expandable) \($0.expanded)" }
    }

    private func expectedRow(_ row: [String: Any]) -> String {
        "\(row["id"] as? String ?? "") \(row["depth"] as? Int ?? -1) \(row["expandable"] as? Bool ?? false) "
            + "\(row["expanded"] as? Bool ?? false)"
    }
}
