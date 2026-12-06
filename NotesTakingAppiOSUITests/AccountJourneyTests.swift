import XCTest

/// XCUITest rows TC-US-1-01 to TC-US-1-34 (US-1). Rows that need the hosted Auth0 browser are MOCK-VERIFIED: the app
/// is launched with `-UITesting`, which composes a fake Auth0 gateway and an isolated Keychain session store (see
/// `UITestAuthComposition`); the repository, view models and screens are production code. Real hosted login is not
/// verified by automation. TC-US-1-15 (replacement install) is verified manually, not here.
final class AccountJourneyTests: UITestHTTPTestCase {
    var baseArguments: [String] = []

    override func setUpWithError() throws {
        try super.setUpWithError()
        baseArguments = app.launchArguments
    }

    /// Launches with the base `-UITesting` arguments plus `extra`, so a relaunch never repeats a reset or seed.
    func launch(_ extra: [String] = UITestAuth.freshSession) {
        app.launchArguments = baseArguments + extra
        app.launch()
    }

    func launchSignedIn(grant: String = "authorizationCodeGrant", extra: [String] = []) throws {
        app.launchArguments = baseArguments
        try UITestPreconditions.requireSignedInTabs(app, grant: grant, extra: extra)
    }

    func waitUntilDisabled(_ element: XCUIElement) {
        let gone = expectation(for: NSPredicate(format: "isEnabled == false"), evaluatedWith: element)
        wait(for: [gone], timeout: 10)
    }

    // MARK: Shared assertions

    func expectOnboarding() {
        XCTAssertTrue(app.buttons["onboarding_log_in"].waitForExistence(timeout: 10), "onboarding is not displayed")
    }

    func expectNoTabs() {
        for tab in ["sample_tab_home", "sample_tab_folders", "sample_tab_settings"] {
            XCTAssertFalse(app.buttons[tab].exists, "\(tab) is reachable without a session")
        }
    }

    func expectTabShellWithHomeSelected() {
        XCTAssertTrue(app.buttons["sample_tab_home"].waitForExistence(timeout: 30), "tab shell did not open")
        XCTAssertTrue(app.buttons["sample_tab_home"].isSelected, "Home is not selected")
        XCTAssertFalse(app.buttons["onboarding_log_in"].exists, "onboarding remains in the navigation")
    }

    func openSettings() {
        app.buttons["sample_tab_settings"].tap()
    }

    // MARK: Onboarding (onboarding.md)

    /// TC-US-1-01
    func testOnboardingShowOnboardingToSignedOutUsers() {
        launch()
        expectOnboarding()
        expectNoTabs()
    }

    /// TC-US-1-02 (mock-verified: fake hosted gateway)
    func testOnboardingCreateAnAccount() throws {
        try SharedScenario.load("auth0-authorization.json").requireScenarioID("auth0-authorization")
        try SharedScenario.load("auth0-token-grants.json").requireScenarioID("auth0-token-grants")
        launch(UITestAuth.freshSession + (try UITestAuth.hostedLogin("createAccount")))
        expectOnboarding()
        app.buttons["onboarding_create_account"].tap()
        expectTabShellWithHomeSelected()
    }

    /// TC-US-1-03 (mock-verified: fake hosted gateway)
    func testOnboardingLogInToAnExistingAccount() throws {
        try SharedScenario.load("auth0-authorization.json").requireScenarioID("auth0-authorization")
        try SharedScenario.load("auth0-token-grants.json").requireScenarioID("auth0-token-grants")
        launch(UITestAuth.freshSession + (try UITestAuth.hostedLogin("logIn")))
        expectOnboarding()
        app.buttons["onboarding_log_in"].tap()
        expectTabShellWithHomeSelected()
    }

    /// TC-US-1-04 (production journey owner, journey registry J-AUTH-ENTRY-IOS; mock-verified)
    func testOnboardingEnterHomeAfterAuthentication() throws {
        try SharedScenario.load("auth0-authorization.json").requireScenarioID("auth0-authorization")
        try SharedScenario.load("auth0-token-grants.json").requireScenarioID("auth0-token-grants")
        launch(UITestAuth.freshSession + (try UITestAuth.hostedLogin("callbackSuccess")))
        expectOnboarding()
        app.buttons["onboarding_log_in"].tap()
        expectTabShellWithHomeSelected()
    }

    /// TC-US-1-05 (mock-verified)
    func testOnboardingAuthenticationFails() throws {
        try SharedScenario.load("auth0-authorization.json").requireScenarioID("auth0-authorization")
        try SharedScenario.load("auth0-token-grants.json").requireScenarioID("auth0-token-grants")
        launch(UITestAuth.freshSession + (try UITestAuth.hostedLogin("accessDenied")))
        expectOnboarding()
        app.buttons["onboarding_log_in"].tap()
        XCTAssertTrue(app.staticTexts["onboarding_auth_error"].waitForExistence(timeout: 10), "no actionable error")
        XCTAssertTrue(app.buttons["onboarding_log_in"].isEnabled, "user cannot try again")
        expectNoTabs()
    }

    /// TC-US-1-06 (mock-verified)
    func testOnboardingCancelAuthentication() throws {
        try SharedScenario.load("auth0-authorization.json").requireScenarioID("auth0-authorization")
        try SharedScenario.load("auth0-token-grants.json").requireScenarioID("auth0-token-grants")
        launch(UITestAuth.freshSession + (try UITestAuth.hostedLogin("userCancelled")))
        expectOnboarding()
        app.buttons["onboarding_log_in"].tap()
        expectOnboarding()
        XCTAssertTrue(app.buttons["onboarding_log_in"].isEnabled, "user cannot try again after cancelling")
        XCTAssertFalse(app.staticTexts["onboarding_auth_error"].exists, "cancellation shown as an error")
        expectNoTabs()
    }

    /// TC-US-1-07 (mock-verified)
    func testOnboardingAvoidOverlappingAuthenticationAttempts() throws {
        try SharedScenario.load("auth0-authorization.json").requireScenarioID("auth0-authorization")
        try SharedScenario.load("auth0-token-grants.json").requireScenarioID("auth0-token-grants")
        launch(UITestAuth.freshSession + (try UITestAuth.hostedLogin("concurrentAttempt")))
        expectOnboarding()
        app.buttons["onboarding_log_in"].tap()
        waitUntilDisabled(app.buttons["onboarding_log_in"])
        XCTAssertFalse(
            app.buttons["onboarding_create_account"].isEnabled,
            "second account action is enabled while pending"
        )
        XCTAssertFalse(app.buttons["onboarding_log_in"].isEnabled, "second log-in action is enabled while pending")
        expectNoTabs()
    }

    /// TC-US-1-08
    func testOnboardingViewTheIntroduction() {
        launch()
        expectOnboarding()
        let headline = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "your ideas")).firstMatch
        XCTAssertTrue(headline.exists, "intro headline is not displayed")
        let copy = app.descendants(matching: .any)["Save and share notes"]
        XCTAssertTrue(copy.exists, "intro copy is not displayed")
        XCTAssertTrue(app.staticTexts["Have an account?"].exists, "account prompt is not displayed")
        XCTAssertLessThanOrEqual(copy.frame.maxY, app.buttons["onboarding_create_account"].frame.minY,
                                 "intro copy does not precede the account choices")
    }

    // MARK: Session restore, sign-in profile and sign-out (authentication.md)

    /// TC-US-1-10
    func testAuthenticationRestoreAccountProfileDetails() throws {
        try launchSignedIn()
        openSettings()
        XCTAssertTrue(app.descendants(matching: .any)["settings_account_name"].waitForExistence(timeout: 10)
            || app.descendants(matching: .any)["settings_account_email"].waitForExistence(timeout: 1),
            "restored profile values are not shown in Settings")
    }

    /// TC-US-1-11 (mock-verified)
    func testAuthenticationDiscardTheEarlierAccountProfile() throws {
        let second = try UITestAuth.hostedLogin("callbackSecondAccount")
            + (try UITestAuth.hostedLogout("logoutSuccess"))
        try launchSignedIn(extra: second)
        openSettings()
        XCTAssertTrue(app.descendants(matching: .any)["settings_account_name"].waitForExistence(timeout: 10))
        app.buttons["settings_sign_out"].tap()
        expectOnboarding()
        XCTAssertFalse(
            app.descendants(matching: .any)["settings_account_name"].exists,
            "earlier name persisted after sign-out"
        )
        XCTAssertFalse(
            app.descendants(matching: .any)["settings_account_email"].exists,
            "earlier email persisted after sign-out"
        )
        app.buttons["onboarding_log_in"].tap()
        expectTabShellWithHomeSelected()
        openSettings()
        let name = app.descendants(matching: .any)["settings_account_name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        XCTAssertEqual(name.label, "Second Account", "the second account does not show its own profile")
        XCTAssertFalse(app.staticTexts["Test Account"].exists, "earlier account profile is shown")
    }

    /// TC-US-1-12 (mock-verified; the stored record is read back by a relaunch)
    func testAuthenticationSignInAndStoreCredentials() throws {
        try SharedScenario.load("auth0-authorization.json").requireScenarioID("auth0-authorization")
        try SharedScenario.load("auth0-token-grants.json").requireScenarioID("auth0-token-grants")
        launch(UITestAuth.freshSession + (try UITestAuth.hostedLogin("callbackSuccess")))
        expectOnboarding()
        app.buttons["onboarding_log_in"].tap()
        expectTabShellWithHomeSelected()
        app.terminate()
        launch([])
        expectTabShellWithHomeSelected()
    }

    /// TC-US-1-13 (real boundary: the session is committed to and restored from the real Keychain across a
    /// process relaunch; only the hosted browser of the first launch is faked)
    func testAuthenticationRestoreASavedSession() throws {
        launch(UITestAuth.freshSession + (try UITestAuth.hostedLogin("callbackSuccess")))
        expectOnboarding()
        app.buttons["onboarding_log_in"].tap()
        expectTabShellWithHomeSelected()
        app.terminate()
        launch([])
        XCTAssertTrue(app.buttons["sample_tab_home"].waitForExistence(timeout: 15), "saved session was not restored")
        XCTAssertFalse(app.buttons["onboarding_log_in"].exists, "onboarding shown before the saved session")
        XCTAssertTrue(app.buttons["sample_tab_home"].isSelected, "Home is not selected after restore")
    }

    /// TC-US-1-14 (mock-verified)
    func testAuthenticationSignOut() throws {
        try SharedScenario.load("auth0-logout.json").requireScenarioID("auth0-logout")
        try launchSignedIn(extra: try UITestAuth.hostedLogout("logoutSuccess"))
        openSettings()
        app.buttons["settings_sign_out"].tap()
        expectOnboarding()
        expectNoTabs()
        app.terminate()
        launch([])
        expectOnboarding()
        expectNoTabs()
    }

    // MARK: App navigation and Settings (app-navigation-and-settings.md)

    /// TC-US-1-16
    func testAppNavigationAndSettingsIdentifyTheSignedInProfile() throws {
        try launchSignedIn()
        openSettings()
        let identified = app.descendants(matching: .any)["settings_account_name"].waitForExistence(timeout: 10)
            || app.descendants(matching: .any)["settings_account_email"].waitForExistence(timeout: 1)
            || app.descendants(matching: .any)["settings_account_status"].waitForExistence(timeout: 1)
        XCTAssertTrue(identified, "the Account row does not identify the signed-in profile")
    }

    /// TC-US-1-17
    func testAppNavigationAndSettingsSignOutFromSettings() throws {
        try SharedScenario.load("auth0-logout.json").requireScenarioID("auth0-logout")
        try launchSignedIn(extra: try UITestAuth.hostedLogout("logoutSuccess"))
        openSettings()
        app.buttons["settings_sign_out"].tap()
        expectOnboarding()
    }

    /// TC-US-1-18
    func testAppNavigationAndSettingsSelectTheSettingsTab() throws {
        try launchSignedIn()
        openSettings()
        XCTAssertTrue(app.buttons["sample_tab_settings"].isSelected, "Settings is not selected")
        XCTAssertTrue(
            app.buttons["settings_sign_out"].waitForExistence(timeout: 5),
            "Sign out is not offered in Account"
        )
        app.buttons["sample_tab_home"].tap()
        XCTAssertTrue(app.buttons["sample_tab_home"].isSelected, "Home is not selected")
        XCTAssertFalse(app.buttons["onboarding_log_in"].exists, "selecting Home changed the session")
    }

    /// TC-US-1-19
    func testAppNavigationAndSettingsSignOutFails() throws {
        try SharedScenario.load("auth0-logout.json").requireScenarioID("auth0-logout")
        try launchSignedIn(extra: try UITestAuth.hostedLogout("logoutFailure"))
        openSettings()
        app.buttons["settings_sign_out"].tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["settings_sign_out_error"].waitForExistence(timeout: 10),
            "no recoverable error"
        )
        XCTAssertTrue(app.buttons["settings_sign_out"].exists, "sign-out retry is not offered")
    }

}
