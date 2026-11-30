import XCTest

final class SampleTabsJourneyTests: XCTestCase {
    func testLaunchShowsHome() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["sample_home_note"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["sample_tab_home"].isSelected)
    }

    func testSwitchTabsAndReturn() {
        let app = XCUIApplication()
        app.launch()
        app.buttons["sample_tab_folders"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["sample_folders_item"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["sample_tab_folders"].isSelected)
        app.buttons["sample_tab_settings"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["sample_settings_row"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["sample_tab_settings"].isSelected)
        app.buttons["sample_tab_home"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["sample_home_note"].waitForExistence(timeout: 5))
    }

    func testReselectCurrentTab() {
        let app = XCUIApplication()
        app.launch()
        app.buttons["sample_tab_home"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["sample_home_note"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["sample_tab_home"].isSelected)
    }

    func testSampleContentIsVisible() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["sample_home_note"].waitForExistence(timeout: 5))
        app.buttons["sample_tab_folders"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["sample_folders_item"].waitForExistence(timeout: 5))
        app.buttons["sample_tab_settings"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["sample_settings_row"].waitForExistence(timeout: 5))
    }

    func testSecondaryContentIsNotInteractive() {
        let app = XCUIApplication()
        app.launch()
        for (tab, item) in [("sample_tab_home", "sample_home_note"), ("sample_tab_folders", "sample_folders_item"), ("sample_tab_settings", "sample_settings_row")] {
            app.buttons[tab].tap()
            XCTAssertTrue(app.descendants(matching: .any)[item].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons[item].exists)
        }
    }
}
