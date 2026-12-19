import XCTest

/// TC-US-1-PLATFORM: the shipped app on the iOS 26.5 simulator (iPhone 16e) with Reduce Motion on. The run script sets
/// the simulator's Reduce Motion setting and relaunches; the test requires that state (`EDITOR_EXPECTED_MOTION=static`)
/// and proves it by the skeleton staying still. Real boundaries: the system Reduce Motion setting, the software
/// keyboard, and the status's frames while the text changes under it.
final class EditorStatusPlatformBoundaryTests: EditorJourneyTestCase {
    // note-editor#AC-085
    // note-editor#AC-090
    // note-editor#AC-091
    // note-editor#AC-096
    func testStatusAndSkeletonOnTheShippedAppWithReduceMotion() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        guard let mode = expectedMotionState() else { return }
        XCTAssertEqual(mode, "static", "This boundary needs the Reduce Motion run; the run started with \(mode)")
        let (title, body) = try openStatusNote(scenario: scenario, hold: true, routes: [heldStatusPatch()], waitForEditor: false)

        let skeleton = element("editor_loading_skeleton")
        XCTAssertTrue(skeleton.waitForExistence(timeout: 15), "The loading skeleton is missing")
        XCTAssertTrue(
            staysStill({ skeleton.screenshot().pngRepresentation }),
            "The loading skeleton moves with Reduce Motion on"
        )
        fixture.releaseHeldResponses()

        XCTAssertTrue(body.waitForExistence(timeout: 15), "The editor body did not open after the load")
        body.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The software keyboard did not open for the body")
        let before = statusLayout(title, body)

        body.typeText(" Pending")

        XCTAssertTrue(waitForStatusLabel(Self.pendingSyncFragment), "The status never showed Pending sync")
        assertLayoutUnchanged(statusLayout(title, body), from: before, "Typing with the status changing moved the note")
        let status = app.staticTexts["editor_sync_status"]
        XCTAssertTrue(app.buttons["editor_back"].isHittable, "Back is obscured with the keyboard open")
        XCTAssertLessThanOrEqual(status.frame.maxY, keyboard.frame.minY, "The status is covered by the keyboard")
        fixture.releaseHeldResponses()
    }
}
