import XCTest

/// Structural checks of the note link states (UI_contract.md of note-editor-links) in the shipped app.
final class EditorLinkReviewStructureTests: EditorJourneyTestCase {
    private enum Picker { case notes([(String, String)]), failing, held }

    private static let twoNotes = [("Groceries", "Milk and eggs"), ("", "Call the clinic")]

    // state:link-picker-results note-editor#AC-124 note-editor#AC-127
    func testResults() throws {
        try openPicker(.notes(Self.twoNotes))
        assertStacked(["link_picker_back", "link_picker_search", "link_picker_note"])
        XCTAssertEqual(rows.count, 2)
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Untitled note"))
            .firstMatch.exists, "A note without a title is not named")
    }

    // state:link-picker-search-keyboard note-editor#AC-125
    func testSearchWithTheKeyboardOpen() throws {
        try openPicker(.notes(Self.twoNotes))
        let search = app.textFields["link_picker_search"]
        search.tap()
        search.typeText("groc")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "The keyboard is not open")
        XCTAssertEqual(rows.count, 1)
        XCTAssertTrue(rows.firstMatch.frame.maxY <= app.keyboards.firstMatch.frame.minY, "The match is covered")
        XCTAssertTrue(app.buttons["link_picker_search_clear"].isHittable)
    }

    // state:link-picker-no-matches note-editor#AC-125 note-editor#AC-131
    func testNoMatchesAndCancel() throws {
        try openPicker(.notes(Self.twoNotes))
        let search = app.textFields["link_picker_search"]
        search.tap()
        search.typeText("zebra")
        XCTAssertTrue(app.staticTexts["link_picker_message"].waitForExistence(timeout: 5))
        XCTAssertEqual(rows.count, 0)
        XCTAssertTrue(app.buttons["link_picker_search_clear"].isHittable)
        app.buttons["link_picker_back"].tap()
        let body = app.textViews["editor_body"]
        XCTAssertTrue(body.waitForExistence(timeout: 10), "Back did not return to the note")
        XCTAssertEqual(body.value as? String, "See ", "Leaving the picker changed the note")
    }

    // state:link-picker-loading note-editor#AC-126
    func testLoading() throws {
        try openPicker(.held)
        let spinner = app.descendants(matching: .any).matching(identifier: "link_picker_loading").firstMatch
        XCTAssertTrue(spinner.waitForExistence(timeout: 5))
        assertStacked(["link_picker_back", "link_picker_search", "link_picker_message"])
    }

    // state:link-picker-empty note-editor#AC-126
    func testEmpty() throws {
        try openPicker(.notes([]))
        assertStacked(["link_picker_back", "link_picker_search", "link_picker_message"])
        XCTAssertEqual(rows.count, 0)
        let search = app.textFields["link_picker_search"].frame
        let middle = (search.maxY + app.windows.firstMatch.frame.maxY) / 2
        XCTAssertEqual(app.staticTexts["link_picker_message"].frame.midY, middle, accuracy: 12,
                       "The message is not centered below the search field")
    }

    // state:link-picker-failed note-editor#AC-126
    func testFailed() throws {
        try openPicker(.failing)
        XCTAssertTrue(app.buttons["link_picker_retry"].waitForExistence(timeout: 10))
        assertStacked(["link_picker_back", "link_picker_search", "link_picker_message", "link_picker_retry"])
    }

    // state:editor-link-ready note-editor#AC-135
    func testLinkedNoteShowsNoActions() throws {
        let body = try linkANote()
        XCTAssertEqual(body.value as? String, "See Groceries")
        XCTAssertTrue(app.buttons["editor_tool_link"].exists)
        XCTAssertFalse(app.otherElements["editor_link_bar"].exists)
    }

    // state:editor-link-cursor note-editor#AC-135
    func testCursorInsideALinkOffersItsActions() throws {
        let body = try linkANote()
        let open = tapInsideTheLink(body)
        let remove = app.buttons["editor_link_remove"]
        XCTAssertLessThan(remove.frame.maxX, open.frame.minX, "Remove link is not left of Open note")
        let gap = app.buttons["editor_tool_link"].frame.minY - open.frame.maxY
        XCTAssertEqual(gap, 6, accuracy: 4, "The link actions do not sit 6 pt above the toolbar")
        XCTAssertGreaterThanOrEqual(open.frame.height, 44)
        XCTAssertGreaterThanOrEqual(remove.frame.height, 44)
    }

    // state:editor-link-unavailable note-editor#AC-139
    func testLostTargetKeepsTheNote() throws {
        let body = try linkANote(thenLost: true)
        tapInsideTheLink(body).tap()
        XCTAssertTrue(app.buttons["editor_link_unavailable_ok"].waitForExistence(timeout: 10))
        app.buttons["editor_link_unavailable_ok"].tap()
        XCTAssertTrue(body.waitForExistence(timeout: 5))
        XCTAssertEqual(body.value as? String, "See Groceries", "A lost target changed the note")
    }

    private func linkANote(thenLost: Bool = false) throws -> XCUIElement {
        try openPicker(.notes([("Groceries", "Milk and eggs")]), thenLost: thenLost)
        rows.firstMatch.tap()
        let body = app.textViews["editor_body"]
        XCTAssertTrue(body.waitForExistence(timeout: 10))
        return body
    }

    private func tapInsideTheLink(_ body: XCUIElement) -> XCUIElement {
        body.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 60, dy: 8)).tap()
        let open = app.buttons["editor_link_open"]
        XCTAssertTrue(open.waitForExistence(timeout: 10), "The link actions did not appear")
        return open
    }

    private var rows: XCUIElementQuery { app.buttons.matching(identifier: "link_picker_note") }

    /// Present, on screen and in this order from the top.
    private func assertStacked(_ identifiers: [String]) {
        let window = app.windows.firstMatch.frame
        var lowest: CGFloat = 0
        for identifier in identifiers {
            let element = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
            XCTAssertTrue(element.waitForExistence(timeout: 10), "\(identifier) is missing")
            XCTAssertTrue(window.contains(element.frame), "\(identifier) is clipped")
            XCTAssertGreaterThanOrEqual(element.frame.minY, lowest, "\(identifier) is out of order")
            lowest = element.frame.minY
        }
    }

    /// Writes "See " in a new note and opens the picker. `thenLost` withdraws the notes after they were offered.
    private func openPicker(_ picker: Picker, thenLost: Bool = false) throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        var offered: [(String, String)] = []
        if case .notes(let notes) = picker { offered = notes }
        let home = try homeStep(scenario, notes: offered)
        let next: NotesStep = switch picker {
        case .notes: home
        case .failing: NotesStep(authorization: home.authorization, status: 500, body: Data(), hold: false)
        case .held: NotesStep(authorization: home.authorization, status: 200, body: home.body, hold: true)
        }
        var steps = [home, next]
        if thenLost { steps.append(try homeStep(scenario, notes: [])) }
        fixture.registerNotesSteps(steps, scenario: "editor-link-structure")
        // The new note's create is never answered, so the note stays "Pending sync" and no save error covers it.
        let create = FixtureRoute(method: "POST", path: "/v1/notes", status: 500, hold: true)
        fixture.register(Array(repeating: create, count: 4), scenario: "editor-link-structure")
        let arguments = [LoopbackFixtureServer.scenarioArgument, "editor-link-structure"]
        fixture.configure(for: arguments)
        app.launchArguments += try seededSession("authorizationCodeGrant") + arguments
        app.launch()
        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 20), "Home did not open")
        app.buttons["home_floating_add"].tap()
        let body = app.textViews["editor_body"]
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The new note did not open")
        body.tap()
        body.typeText("See ")
        app.buttons["editor_tool_link"].tap()
        XCTAssertTrue(app.textFields["link_picker_search"].waitForExistence(timeout: 10), "The picker did not open")
    }

    private func homeStep(_ scenario: SharedScenario, notes: [(String, String)]) throws -> NotesStep {
        let source = try editorItems(from: scenario, id: "source", title: "Source", body: "")
        var items = source.filter { ($0["type"] as? String) != "note" }
        for (index, note) in notes.enumerated() {
            let id = "target-\(index)"
            items += try editorItems(from: scenario, id: id, title: note.0, body: note.1)
                .filter { ($0["id"] as? String) == id }
        }
        return try NotesFixture.homePreviewSteps(scenario: scenario, items: items)[0]
    }
}
