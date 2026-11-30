import XCTest

final class SampleTabsStructureTests: XCTestCase {
    private func check(tab: String, item: String, expected: CGRect, expectedContent: CGRect) {
        let app = XCUIApplication()
        app.launch()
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

    func testHome() {
        check(tab: "sample_tab_home", item: "sample_home_note",
              expected: CGRect(x: 21, y: 767, width: 110.7, height: 54),
              expectedContent: CGRect(x: 30, y: 343, width: 146, height: 40))
    }

    func testFolders() {
        check(tab: "sample_tab_folders", item: "sample_folders_item",
              expected: CGRect(x: 138.9, y: 769.2, width: 112.1, height: 49.9),
              expectedContent: CGRect(x: 15, y: 296.25, width: 350, height: 37))
    }

    func testSettings() {
        check(tab: "sample_tab_settings", item: "sample_settings_row",
              expected: CGRect(x: 258.3, y: 767, width: 110.7, height: 54),
              expectedContent: CGRect(x: 80, y: 271, width: 45, height: 19))
    }
}
