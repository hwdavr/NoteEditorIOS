import XCTest

/// Review captures for the keyboard-open note link conformance states (UI_contract.md of note-editor-links). The
/// shipped app runs over the fixture server with the real keyboard, and the whole screen is kept as an attachment.
final class EditorLinkReviewCaptureTests: EditorJourneyTestCase {
    private static let targets = [
        ("Release plan",
         "Freeze on Friday. QA sign-off before the store submission, then a staged rollout next week."),
        ("Day 1 plan",
         "Morning: Peak Tram. Afternoon plan: Sheung Wan markets, then the Star Ferry back to Central."),
        ("Quarterly roadmap",
         "Q3 goals: ship note links and search, then offline drafts and sharing before the end of September.")
    ]

    // state:link-picker-search-keyboard
    // note-editor#AC-125
    func testLinkPickerSearchKeyboard() throws {
        let search = try openPickerFromNewNote()
        search.typeText("plan")
        XCTAssertEqual(rows.count, 2, "The query did not keep the two matching notes")
        keepScreenshot("link-picker-search-keyboard")
    }

    // state:link-picker-no-matches
    // note-editor#AC-125
    func testLinkPickerNoMatches() throws {
        let search = try openPickerFromNewNote()
        search.typeText("zebra")
        XCTAssertTrue(app.staticTexts["link_picker_message"].waitForExistence(timeout: 5))
        keepScreenshot("link-picker-no-matches")
    }

    // state:editor-link-cursor
    // note-editor#AC-135
    func testEditorLinkCursor() throws {
        let search = try openPickerFromNewNote(title: "Meeting notes", text: "See ")
        search.typeText("roadmap")
        rows.firstMatch.tap()
        let body = app.textViews["editor_body"]
        XCTAssertTrue(body.waitForExistence(timeout: 10))
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.3)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        body.typeText(" for dates.")
        // Inside the label, on the first line.
        body.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 90, dy: 8)).tap()
        XCTAssertTrue(app.buttons["editor_link_open"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.keyboards.firstMatch.exists, "The keyboard closed while capturing the link actions")
        XCTAssertLessThanOrEqual(app.buttons["editor_link_open"].frame.maxY, app.keyboards.firstMatch.frame.minY)
        keepScreenshot("editor-link-cursor")
    }

    private var rows: XCUIElementQuery { app.buttons.matching(identifier: "link_picker_note") }

    /// Starts a new note, opens the link picker and returns its focused search field.
    private func openPickerFromNewNote(title: String = "Meeting notes", text: String = "") throws -> XCUIElement {
        let scenario = try SharedScenario.load("home-preview-items.json")
        var items: [[String: Any]] = []
        for (index, target) in Self.targets.enumerated() {
            let all = try editorItems(from: scenario, id: "target-\(index)", title: target.0, body: target.1)
            if items.isEmpty { items = all.filter { ($0["type"] as? String) != "note" } }
            items += all.filter { ($0["id"] as? String) == "target-\(index)" }
        }
        let home = try NotesFixture.homePreviewSteps(scenario: scenario, items: items)[0]
        fixture.registerNotesSteps(Array(repeating: home, count: 8), scenario: "editor-link-review")
        // The new note's create is never answered, so the note stays "Pending sync" and no save error covers it.
        let create = FixtureRoute(method: "POST", path: "/v1/notes", status: 500, hold: true)
        fixture.register(Array(repeating: create, count: 4), scenario: "editor-link-review")
        let arguments = [LoopbackFixtureServer.scenarioArgument, "editor-link-review"]
        fixture.configure(for: arguments)
        app.launchArguments += try seededSession("authorizationCodeGrant") + arguments
        app.launch()
        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 20), "Home did not open")
        app.buttons["home_floating_add"].tap()
        let titleField = app.textFields["editor_title"]
        XCTAssertTrue(titleField.waitForExistence(timeout: 15), "The new note did not open")
        titleField.tap()
        titleField.typeText(title)
        let body = app.textViews["editor_body"]
        body.tap()
        if !text.isEmpty { body.typeText(text) }
        app.buttons["editor_tool_link"].tap()
        let search = app.textFields["link_picker_search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10), "The picker did not open")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 15), "No note was offered")
        search.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        return search
    }

    private func keepScreenshot(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
