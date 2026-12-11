import Foundation
import Testing
@testable import NotesTakingAppiOS

/// Home search over the production stack: the shared search-items.json response reaches HomeViewModel through the real
/// NotesService, DefaultNoteTitleRepository and DefaultSessionRepository. Only the HTTP answers and the browser are
/// stubs.
@MainActor
struct HomeSearchIntegrationTests {
    // home-tab#AC-005
    @Test func bodyMatchBeyondThePreviewStaysInTheList() async throws {
        // Arrange
        let scenario = try SharedScenario.load("search-items.json")
        try scenario.requireScenarioID("search-items")
        let model = try await signedInHome(scenario)

        // Act
        model.updateSearchQuery("quarterly budget")

        // Assert
        #expect(loadedIDs(model) == ["budget-note"])
    }

    // Supplemental: every query of the shared table returns its expected notes in the shared order.
    @Test func everySharedSearchReturnsItsExpectedNotes() async throws {
        let scenario = try SharedScenario.load("search-items.json")
        try scenario.requireScenarioID("search-items")
        let model = try await signedInHome(scenario)
        let root = try #require(scenario.json["expected"] as? [String: Any])
        let screen = try #require(root["ui"] as? [String: Any])
        let searches = try #require(screen["searches"] as? [[String: Any]])

        for search in searches {
            let query = try #require(search["query"] as? String)
            let expected = try #require(search["noteIds"] as? [String])
            model.updateSearchQuery(query)
            #expect(loadedIDs(model) == expected, "query \(query)")
        }
    }

    private func signedInHome(_ scenario: SharedScenario) async throws -> HomeViewModel {
        let mock = try #require((scenario.json["apiMocks"] as? [[String: Any]])?.first)
        let responseItems = try #require(mock["response"] as? [[String: Any]])
        let body = try JSONSerialization.data(withJSONObject: responseItems)
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let account = try accountResult("authorizationCodeGrant", in: grants)
        let (sessionRepository, identity) = try await signedIn(account, renewer: nil)
        let (service, _) = try makeNotesService([
            NotesStubScript.Step(authorization: account.credentials.accessToken, status: 200, body: body, hold: false)
        ])
        let model = HomeViewModel(
            identity: identity,
            repository: DefaultNoteTitleRepository(service: service, credentials: sessionRepository),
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
