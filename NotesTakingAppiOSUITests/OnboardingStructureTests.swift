import XCTest

/// Structural checks for the US-2 review states UI-01..UI-16 on the 390 x 844 pt viewport. Expected frames come from
/// `design/approved/*.layout.json` (OpenPencil extraction of the approved frames), never from the captured PNG.
/// Positions use a 4 pt tolerance and sizes a 5% tolerance. Every mismatch of a state is collected and reported
/// together.
///
/// Safe-area policy: the screens lay out in design-frame coordinates (they ignore the native safe area and reserve
/// the design's 62 pt status-bar chrome), so every expectation is the absolute design value, with no inset
/// normalization. Tolerances: 4 pt, 5%.
/// Hosted login, logout and renewal are the fake composition (`UITestAuthComposition`); the screens and
/// view models are production code. Text values come from the shared fixtures, so layout, not copy, is asserted.
final class OnboardingStructureTests: UITestHTTPTestCase {
    private var baseArguments: [String] = []
    private var mismatches: [String] = []
    private let tolerance: CGFloat = 4

    override func setUpWithError() throws {
        try super.setUpWithError()
        baseArguments = app.launchArguments
    }

    // MARK: Launch and restore (UI-01)

    /// UI-01: the `-UITestHoldRestore` launch argument keeps the restore phase open.
    /// Design: 24 pt indicator at 183, 424 (centred on the screen, so compared with absolute values).
    func testLaunchRestoringSession() throws {
        launch(try UITestAuth.seededSession("authorizationCodeGrant") + ["-UITestHoldRestore"])
        expectViewport()
        let progress = try element("session_restore_progress", "restoring state")
        frame("restore progress", progress, CGRect(x: 183, y: 424, width: 24, height: 24))
        verifyMismatches()
    }

    // MARK: Onboarding (UI-02..UI-05)

    /// UI-02 ready: design "cta" 98, 701, 194 x 58; "loginRow" 100.5, 777, 189 x 19 (Log in is a 48 pt target).
    func testOnboardingReady() throws {
        launch()
        expectViewport()
        let create = try element("onboarding_create_account", "ready state")
        frame("create account", create, CGRect(x: 98, y: 701, width: 194, height: 58))
        let logIn = try element("onboarding_log_in", "ready state")
        position("log in centre y", logIn.frame.midY, 786.5)
        XCTAssertTrue(create.isEnabled && logIn.isEnabled, "ready state must enable both account actions")
        verifyMismatches()
    }

    /// UI-03 authentication-pending: status 16 pt progress at 120, 663 and text at 146, 660; both actions disabled.
    func testOnboardingAuthenticationPending() throws {
        launch(UITestAuth.freshSession + (try UITestAuth.hostedLogin("concurrentAttempt")))
        expectViewport()
        let create = try element("onboarding_create_account", "ready state")
        create.tap()
        let progress = try element("onboarding_auth_progress", "pending state")
        frame("authentication progress", progress, CGRect(x: 120, y: 663, width: 16, height: 16))
        XCTAssertFalse(create.isEnabled, "pending state must disable Create account")
        XCTAssertFalse(app.buttons["onboarding_log_in"].isEnabled, "pending state must disable Log in")
        verifyMismatches()
    }

    /// UI-04 authentication-error: message centred at top 660 (design "Authentication status" 16, 651, 358 x 40).
    func testOnboardingAuthenticationError() throws {
        launch(UITestAuth.freshSession + (try UITestAuth.hostedLogin("stateMismatch")))
        expectViewport()
        try element("onboarding_create_account", "ready state").tap()
        let message = try element("onboarding_auth_error", "error state")
        centredTop("authentication error", message, top: 660)
        XCTAssertTrue(app.buttons["onboarding_create_account"].isEnabled, "error state must enable Create account")
        verifyMismatches()
    }

    /// UI-05 session-expired: a rejected renewal clears the session and shows the expiry message at the same position.
    func testOnboardingSessionExpired() throws {
        let scenario = "renewalDefinitivelyRejected"
        fixture.registerNotesSteps(try NotesFixture.steps(scenario), scenario: scenario)
        fixture.configure(for: [LoopbackFixtureServer.scenarioArgument, scenario])
        app.launchArguments = baseArguments + (try UITestAuth.seededSession("authorizationCodeGrant")) + [
            LoopbackFixtureServer.scenarioArgument, scenario, "-UITestRenewal", "rejected"
        ]
        app.launch()
        expectViewport()
        let message = try element("onboarding_session_expired", "expired state")
        centredTop("session expired", message, top: 660)
        XCTAssertTrue(app.buttons["onboarding_create_account"].isEnabled, "expired state must enable Create account")
        verifyMismatches()
    }

    // MARK: Home (UI-06..UI-10)

    /// UI-06 signed-in: the idle body is empty, so the design holds only the heading and the tab bar. Home starts its
    /// load on the first frame, so the live app cannot stay idle; the heading and tab frames are identical in every
    /// Home status state and are checked while the first load is pending. The empty idle body itself is verified by the
    /// settled `home-signed-in` review capture (`loadsOnAppear` off).
    func testHomeSignedIn() throws {
        try launchSignedInNotes("loadingPending")
        expectViewport()
        leftTop(
            "Recent Folders heading",
            try element("home_recent_folders_heading", "signed-in state"),
            left: 16,
            top: 134
        )
        tabs(selected: "sample_tab_home")
        verifyMismatches()
    }

    /// UI-07 loading-titles: shared loading indicator centered at y=458 with Home selected.
    func testHomeLoadingTitles() throws {
        try launchSignedInNotes("loadingPending")
        expectViewport()
        let progress = try element("notes_load_progress", "loading state")
        position("load progress centre x", progress.frame.midX, 195)
        position("load progress centre y", progress.frame.midY, 458)
        leftTop(
            "Recent Folders heading",
            try element("home_recent_folders_heading", "loading state"),
            left: 16,
            top: 134
        )
        tabs(selected: "sample_tab_home")
        verifyMismatches()
    }

    /// UI-08 loaded-titles: Recent Folders 16, 134; Notes 16, 291; title-only list begins at 16, 329 across 358 pt;
    /// three cards.
    func testHomeLoadedTitles() throws {
        try launchSignedInNotes("titlesLoaded")
        expectViewport()
        leftTop(
            "Recent Folders heading",
            try element("home_recent_folders_heading", "loaded state"),
            left: 16,
            top: 134
        )
        leftTop("Notes heading", try element("home_notes_heading", "loaded state"), left: 16, top: 291)
        let titleGrid = try element("notes_title_grid", "loaded state")
        leftTop("title-only note list", titleGrid, left: 16, top: 329)
        size("title-only note list width", titleGrid.frame.width, 358)
        // The shared fixture titles are "Groceries" and two untitled notes; the design's copy is not asserted.
        let cards = app.staticTexts.matching(NSPredicate(format: "label IN %@", ["Groceries", "Untitled note"])).count
        if cards != 3 { mismatches.append("title cards is \(cards), design has three title-only cards") }
        tabs(selected: "sample_tab_home")
        verifyMismatches()
    }

    /// UI-09 empty-titles: the label sits inside the notes status region at 28, 341.
    func testHomeEmptyTitles() throws {
        try launchSignedInNotes("emptyList")
        expectViewport()
        leftTop("empty message", try element("notes_empty_message", "empty state"), left: 28, top: 341)
        tabs(selected: "sample_tab_home")
        verifyMismatches()
    }

    /// UI-10 title-load-error: error text top 356; Retry frame 147, 386, 96 x 48.
    func testHomeTitleLoadError() throws {
        try launchSignedInNotes("loadError")
        expectViewport()
        centredTop("load error", try element("notes_load_error", "error state"), top: 356)
        frame("retry", try element("home_retry", "error state"), CGRect(x: 147, y: 386, width: 96, height: 48))
        tabs(selected: "sample_tab_home")
        verifyMismatches()
    }

    // MARK: Folders and Settings (UI-11..UI-16)

    /// UI-11 signed-in-preview: My Notes add button 335.5, 263.3 at 29.5 x 29.5; Folders selected.
    func testFoldersSignedInPreview() throws {
        // Home takes the first answer; the Folders tab takes the second, so the design's loaded state is measured.
        let emptyList = try NotesFixture.steps("emptyList")
        fixture.registerNotesSteps(emptyList + emptyList, scenario: "emptyList")
        let scenario = [LoopbackFixtureServer.scenarioArgument, "emptyList"]
        fixture.configure(for: scenario)
        try launchSignedIn(extra: scenario)
        expectViewport()
        _ = try element("home_recent_folders_heading", "signed-in state")
        app.buttons["sample_tab_folders"].tap()
        frame(
            "My Notes add button",
            try element("folders_tree_add_root", "folders state"),
            CGRect(x: 335.5, y: 263.3, width: 29.5, height: 29.5)
        )
        tabs(selected: "sample_tab_folders", folders: true)
        verifyMismatches()
    }

    // state:signed-in-account
    // intent#SC-004
    /// UI-12 signed-in: name 80, 271; email 80, 292; Sign out 24, 324, 342 x 48; Settings selected.
    func testSettingsSignedIn() throws {
        try launchSignedIn()
        expectViewport()
        app.buttons["sample_tab_settings"].tap()
        leftTop("account name", try element("settings_account_name", "signed-in state"), left: 80, top: 271)
        leftTop("account email", try element("settings_account_email", "signed-in state"), left: 80, top: 292)
        frame(
            "sign out action",
            try element("settings_sign_out", "signed-in state"),
            CGRect(x: 24, y: 324, width: 342, height: 48)
        )
        tabs(selected: "sample_tab_settings")
        verifyMismatches()
    }

    /// UI-13 single identity: the one email value at 80, 280; Sign out unchanged.
    func testSettingsSignedInSingleIdentity() throws {
        try launchSignedIn(grant: "profileEmailOnly")
        expectViewport()
        app.buttons["sample_tab_settings"].tap()
        leftTop("single identity", try element("settings_account_email", "single identity state"), left: 80, top: 280)
        frame(
            "sign out action",
            try element("settings_sign_out", "single identity state"),
            CGRect(x: 24, y: 324, width: 342, height: 48)
        )
        tabs(selected: "sample_tab_settings")
        verifyMismatches()
    }

    /// UI-14 profile unavailable: the generic status at 80, 280.
    func testSettingsSignedInProfileUnavailable() throws {
        try launchSignedIn(grant: "profileUnavailable")
        expectViewport()
        app.buttons["sample_tab_settings"].tap()
        leftTop(
            "generic status",
            try element("settings_account_status", "profile-unavailable state"),
            left: 80,
            top: 280
        )
        frame(
            "sign out action",
            try element("settings_sign_out", "profile-unavailable state"),
            CGRect(x: 24, y: 324, width: 342, height: 48)
        )
        tabs(selected: "sample_tab_settings")
        verifyMismatches()
    }

    /// UI-15 signing-out: progress row takes the Sign out row's 342 x 48 area; no sign-out action remains.
    func testSettingsSigningOut() throws {
        try launchSignedIn(extra: UITestAuth.hostedLogout("logoutPending"))
        expectViewport()
        app.buttons["sample_tab_settings"].tap()
        try element("settings_sign_out", "signed-in state").tap()
        frame(
            "sign-out progress row",
            try element("settings_sign_out_progress", "signing-out state"),
            CGRect(x: 24, y: 324, width: 342, height: 48)
        )
        if app.descendants(matching: .any)["settings_sign_out"].exists {
            mismatches.append("pending state still shows settings_sign_out")
        }
        tabs(selected: "sample_tab_settings")
        verifyMismatches()
    }

    /// UI-16 sign-out error: the recovery message at 80, 378 below the unchanged Sign out row.
    func testSettingsSignOutError() throws {
        try launchSignedIn(extra: UITestAuth.hostedLogout("logoutFailure"))
        expectViewport()
        app.buttons["sample_tab_settings"].tap()
        try element("settings_sign_out", "signed-in state").tap()
        leftTop("sign-out error", try element("settings_sign_out_error", "sign-out error state"), left: 80, top: 378)
        frame(
            "sign out action",
            try element("settings_sign_out", "sign-out error state"),
            CGRect(x: 24, y: 324, width: 342, height: 48)
        )
        tabs(selected: "sample_tab_settings")
        verifyMismatches()
    }
}

private extension OnboardingStructureTests {
    // MARK: Launch helpers

    func launch(_ extra: [String] = UITestAuth.freshSession) {
        app.launchArguments = baseArguments + extra
        app.launch()
    }

    func launchSignedIn(grant: String = "authorizationCodeGrant", extra: [String] = []) throws {
        app.launchArguments = baseArguments
        try UITestPreconditions.requireSignedInTabs(app, grant: grant, extra: extra)
    }

    /// Launches a signed-in session whose Notes responses come from the shared `notes-authenticated-titles.json` case.
    func launchSignedInNotes(_ caseName: String) throws {
        fixture.registerNotesSteps(try NotesFixture.steps(caseName), scenario: caseName)
        let scenario = [LoopbackFixtureServer.scenarioArgument, caseName]
        fixture.configure(for: scenario)
        try launchSignedIn(extra: scenario)
    }

    // MARK: Frame checks

    func element(_ identifier: String, _ message: String) throws -> XCUIElement {
        let found = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
        guard found.waitForExistence(timeout: 15) else {
            throw UITestBlocked(reason: "\(message): \(identifier) not found")
        }
        return found
    }

    func position(_ label: String, _ actual: CGFloat, _ design: CGFloat) {
        if abs(actual - design) > tolerance {
            mismatches.append("\(label) is \(actual), design \(design) (tolerance \(tolerance) pt)")
        }
    }

    func size(_ label: String, _ actual: CGFloat, _ design: CGFloat) {
        if abs(actual - design) > design * 0.05 {
            mismatches.append("\(label) is \(actual), design \(design) (tolerance \(design * 0.05) pt)")
        }
    }

    /// Full frame: top-left position within tolerance and size within 5%.
    func frame(_ label: String, _ element: XCUIElement, _ design: CGRect) {
        let actual = element.frame
        position("\(label) left", actual.minX, design.minX)
        position("\(label) top", actual.minY, design.minY)
        size("\(label) width", actual.width, design.width)
        size("\(label) height", actual.height, design.height)
    }

    /// Text or centred element: centre x and top position only, because its frame is the text box.
    func centredTop(_ label: String, _ element: XCUIElement, top: CGFloat) {
        position("\(label) centre x", element.frame.midX, 195)
        position("\(label) top", element.frame.minY, top)
    }

    func leftTop(_ label: String, _ element: XCUIElement, left: CGFloat, top: CGFloat) {
        position("\(label) left", element.frame.minX, left)
        position("\(label) top", element.frame.minY, top)
    }

    /// Tab frames from the Home or Settings pill (16, 762, 358 x 64) or, with Folders selected, the Folders comparison
    /// frame (49.9 pt tall tabs at y 769.2).
    func tabs(selected: String, folders: Bool = false) {
        let top: CGFloat = folders ? 769.2 : 767
        let height: CGFloat = folders ? 49.9 : 54
        frame("sample_tab_home", app.buttons["sample_tab_home"],
              CGRect(x: folders ? 19.4 : 21, y: top, width: 112.67, height: height))
        frame("sample_tab_folders", app.buttons["sample_tab_folders"],
              CGRect(x: folders ? 138.9 : 138.67, y: top, width: 112.67, height: height))
        frame("sample_tab_settings", app.buttons["sample_tab_settings"],
              CGRect(x: folders ? 258.5 : 256.33, y: top, width: 112.67, height: height))
        XCTAssertTrue(app.buttons[selected].isSelected, "\(selected) is not selected")
    }

    func verifyMismatches() {
        XCTAssertTrue(mismatches.isEmpty, "Structural mismatches:\n" + mismatches.joined(separator: "\n"))
    }

    func expectViewport() {
        XCTAssertEqual(app.frame.width, 390, accuracy: 0.1, "Review requires the 390 x 844 pt viewport")
        XCTAssertEqual(app.frame.height, 844, accuracy: 0.1, "Review requires the 390 x 844 pt viewport")
    }
}
