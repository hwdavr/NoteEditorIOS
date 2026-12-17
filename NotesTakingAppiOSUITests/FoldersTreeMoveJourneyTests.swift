import XCTest

/// Move-to tree scrolling against a long folder list (folders-tree fixture).
final class FoldersTreeMoveJourneyTests: FoldersTreeJourneyTestCase {
    /// A long tree still scrolls to its end after a failed move: the last folder rests fully above the message.
    func testLongMoveTreeScrollsAboveTheFailureMessage() throws {
        let folders = (1...30).map { Self.item("f\($0)", "folder", "Folder \($0)", key: String(format: "b%02d", $0)) }
        let long = Self.first + folders
        try openFolders(
            treeStep: try Self.step(items: long),
            posts: [FixtureRoute(method: "PATCH", path: "/v1/items/plan/move", status: 500, body: Data("{}".utf8))],
            later: long
        )
        row("Work").tap()
        app.buttons["Options for Roadmap"].tap()
        app.buttons["item_action_move"].tap()
        let destinations = app.buttons.matching(identifier: "move_destination")
        XCTAssertTrue(destinations.firstMatch.waitForExistence(timeout: 10))
        destinations.firstMatch.tap()
        app.buttons["move_confirm_button"].tap()
        let error = app.staticTexts["move_error"]
        XCTAssertTrue(error.waitForExistence(timeout: 10))

        let last = destinations.matching(NSPredicate(format: "label == %@", "Folder 30")).firstMatch
        for _ in 0..<8 where !(last.isHittable && last.frame.maxY <= error.frame.minY) {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(last.isHittable)
        XCTAssertLessThanOrEqual(last.frame.maxY, error.frame.minY)
        XCTAssertGreaterThanOrEqual(last.frame.height, 48)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "move-long-tree-failed"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
