import XCTest

/// Reads the ordered Notes steps, renewal responses and session seeds of `notes-authenticated-titles.json` and
/// `auth0-token-grants.json`. The app target holds no fixture data; every value below comes from the shared files.
enum NotesFixture {
    static let titlesFile = "notes-authenticated-titles.json"
    static let grantsFile = "auth0-token-grants.json"

    /// Ordered `GET /v1/items` steps of one case. `holdFirst` withholds the first response until the test releases it.
    static func steps(_ caseName: String, holdFirst: Bool = false) throws -> [NotesStep] {
        let notes = try SharedScenario.load(titlesFile).caseNamed(caseName)["notes"] as? [[String: Any]] ?? []
        return try notes.enumerated().map { index, step in
            guard let authorization = step["authorization"] as? String, let status = step["status"] as? Int else {
                throw SharedScenarioError.malformed("\(titlesFile)#\(caseName)")
            }
            let body: Data
            if let text = step["body"] as? String {
                body = Data(text.utf8)
            } else if let json = step["body"] {
                body = try JSONSerialization.data(withJSONObject: json, options: [.fragmentsAllowed])
            } else {
                body = Data()
            }
            let hold = ((step["hold"] as? Bool) ?? false) || (holdFirst && index == 0)
            return NotesStep(authorization: authorization, status: status, body: body, hold: hold)
        }
    }

    /// Arguments for the `-UITestRenewal` composition that answer the case's refresh grant with the fixture response
    /// named by `key`. Optional values the fixture omits stay omitted, so the app keeps its earlier values.
    static func renewalArguments(key: String?, subject: String) throws -> [String] {
        guard let key else { return [] }
        let responses = try SharedScenario.load(titlesFile).json["renewalResponses"] as? [String: Any] ?? [:]
        guard let response = responses[key] as? [String: Any], let status = response["status"] as? Int else {
            throw SharedScenarioError.malformed("\(titlesFile)#renewalResponses.\(key)")
        }
        guard status == 200 else {
            return ["-UITestRenewal", status == 503 ? "temporary" : "rejected"]
        }
        let body = response["body"] as? [String: Any] ?? [:]
        var grant: [String: Any] = ["subject": subject]
        grant["accessToken"] = body["access_token"]
        if let refresh = body["refresh_token"] as? String, !refresh.isEmpty { grant["refreshToken"] = refresh }
        if let identity = body["id_token"] as? String, !identity.isEmpty { grant["idToken"] = identity }
        let data = try JSONSerialization.data(withJSONObject: grant)
        return ["-UITestRenewal", "succeed", "-UITestRenewalGrant", String(decoding: data, as: UTF8.self)]
    }

    /// Subject of the session seed `session` from `auth0-token-grants.json`.
    static func subject(ofSession session: String) throws -> String {
        guard let subject = try SharedScenario.load(grantsFile).caseNamed(session)["subject"] as? String else {
            throw SharedScenarioError.malformed("\(grantsFile)#\(session)")
        }
        return subject
    }
}

/// XCUITest rows TC-US-2-01 to TC-US-2-15 (US-2 authenticated Home). The app runs with `-UITesting`: the hosted Auth0
/// browser and the token renewal are the fake composition (`UITestAuthComposition`), the Keychain session store is the
/// UI-test store, and the Notes endpoint is the loopback fixture server (`UITestHTTPTestCase`), which answers ordered
/// steps matched by bearer token and records redacted receipts. Hosted login and the Auth0 renewal are MOCK-VERIFIED
/// (user-approved exception); the Notes request path, the session store and the production view models are real.
final class AuthenticatedHomeJourneyTests: UITestHTTPTestCase {
    /// Registers the case's ordered steps, selects them with `-UITestScenario`, and launches from the case's session
    /// seed with its renewal outcome. `expectTabs` waits for the signed-in tab shell; cases whose session ends during
    /// the first load launch without that precondition, because the tab shell may never be observed.
    private func launchCase(
        _ caseName: String,
        scenario: SharedScenario,
        grants: SharedScenario,
        holdFirst: Bool = false,
        expectTabs: Bool = true,
        extra: [String] = []
    ) throws {
        let entry = try scenario.caseNamed(caseName)
        let session = try XCTUnwrap(entry["session"] as? String)
        let subject = try NotesFixture.subject(ofSession: session)
        _ = try grants.caseNamed(session)
        fixture.registerNotesSteps(try NotesFixture.steps(caseName, holdFirst: holdFirst), scenario: caseName)
        let scenarioArguments = [LoopbackFixtureServer.scenarioArgument, caseName]
        fixture.configure(for: scenarioArguments)
        let renewal = try NotesFixture.renewalArguments(key: entry["renewal"] as? String, subject: subject)
        if expectTabs {
            try UITestPreconditions.requireSignedInTabs(app, grant: session, extra: scenarioArguments + renewal + extra)
        } else {
            app.launchArguments += try UITestAuth.seededSession(session) + scenarioArguments + renewal + extra
            app.launch()
        }
    }

    /// Waits for the element with `identifier`. When it never appears, attaches the accessibility tree and fails.
    @discardableResult
    private func expectElement(_ identifier: String, _ message: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let element = app.descendants(matching: .any)[identifier]
        if !element.waitForExistence(timeout: 15) {
            let snapshot = XCTAttachment(string: app.debugDescription)
            snapshot.name = "\(identifier)-accessibility-tree"
            snapshot.lifetime = .keepAlways
            add(snapshot)
            XCTFail("\(message) (\(identifier) not found)", file: file, line: line)
        }
        return element
    }

    // MARK: Shared assertions

    /// Waits for the Home title list and checks the displayed titles, in any grid order.
    private func expectTitles(_ expected: [String], file: StaticString = #filePath, line: UInt = #line) {
        let items = app.descendants(matching: .any).matching(identifier: "notes_title_list")
        if !items.firstMatch.waitForExistence(timeout: 15) {
            let snapshot = XCTAttachment(string: app.debugDescription)
            snapshot.name = "home-accessibility-tree"
            snapshot.lifetime = .keepAlways
            add(snapshot)
            XCTFail("no note title is displayed; receipts=\(fixture.receipts)", file: file, line: line)
            return
        }
        let labels = items.allElementsBoundByIndex.map(\.label)
        XCTAssertEqual(labels.sorted(), expected.sorted(), file: file, line: line)
    }

    /// The session ended: onboarding shows the sign-in-again message and the tab shell is gone.
    private func expectSessionExpired(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(
            app.descendants(matching: .any)["onboarding_session_expired"].waitForExistence(timeout: 15),
            "onboarding does not show the sign-in-again message",
            file: file,
            line: line
        )
        XCTAssertTrue(app.buttons["onboarding_log_in"].exists, "onboarding is not displayed", file: file, line: line)
        XCTAssertFalse(app.buttons["sample_tab_home"].exists, "tabs remain after the session ended", file: file, line: line)
    }

    // MARK: Authentication recovery (authentication.md)

    /// TC-US-2-01: a 401 renews the session once and replays the request with the renewed access token.
    func testAuthenticationRecoverAnUnauthorizedRequest() throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        try launchCase("unauthorizedRecovered", scenario: scenario, grants: grants)

        expectTitles(["Groceries"])
        XCTAssertTrue(app.buttons["sample_tab_home"].exists, "the session did not survive the renewal")
        let receipts = fixture.receipts
        XCTAssertEqual(receipts.map(\.path), ["/v1/items", "/v1/items"], "expected one replay after the 401")
        XCTAssertEqual(receipts.map(\.step), [0, 1], "the replay did not use the renewed authorization generation")
        XCTAssertTrue(receipts.allSatisfy(\.hasAuthorization))
    }

    /// TC-US-2-02: the replayed request is refused too; the session ends and no further retry is made.
    func testAuthenticationRetryIsRejected() throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        try launchCase("unauthorizedRetryRejected", scenario: scenario, grants: grants, expectTabs: false)

        expectSessionExpired()
        XCTAssertEqual(fixture.receipts.map(\.step), [0, 1], "a request beyond the single retry was made")
    }

    /// TC-US-2-03: a rejected session without a refresh credential is not renewed and must sign in again.
    func testAuthenticationNoRenewalCredential() throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        try launchCase("unauthorizedWithoutRefreshToken", scenario: scenario, grants: grants, expectTabs: false)

        expectSessionExpired()
        XCTAssertEqual(fixture.receipts.map(\.step), [0], "a request was retried without a renewal credential")
    }

    /// TC-US-2-08: the provider definitively rejects the refresh credential; the session is cleared.
    func testAuthenticationRequireLoginAfterDefinitiveRenewalRejection() throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        try launchCase("renewalDefinitivelyRejected", scenario: scenario, grants: grants, expectTabs: false)

        expectSessionExpired()
        XCTAssertEqual(fixture.receipts.map(\.step), [0], "a request was retried after the renewal was rejected")
    }

    // MARK: Note management (note-management.md)

    /// TC-US-2-09: Home shows a loading state while the first titles request is pending.
    func testNoteManagementLoadNoteTitles() throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        try launchCase("loadingPending", scenario: scenario, grants: grants)

        XCTAssertTrue(
            app.descendants(matching: .any)["notes_load_progress"].waitForExistence(timeout: 15),
            "Home does not show the loading state while titles are pending"
        )
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "notes_title_list").firstMatch.exists)
        fixture.releaseHeldResponses()
        expectTitles(["Groceries"])
    }

    /// TC-US-2-10: titles only; blank titles read "Untitled note"; note bodies and sample notes are not shown.
    func testNoteManagementDisplayAvailableNoteTitles() throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        try launchCase("titlesLoaded", scenario: scenario, grants: grants)

        expectTitles(["Groceries", "Untitled note", "Untitled note"])
        let entry = try scenario.caseNamed("titlesLoaded")
        for body in try noteBodies(entry) {
            XCTAssertFalse(app.staticTexts[body].exists, "a note body is displayed on Home")
        }
        XCTAssertEqual(fixture.receipts.count, 1)
    }

    /// TC-US-2-11: a successful empty answer shows the empty message.
    func testNoteManagementDisplayAnEmptyList() throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        try launchCase("emptyList", scenario: scenario, grants: grants)

        let empty = expectElement("notes_empty_message", "Home does not show the empty message")
        let expected = try XCTUnwrap(scenario.caseNamed("emptyList")["expected"] as? [String: Any])
        XCTAssertEqual(empty.label, expected["message"] as? String)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "notes_title_list").firstMatch.exists)
    }

    /// TC-US-2-12: a failed load keeps the user signed in and offers Retry.
    func testNoteManagementShowARecoverableLoadError() throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        try launchCase("loadError", scenario: scenario, grants: grants)

        expectElement("notes_load_error", "Home does not show the recoverable load error")
        XCTAssertTrue(expectElement("notes_retry", "Home does not offer Retry").isEnabled, "Retry is not available")
        XCTAssertTrue(app.buttons["sample_tab_home"].exists, "the user was signed out by a temporary failure")
        XCTAssertEqual(fixture.receipts.count, 1)
    }

    /// TC-US-2-13: Retry starts a new load for the same session and shows its result.
    func testNoteManagementRetryLoadingTitles() throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        try launchCase("retryAfterLoadError", scenario: scenario, grants: grants)

        let retry = expectElement("notes_retry", "Home does not offer Retry after the load error")
        retry.tap()
        expectTitles(["Groceries"])
        XCTAssertEqual(fixture.receipts.map(\.step), [0, 1])
    }

    /// TC-US-2-14: after sign-out and a sign-in as another account, the earlier pending result is never displayed.
    func testNoteManagementDiscardTitlesOnSessionChange() throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let secondAccount = try UITestAuth.grantJSON("secondAccountGrant")
        try launchCase(
            "staleAccountChangeDiscardsPendingLoad",
            scenario: scenario,
            grants: grants,
            extra: ["-UITestHostedLogin", "success", "-UITestHostedGrant", secondAccount]
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["notes_load_progress"].waitForExistence(timeout: 15),
            "the first titles load is not pending"
        )

        app.buttons["sample_tab_settings"].tap()
        let signOut = app.descendants(matching: .any)["settings_sign_out"]
        XCTAssertTrue(signOut.waitForExistence(timeout: 10), "Settings does not offer sign-out")
        signOut.tap()
        XCTAssertTrue(app.buttons["onboarding_log_in"].waitForExistence(timeout: 15), "sign-out did not show onboarding")

        app.buttons["onboarding_log_in"].tap()
        XCTAssertTrue(app.buttons["sample_tab_home"].waitForExistence(timeout: 30), "the second account did not sign in")
        expectTitles(["Second account note"])

        fixture.releaseHeldResponses()
        XCTAssertFalse(app.staticTexts["Old account note"].exists, "titles from the earlier session are displayed")
        expectTitles(["Second account note"])
        XCTAssertEqual(fixture.receipts.map(\.step), [0, 1], "the earlier session's result was applied or retried")
    }

    /// TC-US-2-15 (production journey, J-SAMPLE-TABS/Home retention): Folders and back to Home keep the titles.
    func testNoteManagementReturnToHomeWithinTheSameSession() throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        try launchCase("titlesRetainedAcrossTabs", scenario: scenario, grants: grants)

        expectTitles(["Groceries"])
        app.buttons["sample_tab_folders"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["sample_folders_item"].waitForExistence(timeout: 10))
        app.buttons["sample_tab_home"].tap()
        expectTitles(["Groceries"])
        XCTAssertTrue(app.buttons["sample_tab_home"].isSelected, "Home is not selected after returning")
        XCTAssertEqual(fixture.receipts.count, 1, "returning to Home reloaded the titles")
    }

    // MARK: Helpers

    /// Note body texts of the case's first answer, which Home must never display.
    private func noteBodies(_ entry: [String: Any]) throws -> [String] {
        let notes = entry["notes"] as? [[String: Any]] ?? []
        let rows = notes.first?["body"] as? [[String: Any]] ?? []
        return rows.compactMap { $0["content"] as? String }
    }
}
