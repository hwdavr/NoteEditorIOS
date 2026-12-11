import XCTest

/// XCUITest rows TC-US-2-01 to TC-US-2-15 (US-2 authenticated Home). The app runs with `-UITesting`: the hosted Auth0
/// browser and the token renewal are the fake composition (`UITestAuthComposition`), the Keychain session store is the
/// UI-test store, and the Notes endpoint is the loopback fixture server (`UITestHTTPTestCase`), which answers ordered
/// steps matched by bearer token and records redacted receipts. Hosted login and the Auth0 renewal are MOCK-VERIFIED
/// (user-approved exception); the Notes request path, the session store and the production view models are real.
final class AuthenticatedHomeJourneyTests: UITestHTTPTestCase {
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
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "notes_load_progress").count, 1)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "notes_title_list").firstMatch.exists)
        fixture.releaseHeldResponses()
        expectTitles(["Groceries"])
    }

    /// TC-US-2-10: Home shows readable preview bodies; blank titles read "Untitled note".
    func testNoteManagementDisplayAvailableNoteTitles() throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        try launchCase("titlesLoaded", scenario: scenario, grants: grants)

        expectTitles(["Groceries", "Untitled note", "Untitled note"])
        let entry = try scenario.caseNamed("titlesLoaded")
        for body in try noteBodies(entry) {
            XCTAssertTrue(app.staticTexts[body].waitForExistence(timeout: 10), "Home preview is missing body: \(body)")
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
        XCTAssertTrue(expectElement("home_retry", "Home does not offer Retry").isEnabled, "Retry is not available")
        XCTAssertTrue(app.buttons["sample_tab_home"].exists, "the user was signed out by a temporary failure")
        XCTAssertEqual(fixture.receipts.count, 1)
    }

    /// TC-US-2-13: Retry starts a new load for the same session and shows its result.
    func testNoteManagementRetryLoadingTitles() throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        try launchCase("retryHeldAfterLoadError", scenario: scenario, grants: grants)

        let retry = expectElement("home_retry", "Home does not offer Retry after the load error")
        retry.tap()
        let progress = app.descendants(matching: .any)["notes_load_progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 15), "Retry did not return Home to its shared loading state")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "notes_load_progress").count, 1)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "notes_title_list").firstMatch.exists)
        XCTAssertTrue(fixture.receipts.count == 2, "the retry request did not reach the held fixture")
        fixture.releaseHeldResponses()
        expectTitles(["Groceries", "Milk, eggs, bread"])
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
        XCTAssertTrue(
            app.buttons["onboarding_log_in"].waitForExistence(timeout: 15),
            "sign-out did not show onboarding"
        )

        app.buttons["onboarding_log_in"].tap()
        XCTAssertTrue(
            app.buttons["sample_tab_home"].waitForExistence(timeout: 30),
            "the second account did not sign in"
        )
        expectTitles(["Second account note"])
        XCTAssertFalse(
            app.staticTexts["Old account note"].exists,
            "the prior account content remained visible after the session changed"
        )

        fixture.releaseHeldResponses()
        XCTAssertFalse(app.staticTexts["Old account note"].exists, "titles from the earlier session are displayed")
        expectTitles(["Second account note"])
        XCTAssertEqual(fixture.receipts.map(\.step), [0, 1], "the earlier session's result was applied or retried")
    }

    /// A new signed-in identity receives a fresh Home model and cannot see the prior account's loaded titles.
    func testNoteManagementClearVisibleTitlesOnSessionChange() throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let secondAccount = try UITestAuth.grantJSON("secondAccountGrant")
        try launchCase(
            "loadedAccountChangeClearsHome",
            scenario: scenario,
            grants: grants,
            extra: ["-UITestHostedLogin", "success", "-UITestHostedGrant", secondAccount]
        )

        expectTitles(["Old account note"])
        XCTAssertTrue(app.staticTexts["Prior account body"].exists)
        app.buttons["sample_tab_settings"].tap()
        let signOut = app.descendants(matching: .any)["settings_sign_out"]
        XCTAssertTrue(signOut.waitForExistence(timeout: 10), "Settings does not offer sign-out")
        signOut.tap()
        XCTAssertTrue(
            app.buttons["onboarding_log_in"].waitForExistence(timeout: 15),
            "sign-out did not show onboarding"
        )
        app.buttons["onboarding_log_in"].tap()
        XCTAssertTrue(
            app.buttons["sample_tab_home"].waitForExistence(timeout: 30),
            "the second account did not sign in"
        )
        expectTitles(["Second account note"])
        XCTAssertFalse(
            app.staticTexts["Old account note"].exists,
            "the previous account's loaded title remains visible"
        )
        XCTAssertFalse(
            app.staticTexts["Prior account body"].exists,
            "the previous account's loaded body remains visible"
        )
        XCTAssertEqual(fixture.receipts.map(\.step), [0, 1])
    }

    /// TC-US-2-15 (production journey, J-SAMPLE-TABS/Home retention): Folders and back to Home keep the titles.
    func testNoteManagementReturnToHomeWithinTheSameSession() throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        try launchCase("titlesRetainedAcrossTabs", scenario: scenario, grants: grants)

        expectTitles(["Groceries", "Milk, eggs, bread"])
        app.buttons["sample_tab_folders"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["folders_tree_add_root"].waitForExistence(timeout: 10))
        app.buttons["sample_tab_home"].tap()
        expectTitles(["Groceries", "Milk, eggs, bread"])
        XCTAssertTrue(app.buttons["sample_tab_home"].isSelected, "Home is not selected after returning")
        // The Folders tab has its own `includeDeleted=true` request, which is not a Home reload.
        XCTAssertEqual(fixture.receipts.filter { $0.query == nil }.count, 1, "returning to Home reloaded the titles")
    }

    /// TC-US-2-08: the production app returns from Folders to Home with all fixture note bodies in the same session.
    func testTabReturnPreservesContent() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        let scenarioName = scenario.name.replacingOccurrences(of: ".json", with: "")
        fixture.registerNotesSteps(try NotesFixture.homePreviewSteps(scenario: scenario), scenario: scenarioName)
        let arguments = [LoopbackFixtureServer.scenarioArgument, scenarioName]
        fixture.configure(for: arguments)
        app.launchArguments += try UITestAuth.seededSession("authorizationCodeGrant") + arguments
        app.launch()

        let directBody = app.staticTexts["Direct body"]
        let nestedBody = app.staticTexts["Nested body"]
        XCTAssertTrue(directBody.waitForExistence(timeout: 20), "the first shared-fixture body is missing")
        XCTAssertTrue(nestedBody.exists, "the second shared-fixture body is missing")
        XCTAssertTrue(app.staticTexts["Direct"].exists, "the first note title is missing")
        XCTAssertTrue(app.staticTexts["Nested"].exists, "the second note title is missing")
        XCTAssertFalse(app.staticTexts["2026-03-01"].exists, "folder update time is shown as note content")
        app.buttons["sample_tab_folders"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["folders_tree_add_root"].waitForExistence(timeout: 10))
        app.buttons["sample_tab_home"].tap()
        XCTAssertTrue(directBody.waitForExistence(timeout: 10), "the first body disappeared after tab return")
        XCTAssertTrue(nestedBody.exists, "the second body disappeared after tab return")
        XCTAssertTrue(app.buttons["sample_tab_home"].isSelected, "Home is not selected after the return")
        XCTAssertEqual(fixture.receipts.filter { $0.query == nil }.count, 1, "tab return reloaded Home")
        XCTAssertEqual(fixture.receipts.first?.method, "GET")
        XCTAssertEqual(fixture.receipts.first?.path, "/v1/items")
        XCTAssertTrue(fixture.receipts.first?.hasAuthorization == true)
        XCTAssertEqual(fixture.receipts.first?.step, 0)
    }
}
