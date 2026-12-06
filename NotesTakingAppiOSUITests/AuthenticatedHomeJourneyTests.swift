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

    /// A loopback answer sourced from the approved mixed account fixture, with the access token from its shared grant.
    static func homePreviewSteps(
        scenario suppliedScenario: SharedScenario? = nil,
        items overrideItems: [[String: Any]]? = nil,
        holdFirst: Bool = false
    ) throws -> [NotesStep] {
        let scenario = try suppliedScenario ?? SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        guard let mock = (scenario.json["apiMocks"] as? [[String: Any]])?.first,
              let status = mock["status"] as? Int,
              let response = mock["response"] else {
            throw SharedScenarioError.malformed("home-preview-items.json#apiMocks[0]")
        }
        let grants = try SharedScenario.load(grantsFile)
        let grant = try grants.caseNamed("authorizationCodeGrant")
        guard let tokens = grant["tokens"] as? [String: Any],
              let authorization = tokens["accessToken"] as? String else {
            throw SharedScenarioError.malformed("\(grantsFile)#authorizationCodeGrant.tokens.accessToken")
        }
        let items = overrideItems ?? response as? [[String: Any]]
        guard let items else { throw SharedScenarioError.malformed("home-preview-items.json#apiMocks[0].response") }
        let body = try JSONSerialization.data(withJSONObject: items)
        return [NotesStep(authorization: authorization, status: status, body: body, hold: holdFirst)]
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
        let labels = app.staticTexts.matching(NSPredicate(format: "label IN %@", expected))
            .allElementsBoundByIndex.map(\.label)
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
        XCTAssertTrue(app.buttons["onboarding_log_in"].waitForExistence(timeout: 15), "sign-out did not show onboarding")

        app.buttons["onboarding_log_in"].tap()
        XCTAssertTrue(app.buttons["sample_tab_home"].waitForExistence(timeout: 30), "the second account did not sign in")
        expectTitles(["Second account note"])
        XCTAssertFalse(app.staticTexts["Old account note"].exists, "the prior account content remained visible after the session changed")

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
        XCTAssertTrue(app.buttons["onboarding_log_in"].waitForExistence(timeout: 15), "sign-out did not show onboarding")
        app.buttons["onboarding_log_in"].tap()
        XCTAssertTrue(app.buttons["sample_tab_home"].waitForExistence(timeout: 30), "the second account did not sign in")
        expectTitles(["Second account note"])
        XCTAssertFalse(app.staticTexts["Old account note"].exists, "the previous account's loaded title remains visible")
        XCTAssertFalse(app.staticTexts["Prior account body"].exists, "the previous account's loaded body remains visible")
        XCTAssertEqual(fixture.receipts.map(\.step), [0, 1])
    }

    /// TC-US-2-15 (production journey, J-SAMPLE-TABS/Home retention): Folders and back to Home keep the titles.
    func testNoteManagementReturnToHomeWithinTheSameSession() throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        try launchCase("titlesRetainedAcrossTabs", scenario: scenario, grants: grants)

        expectTitles(["Groceries", "Milk, eggs, bread"])
        app.buttons["sample_tab_folders"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["sample_folders_item"].waitForExistence(timeout: 10))
        app.buttons["sample_tab_home"].tap()
        expectTitles(["Groceries", "Milk, eggs, bread"])
        XCTAssertTrue(app.buttons["sample_tab_home"].isSelected, "Home is not selected after returning")
        XCTAssertEqual(fixture.receipts.count, 1, "returning to Home reloaded the titles")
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
        XCTAssertTrue(app.descendants(matching: .any)["sample_folders_item"].waitForExistence(timeout: 10))
        app.buttons["sample_tab_home"].tap()
        XCTAssertTrue(directBody.waitForExistence(timeout: 10), "the first body disappeared after tab return")
        XCTAssertTrue(nestedBody.exists, "the second body disappeared after tab return")
        XCTAssertTrue(app.buttons["sample_tab_home"].isSelected, "Home is not selected after the return")
        XCTAssertEqual(fixture.receipts.count, 1, "tab return issued an extra request")
        XCTAssertEqual(fixture.receipts.first?.method, "GET")
        XCTAssertEqual(fixture.receipts.first?.path, "/v1/items")
        XCTAssertTrue(fixture.receipts.first?.hasAuthorization == true)
        XCTAssertEqual(fixture.receipts.first?.step, 0)
    }

    /// fix-home-folder-filter (home-tab FR-002 / AC-004): the Home folder strip leads with All Notes.
    func testHomeFolderFilterAllNotesCardLeadsRecentFolders() throws {
        try launchHomePreviewFixture()

        let allNotes = app.descendants(matching: .any)["home_all_notes_card"]
        XCTAssertTrue(allNotes.waitForExistence(timeout: 10), "Home has no All Notes folder card")
        let firstFolder = app.descendants(matching: .any).matching(identifier: "home_folder_card").firstMatch
        XCTAssertTrue(firstFolder.exists, "Home shows no folder cards")
        XCTAssertLessThan(allNotes.frame.minX, firstFolder.frame.minX, "All Notes is not the first folder card")
    }

    /// fix-home-folder-filter (home-tab FR-002 / AC-004): selecting a folder limits the Notes section to its notes.
    func testHomeFolderFilterSelectingAFolderFiltersTheNotesBelow() throws {
        try launchHomePreviewFixture()

        XCTAssertTrue(app.staticTexts["Direct"].waitForExistence(timeout: 20), "the Projects note is not displayed")
        app.staticTexts["Plans"].tap()
        XCTAssertTrue(app.staticTexts["Nested"].waitForExistence(timeout: 10), "the Plans folder note is not displayed")
        XCTAssertFalse(app.staticTexts["Direct"].exists, "selecting Plans still displays the Projects note Direct")
    }

    /// fix-home-folder-filter TC-03 (home-tab FR-002 / AC-004; AC-024): a parent folder lists its subfolder's notes.
    func testHomeFolderFilterParentIncludesSubfolderNotes() throws {
        try launchHomePreviewFixture()

        app.staticTexts["Projects"].tap()
        XCTAssertTrue(app.staticTexts["Direct"].waitForExistence(timeout: 10), "the Projects note Direct is not displayed")
        XCTAssertTrue(app.staticTexts["Nested"].exists, "Projects hides its subfolder note Nested")
    }

    /// fix-home-folder-filter TC-04 (home-tab FR-002 / AC-004): All Notes restores every note after a folder filter.
    func testHomeFolderFilterReselectingAllNotesRestoresEveryNote() throws {
        try launchHomePreviewFixture()

        app.staticTexts["Plans"].tap()
        XCTAssertTrue(app.staticTexts["Nested"].waitForExistence(timeout: 10), "the Plans folder note is not displayed")
        app.descendants(matching: .any)["home_all_notes_card"].tap()
        XCTAssertTrue(app.staticTexts["Direct"].waitForExistence(timeout: 10), "All Notes does not restore Direct")
        XCTAssertTrue(app.staticTexts["Nested"].exists, "All Notes hides Nested")
        XCTAssertTrue(app.descendants(matching: .any)["home_all_notes_card"].isSelected, "All Notes is not selected")
    }

    /// fix-home-folder-filter TC-05 (home-tab FR-002 / AC-004): an empty folder shows the empty-notes message.
    func testHomeFolderFilterEmptyFolderShowsNoNotes() throws {
        try launchHomePreviewFixture()

        app.staticTexts["Empty"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["notes_empty_message"].waitForExistence(timeout: 10),
                      "the empty folder does not show the empty-notes message")
        XCTAssertFalse(app.staticTexts["Direct"].exists, "the empty folder still lists Direct")
        XCTAssertFalse(app.staticTexts["Nested"].exists, "the empty folder still lists Nested")
    }

    /// home-tab AC-027 / AC-028: the heading names the selected folder and reads "Notes" for All Notes.
    func testHomeFolderFilterHeadingNamesTheSelectedFolder() throws {
        try launchHomePreviewFixture()

        let heading = app.staticTexts["home_notes_heading"]
        XCTAssertEqual(heading.label, "Notes")
        app.staticTexts["Plans"].tap()
        XCTAssertEqual(heading.label, "Notes in Plans")
        app.staticTexts["Empty"].tap()
        XCTAssertEqual(heading.label, "Notes in Empty")
        app.descendants(matching: .any)["home_all_notes_card"].tap()
        XCTAssertEqual(heading.label, "Notes")
    }

    /// UI-01 to UI-03 layouts: the selected card and, relative to it, the heading below. Offsets are taken from the
    /// card because the design's status bar is taller than the simulator's.
    func testHomeFolderFilterSelectedStatesMatchTheDesignBounds() throws {
        try launchHomePreviewFixture()
        XCTAssertEqual(app.frame.width, 390, accuracy: 0.1, "the design frames are 390 wide")
        let allNotes = app.descendants(matching: .any)["home_all_notes_card"]
        let heading = app.staticTexts["home_notes_heading"]

        assertDesignBounds(card: allNotes, cardLeft: 16, heading: heading)
        app.staticTexts["Empty"].tap()
        assertDesignBounds(card: selectedFolderCard(), cardLeft: 120, heading: heading)
        app.staticTexts["Plans"].tap()
        assertDesignBounds(card: selectedFolderCard(), cardLeft: 328, heading: heading)
    }

    private func selectedFolderCard() -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@ AND selected == true", "home_folder_card"))
            .firstMatch
    }

    private func assertDesignBounds(card: XCUIElement, cardLeft: CGFloat, heading: XCUIElement) {
        XCTAssertTrue(card.isSelected, "the measured card is not selected")
        XCTAssertEqual(card.frame.minX, cardLeft, accuracy: 4, "card left")
        XCTAssertEqual(card.frame.width, 96, accuracy: 4.8, "card width")
        XCTAssertEqual(card.frame.height, 103, accuracy: 5.15, "card height")
        XCTAssertEqual(heading.frame.minX, 16, accuracy: 4, "heading left")
        XCTAssertEqual(heading.frame.minY - card.frame.minY, 119, accuracy: 4, "heading below the card")
        XCTAssertEqual(heading.frame.height, 22, accuracy: 1.1, "heading height")
    }

    /// home-tab AC-027: a folder name too long for one line is truncated, so the heading stays one line high.
    func testHomeFolderFilterLongFolderNameKeepsTheHeadingOnOneLine() throws {
        let longName = "Quarterly planning notes and follow ups for the whole team"
        try launchHomePreviewFixture(renamingFolder: "Projects", to: longName)
        let heading = app.staticTexts["home_notes_heading"]
        let singleLineHeight = heading.frame.height

        app.staticTexts[longName].tap()

        XCTAssertEqual(heading.label, "Notes in \(longName)")
        XCTAssertEqual(heading.frame.height, singleLineHeight, accuracy: 1, "the long heading wraps")
        XCTAssertLessThanOrEqual(heading.frame.maxX, app.windows.firstMatch.frame.maxX, "the heading leaves the screen")
    }

    /// Registers the shared home-preview-items fixture and launches the signed-in app on it.
    private func launchHomePreviewFixture(renamingFolder folder: String? = nil, to newName: String = "") throws {
        var scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        if let folder { scenario = try scenario.renamingItem(folder, to: newName) }
        let scenarioName = scenario.name.replacingOccurrences(of: ".json", with: "")
        fixture.registerNotesSteps(try NotesFixture.homePreviewSteps(scenario: scenario), scenario: scenarioName)
        let arguments = [LoopbackFixtureServer.scenarioArgument, scenarioName]
        fixture.configure(for: arguments)
        app.launchArguments += try UITestAuth.seededSession("authorizationCodeGrant") + arguments
        app.launch()
        XCTAssertTrue(app.staticTexts["Direct body"].waitForExistence(timeout: 20), "Home did not load the fixture notes")
    }

    // MARK: Helpers

    /// Plain-text body excerpts from the case's first answer, which Home displays in its note cards.
    private func noteBodies(_ entry: [String: Any]) throws -> [String] {
        let notes = entry["notes"] as? [[String: Any]] ?? []
        let rows = notes.first?["body"] as? [[String: Any]] ?? []
        return rows.compactMap { $0["content"] as? String }
    }
}

private extension SharedScenario {
    /// The same shared scenario with one listed item renamed, for layout limits the shared names do not reach.
    func renamingItem(_ name: String, to newName: String) throws -> SharedScenario {
        var json = json
        guard var mocks = json["apiMocks"] as? [[String: Any]],
              var items = mocks.first?["response"] as? [[String: Any]],
              let index = items.firstIndex(where: { $0["name"] as? String == name }) else {
            throw SharedScenarioError.malformed(self.name)
        }
        items[index]["name"] = newName
        mocks[0]["response"] = items
        json["apiMocks"] = mocks
        return SharedScenario(name: self.name, json: json)
    }
}
