import XCTest

extension AccountJourneyTests {
    // MARK: Sample tabs (sample-tabs.md)

    /// TC-US-1-20
    func testAppTabsOpenTheSignedInTabs() throws {
        try launchSignedIn()
        expectTabShellWithHomeSelected()
    }

    /// TC-US-1-21
    func testAppTabsSelectATab() throws {
        try launchSignedIn()
        app.buttons["sample_tab_folders"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["sample_folders_content"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["sample_tab_folders"].isSelected)
        openSettings()
        XCTAssertTrue(app.descendants(matching: .any)["sample_settings_content"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["sample_tab_settings"].isSelected)
        app.buttons["sample_tab_home"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["sample_home_content"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["sample_tab_home"].isSelected)
    }

    /// TC-US-1-22
    func testAppTabsReselectTheCurrentTab() throws {
        try launchSignedIn()
        app.buttons["sample_tab_home"].tap()
        app.buttons["sample_tab_home"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["sample_home_content"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["sample_tab_home"].isSelected)
    }

    /// TC-US-1-23
    func testAppTabsKeepTheTabsBehindOnboarding() throws {
        launch()
        expectOnboarding()
        expectNoTabs()
        app.terminate()
        try launchSignedIn(extra: try UITestAuth.hostedLogout("logoutSuccess"))
        openSettings()
        app.buttons["settings_sign_out"].tap()
        expectOnboarding()
        expectNoTabs()
    }

    /// TC-US-1-24
    func testAppTabsViewRetainedIllustrativeContent() throws {
        try launchSignedIn()
        app.buttons["sample_tab_folders"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["sample_folders_content"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Collections"].exists, "retained Folders content is missing")
        openSettings()
        XCTAssertTrue(
            app.staticTexts["Connected apps"].waitForExistence(timeout: 5),
            "retained Settings content is missing"
        )
        XCTAssertTrue(app.staticTexts["Notion"].exists, "retained Settings content is missing")
    }

    /// TC-US-1-25
    func testAppTabsUnrelatedSecondaryActionsRemainInactive() throws {
        try launchSignedIn()
        app.buttons["sample_tab_folders"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["sample_folders_content"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["sample_folders_item"].exists, "illustrative Folders control is interactive")
        openSettings()
        XCTAssertTrue(app.descendants(matching: .any)["sample_settings_content"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Connect"].exists, "illustrative Settings control is interactive")
    }

    /// TC-US-1-26
    func testAppTabsRemoveSignedOutAccountPlaceholders() throws {
        try launchSignedIn()
        openSettings()
        XCTAssertFalse(app.buttons["onboarding_log_in"].exists, "signed-out placeholder shown in a signed-in session")
        XCTAssertTrue(app.buttons["settings_sign_out"].waitForExistence(timeout: 5), "Sign out is not offered")
    }

    /// TC-US-1-27
    func testAppTabsRemoveIllustrativeHomeNotes() throws {
        try launchSignedIn()
        // Home content container: exposed in every Home state (titles, empty, loading, error).
        XCTAssertTrue(app.descendants(matching: .any)["sample_home_content"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["Project Synthesis: Phase 01"].exists, "illustrative Home note is still shown")
        XCTAssertFalse(
            app.descendants(matching: .any)["sample_home_note"].exists,
            "illustrative Home note is still shown"
        )
    }

    // MARK: Settings account row (settings-tab.md)

    /// TC-US-1-28
    func testSettingsTabShowNameAndEmail() throws {
        try launchSignedIn()
        openSettings()
        let name = app.descendants(matching: .any)["settings_account_name"]
        let email = app.descendants(matching: .any)["settings_account_email"]
        XCTAssertTrue(name.waitForExistence(timeout: 10), "name is not the primary value")
        XCTAssertTrue(email.exists, "email is not the secondary value")
        XCTAssertLessThan(name.frame.minY, email.frame.minY, "email is not below the name")
    }

    /// TC-US-1-29
    func testSettingsTabProfileUnavailable() throws {
        try launchSignedIn(grant: "profileUnavailable")
        openSettings()
        let status = app.descendants(matching: .any)["settings_account_status"]
        XCTAssertTrue(status.waitForExistence(timeout: 10), "Account row does not show the generic status")
        XCTAssertEqual(status.label, "Signed in")
    }

    /// TC-US-1-30
    func testSettingsTabNameAvailableAlone() throws {
        try launchSignedIn(grant: "profileNameOnly")
        openSettings()
        XCTAssertTrue(app.descendants(matching: .any)["settings_account_name"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any)["settings_account_email"].exists, "email shown when unavailable")
    }

    /// TC-US-1-31
    func testSettingsTabEmailAvailableAlone() throws {
        try launchSignedIn(grant: "profileEmailOnly")
        openSettings()
        XCTAssertTrue(app.descendants(matching: .any)["settings_account_email"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any)["settings_account_name"].exists, "name shown when unavailable")
    }

    /// TC-US-1-32
    func testSettingsTabNameAndEmailHaveTheSameText() throws {
        try launchSignedIn(grant: "profileSameText")
        openSettings()
        let name = app.descendants(matching: .any)["settings_account_name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        let matches = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", name.label))
        XCTAssertEqual(matches.count, 1, "the repeated value is displayed more than once")
        XCTAssertFalse(app.descendants(matching: .any)["settings_account_email"].exists)
    }

    /// TC-US-1-33
    func testSettingsTabSuccessfulSignOut() throws {
        try SharedScenario.load("auth0-logout.json").requireScenarioID("auth0-logout")
        try launchSignedIn(extra: try UITestAuth.hostedLogout("logoutSuccess"))
        openSettings()
        app.buttons["settings_sign_out"].tap()
        expectOnboarding()
    }

    /// TC-US-1-34
    func testSettingsTabSignOutIsPending() throws {
        try SharedScenario.load("auth0-logout.json").requireScenarioID("auth0-logout")
        try launchSignedIn(extra: try UITestAuth.hostedLogout("logoutPending"))
        openSettings()
        app.buttons["settings_sign_out"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["settings_sign_out_progress"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["settings_sign_out"].exists, "sign-out can be triggered again while pending")
    }
}
