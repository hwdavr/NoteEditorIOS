import XCTest

/// Structural tab geometry on the 390 × 844 review viewport. Runs behind a signed-in session (see
/// `UITestPreconditions.requireSignedInTabs`). The shell sits inside `MainTabView` (hidden navigation bar) with the
/// account-era theme: Home shows the notes heading at the 16 pt content inset, Folders its illustrative row at the
/// same inset, and Settings fills the area above the tab bar. Frames were measured on the signed-in shell on
/// iPhone 16e (iOS 26.5) and follow the shipped screens (`HomeScreen` 16 pt leading inset, `FoldersScreen`, `SettingsScreen`).
final class SampleTabsStructureTests: UITestHTTPTestCase {
    /// Home answers the shared `emptyList` case, the approved status state that shows the notes heading whose frame
    /// is measured below. Loaded titles replace the heading, so the loaded state is not measured here.
    override func setUpWithError() throws {
        try super.setUpWithError()
        fixture.registerNotesSteps(try NotesFixture.steps("emptyList"), scenario: "default")
    }

    private func check(tab: String, item: String, expected: CGRect, expectedContent: CGRect) throws {
        try UITestPreconditions.requireSignedInTabs(app)
        let screen = app.frame
        XCTAssertEqual(screen.width, 390, accuracy: 0.1, "Review requires the exact 390×844 viewport")
        XCTAssertEqual(screen.height, 844, accuracy: 0.1, "Review requires the exact 390×844 viewport")
        app.buttons[tab].tap()
        let content = app.descendants(matching: .any)[item]
        XCTAssertTrue(content.waitForExistence(timeout: 5))
        let control = app.buttons[tab]
        XCTAssertTrue(control.isHittable)
        let bounds = control.frame
        XCTAssertEqual(bounds.minX, expected.minX, accuracy: 4)
        XCTAssertEqual(bounds.minY, expected.minY, accuracy: 4)
        XCTAssertEqual(bounds.width, expected.width, accuracy: expected.width * 0.05)
        XCTAssertEqual(bounds.height, expected.height, accuracy: expected.height * 0.05)
        XCTAssertLessThan(content.frame.maxY, bounds.minY)
        XCTAssertEqual(content.frame.minX, expectedContent.minX, accuracy: 4)
        XCTAssertEqual(content.frame.minY, expectedContent.minY, accuracy: 4)
        XCTAssertEqual(content.frame.width, expectedContent.width, accuracy: expectedContent.width * 0.05)
        XCTAssertEqual(content.frame.height, expectedContent.height, accuracy: expectedContent.height * 0.05)
    }

    func testHome() throws {
        try check(tab: "sample_tab_home", item: "home_notes_heading",
                  expected: CGRect(x: 21, y: 767, width: 112.7, height: 54),
                  expectedContent: CGRect(x: 16, y: 79.8, width: 59.3, height: 26.3))
    }

    func testFolders() throws {
        try check(tab: "sample_tab_folders", item: "sample_folders_item",
                  expected: CGRect(x: 138.7, y: 771, width: 112.7, height: 50),
                  expectedContent: CGRect(x: 16, y: 298, width: 358, height: 37))
    }

    func testSettings() throws {
        try check(tab: "sample_tab_settings", item: "sample_settings_content",
                  expected: CGRect(x: 256.3, y: 767, width: 112.7, height: 54),
                  expectedContent: CGRect(x: 0, y: 0, width: 390, height: 762))
    }
}
