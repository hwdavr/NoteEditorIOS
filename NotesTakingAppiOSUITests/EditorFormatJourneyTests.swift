import XCTest

/// US-2 formatting on the real keyboard, selection and format row: the toolbar and row above the keyboard, mark
/// controls that keep focus and the selection, and the controls that stay inert.
final class EditorFormatJourneyTests: EditorJourneyTestCase {
    // note-editor#AC-009 note-editor#AC-010 state:UI-24 state:UI-25 state:UI-26
    func testHistoryToolsAndHardwareShortcutsAndReopen() throws {
        let saved = try markedItem
        let body = try openMarkedNote(patchOutcomes: Array(repeating: "saved", count: 6), savedItem: saved)
        let original = try XCTUnwrap(body.value as? String)
        let undo = app.buttons["editor_tool_undo"]
        let redo = app.buttons["editor_tool_redo"]
        XCTAssertFalse(undo.isEnabled)
        selectBoldWord(in: body)
        body.typeKey("x", modifierFlags: [])
        let edited = original.replacingOccurrences(of: Self.boldWord, with: "x")
        XCTAssertEqual(body.value as? String, edited)
        XCTAssertTrue(undo.isEnabled)

        body.typeKey("z", modifierFlags: .command)
        XCTAssertEqual(body.value as? String, original)
        XCTAssertTrue(redo.isEnabled)
        body.typeKey("z", modifierFlags: [.command, .shift])
        XCTAssertEqual(body.value as? String, edited)
        undo.tap()
        XCTAssertEqual(body.value as? String, original)
        redo.tap()
        XCTAssertEqual(body.value as? String, edited)
        XCTAssertTrue(waitForPatches(1))
        let savedBeforeUndo = patchReceipts.count

        undo.tap()
        XCTAssertEqual(body.value as? String, original)
        XCTAssertTrue(waitForPatches(savedBeforeUndo + 1))
        app.buttons["editor_back"].tap()
        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 15))
        openHomeNote(containing: Self.markedNoteName)
        XCTAssertTrue(body.waitForExistence(timeout: 15))
        XCTAssertEqual(body.value as? String, original)
        XCTAssertFalse(undo.isEnabled)
        XCTAssertFalse(redo.isEnabled)
    }

    func testFormulaSheetAcceptsInputAndCancelPreservesNote() throws {
        let body = try openMarkedNote()
        body.tap()
        let original = body.value as? String
        app.buttons["editor_tool_format"].tap()
        let formula = markControl("formula")
        XCTAssertTrue(formula.waitForExistence(timeout: 5))
        XCTAssertTrue(formula.isEnabled)
        formula.tap()
        let source = app.descendants(matching: .any)["formula_source"].firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        let confirm = app.buttons["formula_confirm"]
        XCTAssertFalse(confirm.isEnabled)
        source.tap()
        source.typeText("x^2")
        let enabled = NSPredicate(format: "isEnabled == true")
        expectation(for: enabled, evaluatedWith: confirm)
        waitForExpectations(timeout: 10)
        app.buttons["formula_cancel"].tap()
        XCTAssertFalse(source.waitForExistence(timeout: 1))
        XCTAssertEqual(body.value as? String, original)
        XCTAssertTrue(patchReceipts.isEmpty)
    }

    func testInsertedFormulaCanBeUndoneInTheProductionEditor() throws {
        let body = try openMarkedNote()
        body.tap()
        let original = body.value as? String
        app.buttons["editor_tool_format"].tap()
        markControl("formula").tap()
        let source = app.descendants(matching: .any)["formula_source"].firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        source.tap()
        source.typeText("x^2")
        let confirm = app.buttons["formula_confirm"]
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: confirm)
        waitForExpectations(timeout: 10)
        confirm.tap()
        XCTAssertFalse(source.waitForExistence(timeout: 2))
        let rendered = app.descendants(matching: .any)["editor_formula_rendered"].firstMatch
        XCTAssertTrue(rendered.waitForExistence(timeout: 5))
        XCTAssertEqual(rendered.value as? String, "x^2")
        let collapse = markControl("collapse")
        XCTAssertTrue(collapse.waitForExistence(timeout: 5))
        collapse.tap()
        let undo = app.buttons["editor_tool_undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertTrue(undo.isEnabled)
        undo.tap()
        XCTAssertEqual(body.value as? String, original)
    }

    // note-editor#AC-029 note-editor#AC-030 note-editor#AC-058 note-editor#AC-059 note-editor#AC-060 note-editor#AC-061 state:UI-22
    /// Format opens the row in order above the keyboard with focus and the selection kept; Collapse returns the tools.
    func testFormatRowOpensAboveKeyboardKeepingFocusAndCollapses() throws {
        let body = try openMarkedNote()
        body.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The system keyboard did not appear")
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The keyboard did not slide in")
        assertToolbarAboveKeyboard(keyboard)
        let initialText = body.value as? String
        XCTAssertTrue(app.buttons["editor_tool_link"].isEnabled, "The link control is disabled")
        XCTAssertTrue(app.buttons["editor_tool_checklist"].isEnabled, "The checklist control is disabled")
        XCTAssertTrue(app.buttons["editor_tool_add"].isEnabled, "The add control is disabled")
        for tool in ["mention", "comment", "smile", "undo", "redo"] {
            let button = app.buttons["editor_tool_\(tool)"]
            XCTAssertTrue(button.exists, "The \(tool) control is missing")
            XCTAssertFalse(button.isEnabled, "The \(tool) control is enabled")
        }

        app.buttons["editor_tool_format"].tap()

        XCTAssertTrue(markControl("collapse").waitForExistence(timeout: 5), "Format did not open the row")
        XCTAssertTrue(keyboard.exists, "Opening the row closed the keyboard")
        XCTAssertTrue(hasFocus(body), "Opening the row took the body's focus")
        assertToolbarAboveKeyboard(
            keyboard, identifier: "editor_format_collapse", insetBelowControl: Self.formatRowControlInset
        )
        assertRowOrder()
        XCTAssertFalse(app.buttons["editor_tool_add"].exists, "The tools stayed beside the open row")
        XCTAssertTrue(markControl("link").exists)
        XCTAssertTrue(markControl("link").isEnabled)
        XCTAssertTrue(markControl("formula").exists)
        XCTAssertTrue(markControl("formula").isEnabled)
        XCTAssertEqual(body.value as? String, initialText, "Opening the row changed the note")

        markControl("collapse").tap()
        XCTAssertTrue(
            app.buttons["editor_tool_format"].waitForExistence(timeout: 5), "Collapse did not return the tools"
        )
        XCTAssertTrue(keyboard.exists, "Collapse closed the keyboard")
        XCTAssertTrue(hasFocus(body), "Collapse took the body's focus")
        assertToolbarAboveKeyboard(keyboard)
        XCTAssertTrue(patchReceipts.isEmpty, "Opening and collapsing the row sent a save")
    }

    /// The nine controls follow the design order and each is at least 40 wide (39.8 at the design width) and 48 tall.
    private func assertRowOrder() {
        let names = ["body", "bold", "italic", "underline", "strike", "link", "code", "formula", "collapse"]
        var previousMaxX: CGFloat = 0
        for name in names {
            let frame = markControl(name).frame
            XCTAssertGreaterThanOrEqual(frame.minX, previousMaxX - 1, "\(name) is out of order")
            XCTAssertGreaterThanOrEqual(frame.width, 39.5, "\(name) is narrower than the approved 40 pt")
            XCTAssertGreaterThanOrEqual(frame.height, 48, "\(name) is shorter than 48 pt")
            previousMaxX = frame.maxX
        }
    }

    // note-editor#AC-060 note-editor#AC-066 note-editor#AC-001 note-editor#AC-067 intent#SC-005 intent#SC-010 state:UI-23
    /// A selected bold word shows Bold active; a row control keeps the selection and the keyboard; the save carries
    /// the new marks.
    func testMarkControlsReportStateKeepSelectionAndSaveMarks() throws {
        let saved = try noteItem(
            id: noteSyncID, name: Self.markedNoteName,
            content: markedDocument([
                [("Discuss ", []), (Self.boldWord, ["bold", "italic"]), (" today", [])], [("Second line", [])]
            ]),
            version: 2
        )
        let body = try openMarkedNote(savedItem: saved)
        selectBoldWord(in: body)
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The system keyboard did not appear")
        app.buttons["editor_tool_format"].tap()
        XCTAssertTrue(markControl("bold").waitForExistence(timeout: 5), "The row did not open")

        XCTAssertEqual(markControl("bold").value as? String, "active", "Bold is not active for the bold word")
        XCTAssertEqual(markControl("italic").value as? String, "inactive", "Italic is active for the bold word")
        XCTAssertEqual(markControl("bold").label, "Bold")
        XCTAssertTrue(markControl("bold").isSelected, "Bold is active but not selected for the screen reader")

        markControl("italic").tap()
        XCTAssertEqual(markControl("italic").value as? String, "active", "Italic did not turn on")
        XCTAssertEqual(markControl("bold").value as? String, "active", "Italic dropped Bold")
        XCTAssertTrue(keyboard.exists, "A row control closed the keyboard")

        XCTAssertTrue(waitForPatches(1), "The formatting-only change was never saved")
        let content = try XCTUnwrap(try jsonObject(patchReceipts.last?.body)["content"] as? String)
        XCTAssertTrue(content.contains("\"bold\"") && content.contains("\"italic\""), "The save lost the marks")
        XCTAssertEqual(body.value as? String, "Discuss roadmap today\nSecond line", "Formatting changed the text")
        app.buttons["editor_back"].tap()
        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 15), "Back did not return to Home")
        openHomeNote(containing: Self.markedNoteName)
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The formatted note did not reopen")
        XCTAssertEqual(body.value as? String, "Discuss roadmap today\nSecond line")
        selectBoldWord(in: body)
        app.buttons["editor_tool_format"].tap()
        XCTAssertEqual(markControl("bold").value as? String, "active", "The reopened note lost Bold")
        XCTAssertEqual(markControl("italic").value as? String, "active", "The reopened note lost Italic")
    }

    // note-editor#AC-002 note-editor#AC-003 note-editor#AC-065
    /// Body clears the marks of the selection; a mark toggled at a cursor applies to the next typing only.
    func testBodyClearsMarksAndCursorToggleAppliesToNewTyping() throws {
        let body = try openMarkedNote()
        selectBoldWord(in: body)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        app.buttons["editor_tool_format"].tap()
        markControl("body").tap()
        XCTAssertEqual(markControl("bold").value as? String, "inactive", "Body left Bold on")

        body.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.95)).tap()
        markControl("underline").tap()
        XCTAssertEqual(markControl("underline").value as? String, "active", "The cursor toggle did not show")
        body.typeText("Z")
        XCTAssertTrue(waitForPatches(2), "The typed character was never saved")
        let content = try XCTUnwrap(try jsonObject(patchReceipts.last?.body)["content"] as? String)
        XCTAssertTrue(content.contains("\"underline\""), "The typed character did not take the toggled mark")
        XCTAssertFalse(content.contains("\"bold\""), "Body did not clear the bold word")
    }
}
