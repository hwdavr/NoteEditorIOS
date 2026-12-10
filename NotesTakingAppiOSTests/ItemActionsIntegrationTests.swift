import Foundation
import Testing
@testable import NotesTakingAppiOS

/// Item changes against the production `NotesService` and `DefaultItemActions`: only the HTTP answers are doubles. A
/// change counts only for a `merged` answer.
struct ItemActionsIntegrationTests {
    private struct Fixture {
        let actions: DefaultItemActions
        let identity: SessionIdentity
        let script: NotesStubScript
    }

    private func fixture(
        _ steps: [NotesStubScript.Step],
        renewer: TokenRenewing? = nil
    ) async throws -> Fixture {
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let account = try accountResult("authorizationCodeGrant", in: grants)
        let (sessionRepository, identity) = try await signedIn(account, renewer: renewer)
        let (service, script) = try makeNotesService(steps)
        let defaults = try #require(UserDefaults(suiteName: "archive-tests-\(UUID().uuidString)"))
        let actions = DefaultItemActions(
            service: service,
            credentials: sessionRepository,
            deviceIDs: DeviceIdentifierStore(defaults: defaults)
        )
        return Fixture(actions: actions, identity: identity, script: script)
    }

    private func step(_ status: Int, _ body: String, token: String) -> NotesStubScript.Step {
        NotesStubScript.Step(authorization: token, status: status, body: Data(body.utf8), hold: false)
    }

    private func apply(_ change: ItemChange, with fixture: Fixture) async throws -> Bool {
        try await fixture.actions.apply(change, itemID: "note-1", version: 4, for: fixture.identity)
    }

    @Test func mergedAnswerArchivesWithOneDeleteRequest() async throws {
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let account = try accountResult("authorizationCodeGrant", in: grants)
        let answer = #"{"status":"merged","item":{"id":"note-1","deletedAt":"2026-12-08T00:00:00Z"}}"#
        let fixture = try await fixture([step(200, answer, token: account.credentials.accessToken)])

        let applied = try await apply(.archive, with: fixture)

        #expect(applied)
        #expect(fixture.script.requestReceipts == [NotesStubScript.RequestReceipt(
            method: "DELETE", path: "/v1/items/note-1", query: nil, hasBearerAuthorization: true
        )])
        #expect(fixture.script.receiptSteps == [0])
    }

    @Test func conflictAnswerLeavesTheNoteInPlace() async throws {
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let account = try accountResult("authorizationCodeGrant", in: grants)
        let answer = #"{"status":"conflict","item":null}"#
        let fixture = try await fixture([step(200, answer, token: account.credentials.accessToken)])

        let applied = try await apply(.archive, with: fixture)

        #expect(!applied)
    }

    @Test func httpErrorLeavesTheNoteInPlace() async throws {
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let account = try accountResult("authorizationCodeGrant", in: grants)
        let fixture = try await fixture([step(500, "", token: account.credentials.accessToken)])

        let applied = try await apply(.archive, with: fixture)

        #expect(!applied)
    }

    @Test(arguments: [
        (404, ""),
        (200, "not json"),
        (200, #"{"status":"queued","item":null}"#)
    ])
    func clientErrorUndecodableOrUnknownAnswerLeavesTheNoteInPlace(status: Int, body: String) async throws {
        let token = try originalToken()
        let fixture = try await fixture([step(status, body, token: token)])

        let applied = try await apply(.archive, with: fixture)

        #expect(!applied)
        #expect(fixture.script.requestReceipts.count == 1)
    }

    @Test func noResponseLeavesTheNoteInPlace() async throws {
        // No scripted step, so the request fails in transport without an HTTP response.
        let fixture = try await fixture([])

        let applied = try await apply(.archive, with: fixture)

        #expect(!applied)
        #expect(fixture.script.requestReceipts.count == 1)
    }

    @Test func unauthorizedRenewsAndReplaysOnce() async throws {
        let answer = #"{"status":"merged","item":null}"#
        let renewer = renewal()
        let fixture = try await fixture(
            [step(401, "", token: try originalToken()), step(200, answer, token: Self.renewedToken)],
            renewer: renewer
        )

        let applied = try await apply(.archive, with: fixture)

        #expect(applied)
        #expect(renewer.calls == 1)
        #expect(fixture.script.receiptSteps == [0, 1])
    }

    @Test func rejectedReplayEndsTheSession() async throws {
        let fixture = try await fixture(
            [step(401, "", token: try originalToken()), step(401, "", token: Self.renewedToken)],
            renewer: renewal()
        )

        await #expect(throws: NoteTitleError.sessionEnded) {
            try await apply(.archive, with: fixture)
        }
        #expect(fixture.script.receiptSteps == [0, 1])
    }

    private static let renewedToken = "fixture-access-renewed-archive"

    private func originalToken() throws -> String {
        let grants = try SharedScenario.load("auth0-token-grants.json")
        return try accountResult("authorizationCodeGrant", in: grants).credentials.accessToken
    }

    private func renewal() -> TokenRenewalDouble {
        TokenRenewalDouble(outcome: .renewed(RenewedCredentials(
            accessToken: Self.renewedToken,
            refreshToken: nil,
            idToken: nil,
            expiresAt: Date(timeIntervalSinceNow: 3_600)
        )))
    }

    @Test(arguments: [
        (ItemChange.favorite(true), "PATCH", "/v1/items/note-1/favorite"),
        (ItemChange.rename("New"), "PATCH", "/v1/items/note-1/rename"),
        (ItemChange.description("Text"), "PATCH", "/v1/items/note-1/content"),
        (ItemChange.move(parentId: "work"), "PATCH", "/v1/items/note-1/move"),
        (ItemChange.archive, "DELETE", "/v1/items/note-1")
    ])
    func eachChangeSendsOneRequest(change: ItemChange, method: String, path: String) async throws {
        let answer = #"{"status":"merged","item":null}"#
        let fixture = try await fixture([step(200, answer, token: try originalToken())])

        let applied = try await apply(change, with: fixture)

        #expect(applied)
        #expect(fixture.script.requestReceipts == [NotesStubScript.RequestReceipt(
            method: method, path: path, query: nil, hasBearerAuthorization: true
        )])
    }

    @Test func moveToTheTopLevelEncodesAnExplicitNullParent() throws {
        let body = try JSONEncoder().encode(
            MoveItemRequestDTO(parentId: nil, deviceId: "ios-test", lastSyncedVersion: 4)
        )
        let fields = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])

        #expect(fields["parentId"] is NSNull)
        #expect(fields.count == 3)
    }

    @Test func deleteBodyCarriesTheDeviceAndSyncedVersion() throws {
        let body = try JSONEncoder().encode(DeleteItemRequestDTO(deviceId: "ios-test", lastSyncedVersion: 4))
        let fields = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])

        #expect(fields["deviceId"] as? String == "ios-test")
        #expect(fields["lastSyncedVersion"] as? Int == 4)
        #expect(fields.count == 2)
    }

    @Test func deviceIdentifierIsCreatedOnceAndKept() throws {
        let defaults = try #require(UserDefaults(suiteName: "device-id-tests-\(UUID().uuidString)"))
        let store = DeviceIdentifierStore(defaults: defaults)

        let first = store.deviceID()

        #expect(first.hasPrefix("ios-"))
        #expect(DeviceIdentifierStore(defaults: defaults).deviceID() == first)
    }
}
