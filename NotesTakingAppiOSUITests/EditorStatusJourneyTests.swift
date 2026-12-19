import XCTest

/// Production journey for US-1 loading. The shipped app root opens the note from Home, and Back crosses the return
/// boundary while the note is still loading; the visible Home list is the post-return assertion.
final class EditorStatusJourneyTests: EditorJourneyTestCase {
    // note-editor#AC-012
    /// Production journey: Home root -> note card -> editor loading -> Back -> Home, with no save sent.
    func testBackDuringLoadingReturnsToTheOriginatingHome() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        _ = try openStatusNote(scenario: scenario, hold: true, waitForEditor: false)
        let skeleton = element("editor_loading_skeleton")
        XCTAssertTrue(skeleton.waitForExistence(timeout: 15), "The loading skeleton is missing")
        let back = app.buttons["editor_back"]
        XCTAssertTrue(back.isHittable, "Back is not usable while the note loads")

        back.tap()

        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 15), "Back did not return to Home")
        XCTAssertTrue(skeleton.waitForNonExistence(timeout: 10), "The editor skeleton stayed after Back")
        XCTAssertFalse(app.textFields["editor_title"].exists, "The editor reopened after Back")
        let card = app.buttons.matching(identifier: "home_note_open")
            .matching(NSPredicate(format: "label CONTAINS %@", Self.statusNoteTitle)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 15), "The note is no longer listed on Home after Back")
        XCTAssertFalse(fixture.receipts.contains { $0.method == "PATCH" }, "Leaving while loading sent a save")
        fixture.releaseHeldResponses()
    }
}
