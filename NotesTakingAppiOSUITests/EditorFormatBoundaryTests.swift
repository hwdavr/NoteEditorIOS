import XCTest

/// US-2 platform boundary and journeys: marked-text input with the Pinyin keyboard, plain copy and paste, the
/// formatted note and draft round trips, a read-only note and a formatted conflict draft.
final class EditorFormatBoundaryTests: EditorJourneyTestCase {
    private func relaunchSameAccount() {
        app.terminate()
        app.launchArguments = ["-UITesting", "-UITestAPIBaseURL", fixture.baseURL.absoluteString,
                               LoopbackFixtureServer.scenarioArgument, scenarioName]
        fixture.configure(for: app.launchArguments)
        app.launch()
    }

    private func openNewNote() throws -> (title: XCUIElement, body: XCUIElement) {
        let scenario = try SharedScenario.load("home-preview-items.json")
        return try launchNewDraftEditor(scenario: scenario, writeFailure: "none")
    }

    private func format(_ name: String) -> XCUIElement { app.buttons["editor_format_\(name)"] }

    // note-editor#AC-111 note-editor#AC-074 intent#SC-008 state:UI-19
    /// Production journey: format new typing, leave, restart, reopen from the real Keychain-backed draft store, and
    /// find the same marks and text.
    func testFormattedDraftSurvivesLeavingAndRestart() throws {
        let (title, body) = try openNewNote()
        title.tap()
        title.typeText("Format draft")
        body.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 30, dy: 10)).tap()
        XCTAssertTrue(hasFocus(body), "The body did not take keyboard focus")
        app.buttons["editor_tool_format"].tap()
        XCTAssertTrue(hasFocus(body), "Opening formatting took the body's focus")
        format("bold").tap()
        body.typeText("roadmap")
        format("bold").tap()
        body.typeText(" plain")
        XCTAssertEqual(body.value as? String, "roadmap plain", "Typing with a mark toggled changed the text")
        format("formula").tap()
        let formulaSource = app.textFields["formula_source"]
        XCTAssertTrue(formulaSource.waitForExistence(timeout: 10), "The formula editor did not appear")
        formulaSource.tap()
        formulaSource.typeText("x^2")
        let formulaConfirm = app.buttons["formula_confirm"]
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: formulaConfirm)
        waitForExpectations(timeout: 10)
        formulaConfirm.tap()
        let renderedFormula = app.descendants(matching: .any)["editor_formula_rendered"].firstMatch
        XCTAssertTrue(renderedFormula.waitForExistence(timeout: 10), "The inserted formula did not render")
        XCTAssertEqual(renderedFormula.value as? String, "x^2")
        app.buttons["editor_back"].tap()
        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 15), "Back did not return to Home")
        relaunchSameAccount()
        openHomeNote(containing: "Format draft")
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The restored draft did not reopen")
        XCTAssertTrue((body.value as? String)?.contains("roadmap plain") == true, "The restored draft lost text")
        XCTAssertTrue(renderedFormula.waitForExistence(timeout: 15), "The restored formula did not render")
        XCTAssertEqual(renderedFormula.value as? String, "x^2", "The restored formula source changed")
        renderedFormula.tap()
        let restoredSource = app.textFields["formula_source"]
        XCTAssertTrue(restoredSource.waitForExistence(timeout: 10), "The restored formula did not open for editing")
        XCTAssertEqual(restoredSource.value as? String, "x^2", "The restored formula source is not editable")
        app.buttons["formula_cancel"].tap()
        body.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 30, dy: 10)).doubleTap()
        app.buttons["editor_tool_format"].tap()
        XCTAssertEqual(format("bold").value as? String, "active", "The restored draft lost its bold mark")
    }

    // note-editor#AC-049 intent#SC-010
    /// Copy then paste inserts exactly the copied text without altering the rest. That the pasteboard holds plain
    /// text only is `FormattedRenderingTests` (the test runner must not read the app's pasteboard: it blocks on the
    /// system paste prompt).
    func testCopyAndPasteCarryPlainTextOnly() throws {
        let body = try openMarkedNote()
        selectBoldWord(in: body)
        let copy = app.menuItems["Copy"].exists ? app.menuItems["Copy"] : app.buttons["Copy"]
        XCTAssertTrue(copy.waitForExistence(timeout: 5), "The Copy action did not appear")
        copy.tap()

        body.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.95)).tap()
        body.press(forDuration: 1.2)
        let paste = app.menuItems["Paste"].exists ? app.menuItems["Paste"] : app.buttons["Paste"]
        XCTAssertTrue(paste.waitForExistence(timeout: 5), "The Paste action did not appear")
        paste.tap()
        let text = body.value as? String ?? ""
        XCTAssertEqual(text.components(separatedBy: Self.boldWord).count - 1, 2, "Paste altered the text")
        XCTAssertTrue(waitForPatches(1), "The pasted text was never saved")
    }

    // note-editor#AC-049 intent#SC-010
    /// Marked text from the enabled Pinyin keyboard commits whole, with the marks following the committed text.
    func testPinyinMarkedTextCommitsWithoutLossAndKeepsMarks() throws {
        let (_, body) = try openNewNote()
        body.tap()
        app.buttons["editor_tool_format"].tap()
        body.typeText("abc")
        selectPinyinKeyboard()
        format("bold").tap()
        for key in ["n", "i", "h", "a", "o"] { app.keys[key].tap() }
        let candidate = app.staticTexts["你好"].exists ? app.staticTexts["你好"] : app.buttons["你好"]
        XCTAssertTrue(candidate.waitForExistence(timeout: 10), "The Pinyin keyboard offered no candidate for nihao")
        candidate.tap()

        let text = body.value as? String ?? ""
        XCTAssertEqual(text, "abc你好", "Marked-text input lost or altered text")
        XCTAssertEqual(format("bold").value as? String, "active", "Bold did not follow the committed text")
    }

    /// Switches with the globe key until the Pinyin keyboard is up; a missing keyboard fails the test.
    private func selectPinyinKeyboard() {
        let globe = app.buttons["Next keyboard"]
        XCTAssertTrue(globe.waitForExistence(timeout: 5), "No Next keyboard key: the Pinyin keyboard is not enabled")
        var seen: [String] = []
        for _ in 0..<4 where !isPinyinKeyboard {
            globe.tap()
            Thread.sleep(forTimeInterval: 1.5)
            seen.append(keyLabels)
        }
        XCTAssertTrue(isPinyinKeyboard, "The Pinyin keyboard is not up after switching; keyboards seen: \(seen)")
    }

    private var keyLabels: String {
        app.keyboards.firstMatch.keys.allElementsBoundByIndex.map(\.label).joined(separator: "|")
    }

    /// The simulator's Pinyin keyboard labels its delete and numbers keys 删除 and 数字 (read from its key tree).
    private var isPinyinKeyboard: Bool {
        let keys = app.keyboards.firstMatch.keys
        return keys["删除"].exists && keys["数字"].exists
    }

    // note-editor#AC-055 note-editor#AC-011 state:UI-18
    /// A read-only note shows its text, cannot change, and has Format disabled.
    func testReadOnlyNoteHasFormatDisabledAndInertBody() throws {
        var item = try markedItem
        item["accessRole"] = "read_only"
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        try launchSaveHome(scenario: syncSave, items: [item])
        openHomeNote(containing: Self.markedNoteName)
        let body = app.textViews["editor_body"]
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The read-only note did not open")
        XCTAssertEqual(body.value as? String, "Discuss roadmap today\nSecond line", "The read-only text differs")
        body.tap()
        XCTAssertFalse(app.keyboards.firstMatch.waitForExistence(timeout: 2), "A read-only note opened editable")
        XCTAssertTrue(app.staticTexts["editor_sync_status"].label.contains("Read-only"), "Read-only is not shown")
        XCTAssertFalse(app.buttons["editor_tool_format"].isEnabled, "Format is enabled for a read-only note")
        app.buttons["editor_tool_format"].tap()
        XCTAssertFalse(format("bold").exists, "Format opened the row on a read-only note")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "editor-readonly-marked"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(patchReceipts.isEmpty, "A read-only note sent a save")
    }

    // note-editor#AC-077 note-editor#AC-078 intent#SC-008 state:UI-20
    /// The conflicting draft shows read-only with no toolbar, and Copy puts its plain text on the pasteboard.
    func testConflictDraftIsFormattedReadOnlyAndCopiesPlainText() throws {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        try launchSaveHome(
            scenario: syncSave, items: [try markedItem], patchOutcomes: ["conflict"], heldPatch: 0
        )
        openHomeNote(containing: Self.markedNoteName)
        let body = app.textViews["editor_body"]
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The marked note did not open")
        selectBoldWordAndFormat(body)
        XCTAssertTrue(waitForReceipt("PATCH", path: "/v1/notes/\(noteSyncID)"), "The edit was never sent")
        fixture.releaseHeldResponses()
        XCTAssertTrue(app.buttons["editor_view_draft"].waitForExistence(timeout: 15), "No conflict dialog")
        app.buttons["editor_view_draft"].tap()

        let draft = app.staticTexts["editor_draft_body"]
        XCTAssertTrue(draft.waitForExistence(timeout: 10), "The draft view did not open")
        XCTAssertEqual(draft.label, "Discuss roadmap today\nSecond line", "The draft text differs")
        XCTAssertTrue(app.buttons["editor_copy_draft"].exists, "The draft view offers no Copy")
        XCTAssertFalse(app.buttons["editor_tool_format"].exists, "The draft view shows the toolbar")
        XCTAssertFalse(app.textViews["editor_body"].exists, "The conflict draft is editable")
        let changesBefore = UIPasteboard.general.changeCount
        app.buttons["editor_copy_draft"].tap()
        let deadline = Date().addingTimeInterval(5)
        while UIPasteboard.general.changeCount == changesBefore && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertNotEqual(UIPasteboard.general.changeCount, changesBefore, "Copy draft did not write the pasteboard")
        // The runner never reads the text itself (a read blocks on the system paste prompt); the plain text is
        // `draftPlainText` in the view-model tests.
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "editor-conflict-draft-formatted"
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func selectBoldWordAndFormat(_ body: XCUIElement) {
        selectBoldWord(in: body)
        app.buttons["editor_tool_format"].tap()
        format("italic").tap()
    }
}
