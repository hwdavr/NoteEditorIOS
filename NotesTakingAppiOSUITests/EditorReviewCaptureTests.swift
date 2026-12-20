import XCTest

/// Review captures for the keyboard-open note editor conformance states (UI_contract.md UI-11, UI-12, UI-13,
/// UI-21, UI-22, UI-23 and UI-26). The shipped app is launched over the fixture server, the real keyboard is opened,
/// and the whole screen is kept as an attachment. Every other state is a Swiftshot #Preview capture.
final class EditorReviewCaptureTests: EditorJourneyTestCase {
    private static let reviewTitle = "Meeting notes"
    private static let reviewBody =
        "Discuss roadmap for the next release. Confirm priorities and share the updated timeline."
    private static let reviewFormattedBody =
        "Discuss roadmap for the next release. Confirm priorities and share the updated timeline. "
        + "Run release-check before shipping."

    private func formattedDocument() throws -> String {
        try markedDocument([[
            ("Discuss ", []), ("roadmap", ["bold"]), (" for the next release. Confirm ", []),
            ("priorities", ["italic"]), (" and share the ", []), ("updated", ["underline"]), (" ", []),
            ("timeline", ["strikethrough"]), (". Run ", []), ("release-check", ["code"]),
            (" before shipping.", [])
        ]])
    }

    /// Launches the shipped app on a Home list whose first note is the review note, opens it, and returns its fields.
    private func launchReviewNote(
        content: String,
        extraArguments: [String] = [],
        routes: [FixtureRoute] = [],
        scenarioName: String = "editor-review-capture"
    ) throws -> (title: XCUIElement, body: XCUIElement) {
        let scenario = try SharedScenario.load("home-preview-items.json")
        guard let mock = (scenario.json["apiMocks"] as? [[String: Any]])?.first,
              let sourceItems = mock["response"] as? [[String: Any]],
              let source = sourceItems.first(where: { $0["id"] as? String == "note-1" }) else {
            throw SharedScenarioError.malformed("home-preview-items.json#apiMocks[0].response.note-1")
        }
        var selected = source
        selected["id"] = "review-note"
        selected["name"] = Self.reviewTitle
        selected["content"] = content
        selected["accessRole"] = "full_access"
        let items = sourceItems.map { ($0["id"] as? String) == "note-1" ? selected : $0 }
        let home = try NotesFixture.homePreviewSteps(scenario: scenario, items: items)[0]
        let encoded = try JSONSerialization.data(withJSONObject: items)
        let detail = NotesStep(
            authorization: home.authorization, status: 200, body: encoded, hold: false
        )
        fixture.registerNotesSteps([home, detail], scenario: scenarioName)
        fixture.register(routes, scenario: scenarioName)
        let arguments = [LoopbackFixtureServer.scenarioArgument, scenarioName]
        fixture.configure(for: arguments)
        app.launchArguments += try seededSession("authorizationCodeGrant") + arguments + extraArguments
        app.launch()
        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 20), "Home did not open")
        openHomeNote(containing: Self.reviewTitle)
        let title = app.textFields["editor_title"]
        let body = app.textViews["editor_body"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "The editor did not open")
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The editor body did not open")
        return (title, body)
    }

    private func heldPatchRoutes(_ count: Int) -> [FixtureRoute] {
        (0..<count).map { _ in
            FixtureRoute(method: "PATCH", path: "/v1/notes/review-note", status: 500, hold: true)
        }
    }

    /// Waits until the keyboard finished sliding in (its frame is inside the screen), not only until it exists.
    private func waitForKeyboardSettled(_ keyboard: XCUIElement, timeout: TimeInterval = 6) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if keyboard.exists, keyboard.frame.minY < app.windows.firstMatch.frame.maxY - 20,
               keyboard.frame.height > 0 { return true }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return keyboard.exists && keyboard.frame.minY < app.windows.firstMatch.frame.maxY - 20
    }

    private func keepScreenshot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    // state:editor-title-kb
    func testEditorTitleKb() throws {
        let (title, _) = try launchReviewNote(content: Self.reviewBody, routes: heldPatchRoutes(2))
        title.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The system keyboard did not appear")
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The keyboard did not slide in")
        title.typeText(" ")
        XCTAssertTrue(waitForStatusLabel("pending sync"), "The pending sync status did not appear")
        XCTAssertTrue(keyboard.exists, "The keyboard closed while capturing the title state")
        XCTAssertFalse(app.buttons["editor_tool_format"].exists, "The toolbar stayed while the title was focused")
        keepScreenshot("editor-title-kb")
    }

    // state:editor-body-kb-dismissed
    func testEditorBodyKbDismissed() throws {
        let (_, body) = try launchReviewNote(content: Self.reviewBody, routes: heldPatchRoutes(2))
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.95)).tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The system keyboard did not appear")
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The keyboard did not slide in")
        body.typeText(" ")
        XCTAssertTrue(waitForStatusLabel("pending sync"), "The pending sync status did not appear")
        XCTAssertTrue(keyboard.exists, "The keyboard closed while capturing the body state")
        keepScreenshot("editor-body-kb-dismissed")
    }

    // state:editor-draft-banner-kb
    func testEditorDraftBannerKb() throws {
        let (_, body) = try launchReviewNote(
            content: Self.reviewBody, extraArguments: ["-UITestDraftWriteFailure", "always"]
        )
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.95)).tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The system keyboard did not appear")
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The keyboard did not slide in")
        body.typeText(" ")
        body.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertTrue(app.buttons["editor_retry"].waitForExistence(timeout: 10), "The draft banner did not appear")
        XCTAssertTrue(keyboard.exists, "The keyboard closed while capturing the draft banner state")
        keepScreenshot("editor-draft-banner-kb")
    }

    // state:editor-body-kb-toolbar
    func testEditorBodyKbToolbar() throws {
        let (_, body) = try launchReviewNote(content: try formattedDocument(), routes: heldPatchRoutes(3))
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.95)).tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The system keyboard did not appear")
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The keyboard did not slide in")
        _ = hasFocus(body)
        body.typeKey(XCUIKeyboardKey.downArrow.rawValue, modifierFlags: .command)
        body.typeText(" ")
        XCTAssertTrue(waitForStatusLabel("pending sync"), "The pending sync status did not appear")
        assertToolbarAboveKeyboard(keyboard)
        keepScreenshot("editor-body-kb-toolbar")
    }

    private func assertToolbarAboveKeyboard(_ keyboard: XCUIElement) {
        let tool = app.buttons["editor_tool_format"]
        XCTAssertTrue(tool.waitForExistence(timeout: 5), "The toolbar is missing")
        XCTAssertLessThanOrEqual(tool.frame.maxY, keyboard.frame.minY, "The toolbar overlaps the keyboard")
        XCTAssertTrue(app.buttons["editor_back"].isHittable, "Back is obscured by the keyboard")
    }

    // state:editor-format-kb-cursor
    func testEditorFormatKbCursor() throws {
        let (_, body) = try launchReviewNote(content: try formattedDocument(), routes: heldPatchRoutes(3))
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.95)).tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The system keyboard did not appear")
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The keyboard did not slide in")
        _ = hasFocus(body)
        body.typeKey(XCUIKeyboardKey.downArrow.rawValue, modifierFlags: .command)
        body.typeText(" ")
        XCTAssertTrue(waitForStatusLabel("pending sync"), "The pending sync status did not appear")
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.05)).tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The keyboard did not stay open")
        app.buttons["editor_tool_format"].tap()
        XCTAssertTrue(markControl("collapse").waitForExistence(timeout: 5), "The format row did not open")
        keepScreenshot("editor-format-kb-cursor")
    }

    // state:editor-format-kb-selection
    func testEditorFormatKbSelection() throws {
        let (_, body) = try launchReviewNote(content: try formattedDocument(), routes: heldPatchRoutes(3))
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.95)).tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The system keyboard did not appear")
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The keyboard did not slide in")
        _ = hasFocus(body)
        body.typeKey(XCUIKeyboardKey.downArrow.rawValue, modifierFlags: .command)
        body.typeText(" ")
        XCTAssertTrue(waitForStatusLabel("pending sync"), "The pending sync status did not appear")
        selectBoldWord(in: body)
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The keyboard did not stay open")
        app.buttons["editor_tool_format"].tap()
        XCTAssertTrue(markControl("collapse").waitForExistence(timeout: 5), "The format row did not open")
        XCTAssertEqual(markControl("bold").value as? String, "active", "The selected word is not bold")
        keepScreenshot("editor-format-kb-selection")
    }

    // state:editor-history-kb
    func testEditorHistoryKb() throws {
        let (_, body) = try launchReviewNote(content: try formattedDocument(), routes: heldPatchRoutes(3))
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.95)).tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The system keyboard did not appear")
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The keyboard did not slide in")
        _ = hasFocus(body)
        body.typeKey(XCUIKeyboardKey.downArrow.rawValue, modifierFlags: .command)
        body.typeText(" ")
        body.typeText(XCUIKeyboardKey.delete.rawValue)
        let undo = app.buttons["editor_tool_undo"]
        let redo = app.buttons["editor_tool_redo"]
        XCTAssertTrue(waitUntilEnabled(undo), "Undo did not become enabled")
        XCTAssertFalse(redo.isEnabled, "Redo became enabled before an undo")
        body.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(waitUntilEnabled(redo), "Redo did not become enabled after undo")
        XCTAssertTrue(undo.isEnabled, "Undo disabled after undoing one of two edits")
        XCTAssertTrue(waitForStatusLabel("pending sync"), "The pending sync status did not appear")
        assertToolbarAboveKeyboard(keyboard)
        keepScreenshot("editor-history-kb")
    }
}
