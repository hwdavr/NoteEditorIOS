import XCTest

/// Tab-shell journeys. They run behind a signed-in session: onboarding is the signed-out root, so a launch without a
/// session is BLOCKED by `UITestPreconditions.requireSignedInTabs` until a session source exists.
final class SampleTabsJourneyTests: UITestHTTPTestCase {
    func testLaunchShowsHome() throws {
        try UITestPreconditions.requireSignedInTabs(app)
        XCTAssertTrue(app.descendants(matching: .any)["home_notes_heading"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["sample_tab_home"].isSelected)
    }

    func testSwitchTabsAndReturn() throws {
        try UITestPreconditions.requireSignedInTabs(app)
        app.buttons["sample_tab_folders"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["sample_folders_item"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["sample_tab_folders"].isSelected)
        app.buttons["sample_tab_settings"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["sample_settings_content"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["sample_tab_settings"].isSelected)
        app.buttons["sample_tab_home"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["home_notes_heading"].waitForExistence(timeout: 5))
    }

    func testReselectCurrentTab() throws {
        try UITestPreconditions.requireSignedInTabs(app)
        app.buttons["sample_tab_home"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["home_notes_heading"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["sample_tab_home"].isSelected)
    }

    func testSampleContentIsVisible() throws {
        try UITestPreconditions.requireSignedInTabs(app)
        XCTAssertTrue(app.descendants(matching: .any)["home_notes_heading"].waitForExistence(timeout: 5))
        app.buttons["sample_tab_folders"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["sample_folders_item"].waitForExistence(timeout: 5))
        app.buttons["sample_tab_settings"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["sample_settings_content"].waitForExistence(timeout: 5))
    }

    func testSecondaryContentIsNotInteractive() throws {
        try UITestPreconditions.requireSignedInTabs(app)
        let tabs = [
            ("sample_tab_home", "home_notes_heading"),
            ("sample_tab_folders", "sample_folders_item"),
            ("sample_tab_settings", "sample_settings_content")
        ]
        for (tab, item) in tabs {
            app.buttons[tab].tap()
            XCTAssertTrue(app.descendants(matching: .any)[item].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons[item].exists)
        }
    }
}
