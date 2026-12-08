import Foundation
import Testing
@testable import NotesTakingAppiOS

/// Archive against the production `NotesService` and `DefaultNoteArchiver`: only the HTTP answers are doubles. The
/// request must be `DELETE /v1/items/{itemID}` and the note leaves this device only for a `merged` answer.
struct NotesArchiveIntegrationTests {
    private struct Fixture {
        let archiver: DefaultNoteArchiver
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
        let archiver = DefaultNoteArchiver(
            service: service,
            credentials: sessionRepository,
            deviceIDs: DeviceIdentifierStore(defaults: defaults)
        )
        return Fixture(archiver: archiver, identity: identity, script: script)
    }

    private func step(_ status: Int, _ body: String, token: String) -> NotesStubScript.Step {
        NotesStubScript.Step(authorization: token, status: status, body: Data(body.utf8), hold: false)
    }

    private func editableNote(id: String = "note-1", version: Int64? = 4, editable: Bool = true) throws -> NoteTitle {
        try #require(NoteTitle(id: id, title: "Groceries", folderIds: [], version: version, editable: editable))
    }

    @Test func mergedAnswerArchivesWithOneDeleteRequest() async throws {
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let account = try accountResult("authorizationCodeGrant", in: grants)
        let answer = #"{"status":"merged","item":{"id":"note-1","deletedAt":"2026-12-08T00:00:00Z"}}"#
        let fixture = try await fixture([step(200, answer, token: account.credentials.accessToken)])

        let outcome = try await fixture.archiver.archive(try editableNote(), for: fixture.identity)

        #expect(outcome == .archived(noteID: "note-1"))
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

        let outcome = try await fixture.archiver.archive(try editableNote(), for: fixture.identity)

        #expect(outcome == .failed)
    }

    @Test func httpErrorLeavesTheNoteInPlace() async throws {
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let account = try accountResult("authorizationCodeGrant", in: grants)
        let fixture = try await fixture([step(500, "", token: account.credentials.accessToken)])

        let outcome = try await fixture.archiver.archive(try editableNote(), for: fixture.identity)

        #expect(outcome == .failed)
    }

    @Test(arguments: [
        (404, ""),
        (200, "not json"),
        (200, #"{"status":"queued","item":null}"#)
    ])
    func clientErrorUndecodableOrUnknownAnswerLeavesTheNoteInPlace(status: Int, body: String) async throws {
        let token = try originalToken()
        let fixture = try await fixture([step(status, body, token: token)])

        let outcome = try await fixture.archiver.archive(try editableNote(), for: fixture.identity)

        #expect(outcome == .failed)
        #expect(fixture.script.requestReceipts.count == 1)
    }

    @Test func noResponseLeavesTheNoteInPlace() async throws {
        // No scripted step, so the request fails in transport without an HTTP response.
        let fixture = try await fixture([])

        let outcome = try await fixture.archiver.archive(try editableNote(), for: fixture.identity)

        #expect(outcome == .failed)
        #expect(fixture.script.requestReceipts.count == 1)
    }

    @Test func unauthorizedRenewsAndReplaysOnce() async throws {
        let answer = #"{"status":"merged","item":null}"#
        let renewer = renewal()
        let fixture = try await fixture(
            [step(401, "", token: try originalToken()), step(200, answer, token: Self.renewedToken)],
            renewer: renewer
        )

        let outcome = try await fixture.archiver.archive(try editableNote(), for: fixture.identity)

        #expect(outcome == .archived(noteID: "note-1"))
        #expect(renewer.calls == 1)
        #expect(fixture.script.receiptSteps == [0, 1])
    }

    @Test func rejectedReplayEndsTheSession() async throws {
        let fixture = try await fixture(
            [step(401, "", token: try originalToken()), step(401, "", token: Self.renewedToken)],
            renewer: renewal()
        )

        await #expect(throws: NoteTitleError.sessionEnded) {
            try await fixture.archiver.archive(try editableNote(), for: fixture.identity)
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

    @Test func readOnlyOrUnversionedNoteSendsNothing() async throws {
        let fixture = try await fixture([])

        let readOnly = try await fixture.archiver.archive(try editableNote(editable: false), for: fixture.identity)
        let unversioned = try await fixture.archiver.archive(try editableNote(version: nil), for: fixture.identity)

        #expect(readOnly == .failed)
        #expect(unversioned == .failed)
        #expect(fixture.script.requestReceipts.isEmpty)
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
