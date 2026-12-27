import XCTest

/// Code blocks in the shipped app: adding, saving and recovering them, their options, and the real keyboard and finger.
/// The shared editor fixture launches the app under test through its `XCUIApplication`.
final class EditorCodeJourneyTests: EditorJourneyTestCase {
    // state:code-block-keyboard code-blocks#AC-001 code-blocks#AC-009 code-blocks#AC-014 code-blocks#AC-025
    // code-blocks#AC-026 document-blocks#AC-001 note-editor#AC-029 note-editor#AC-030 note-editor#AC-160
    // note-editor#AC-161 note-editor#AC-162 note-editor#AC-163 note-editor#AC-187 keyboard-open:code_block_input
    func testTheCodeTileAddsABlockThatIsTypedInAndSaved() throws {
        try open(try codeItem([paragraph("p1", "Intro")]))
        tapEndOfFirstLine(textField)
        _ = shownKeyboard()

        app.buttons["editor_tool_add"].tap()
        let tile = app.buttons["editor_block_code"]
        XCTAssertTrue(tile.appears(within: 5))
        XCTAssertTrue(tile.isEnabled, "The Code tile is off")
        tile.tap()

        XCTAssertTrue(codeField.appears(within: 5), "No code card")
        let keyboard = shownKeyboard()
        codeField.typeText("val x")
        XCTAssertEqual(codeField.value as? String, "val x")
        XCTAssertEqual(codeField.label, "Code, Plain Text", "The field is not named for a screen reader")
        XCTAssertEqual(app.buttons["code_more"].label, "Code options")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "No software keyboard")
        XCTAssertTrue(codeField.frame.maxY <= keyboard.frame.minY, "The keyboard covers the code")
        XCTAssertFalse(app.buttons["editor_tool_format"].isEnabled, "Format is on inside code")
        XCTAssertFalse(app.buttons["editor_tool_add"].isEnabled, "Add is on inside code")
        // Code has no suggestion bar, and the keyboard element then starts at its keys, below the keyboard's edge.
        let toolbarGap = keyboard.frame.minY - app.buttons["editor_tool_add"].frame.maxY
        XCTAssertTrue((0...24).contains(toolbarGap), "The toolbar is not directly above the keyboard: \(toolbarGap)")
        XCTAssertTrue(app.buttons["editor_tool_undo"].isEnabled, "Undo is off inside code")
        XCTAssertTrue(waitForSave(containing: "\"text\":\"val x\""), "The code was never saved")
        XCTAssertTrue(waitForSave(containing: "\"type\":\"code\""), "It was not saved as a code block")
    }

    // code-blocks#AC-006 keyboard-dismiss:code_block_input
    func testSwipingDownClosesTheKeyboardFromCodeAndPutsTheToolbarBack() throws {
        try open(try codeItem([paragraph("p1", "Intro"), code("c1", "a")]))
        let add = app.buttons["editor_tool_add"]
        XCTAssertTrue(add.appears(within: 10))
        let closedBottom = add.frame.maxY
        codeField.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "No software keyboard")
        let keyboard = shownKeyboard()
        XCTAssertTrue(add.frame.maxY <= keyboard.frame.minY, "The keyboard covers the toolbar")

        // Drag from the text above the code down across the keyboard to the bottom edge of the screen.
        textField.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(
            forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)))

        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 10), "The keyboard stayed open")
        XCTAssertEqual(add.frame.maxY, closedBottom, accuracy: 1, "The toolbar did not go back down")
    }

    // code-blocks#AC-025 code-blocks#AC-026
    func testACodeDraftSurvivesLeavingAndRestart() throws {
        try open(try codeItem([paragraph("p1", "Intro"), code("c1", "a")]), refetches: 3, outcomes: ["saved"],
                 heldPatch: 0)
        tapEndOfFirstLine(codeField)
        _ = shownKeyboard()
        codeField.typeText("bc")
        XCTAssertTrue(waitForReceipt("PATCH", path: "/v1/notes/\(noteSyncID)"), "The edit was never sent")
        app.buttons["editor_back"].tap()
        XCTAssertTrue(app.buttons["home_floating_add"].appears(within: 15), "Back did not return to Home")

        app.terminate()
        app.launchArguments = ["-UITesting", "-UITestAPIBaseURL", fixture.baseURL.absoluteString,
                               LoopbackFixtureServer.scenarioArgument, Self.saveScenario]
        fixture.configure(for: app.launchArguments)
        app.launch()
        XCTAssertTrue(app.buttons["home_floating_add"].appears(within: 20), "Home did not open again")
        openHomeNote(containing: "Snippets")

        XCTAssertTrue(codeField.appears(within: 15), "The draft lost its code block")
        XCTAssertEqual(codeField.value as? String, "abc")
        XCTAssertEqual(textField.value as? String, "Intro")
    }

    // state:code-block-conflict code-blocks#AC-026 code-blocks#AC-027
    func testAConflictingDraftShowsItsCodeWithCopyOnly() throws {
        try open(try codeItem([paragraph("p1", "Intro"), code("c1", "a")]), outcomes: ["conflict"], heldPatch: 0,
                 afterEditor: [try latestStep()])
        tapEndOfFirstLine(codeField)
        _ = shownKeyboard()
        codeField.typeText("bc")
        XCTAssertTrue(waitForReceipt("PATCH", path: "/v1/notes/\(noteSyncID)"), "The edit was never sent")
        fixture.releaseHeldResponses()

        XCTAssertTrue(app.buttons["editor_view_draft"].appears(within: 15), "No conflict dialog")
        app.buttons["editor_view_draft"].tap()
        XCTAssertTrue(codeField.appears(within: 10), "The draft view has no code card")
        XCTAssertEqual(codeField.value as? String, "abc")
        app.buttons["code_more"].tap()
        XCTAssertTrue(app.buttons["code_option_copy"].appears(within: 5))
        XCTAssertFalse(app.buttons["code_option_delete"].exists, "A kept draft can be changed")
    }

    // state:code-block-options code-blocks#AC-004 code-blocks#AC-005 code-blocks#AC-032
    // code-blocks#AC-047 code-blocks#AC-052 code-blocks#AC-053 code-blocks#AC-055
    func testOptionsCopyTheCodeAndDeleteTheBlock() throws {
        try open(try codeItem([paragraph("p1", "Intro"), code("c1", "val a = 1\n  a")]))
        XCTAssertTrue(codeField.appears(within: 10))

        app.buttons["code_more"].tap()
        XCTAssertEqual(app.buttons["code_option_copy"].label, "Copy")
        XCTAssertEqual(app.buttons["code_option_delete"].label, "Delete")
        let heading = element("code_options_heading")
        XCTAssertTrue(heading.label.contains("Code options"), "The sheet has no heading")
        XCTAssertTrue(heading.label.contains("Kotlin"), "The sheet does not name the block's language")
        app.buttons["code_option_copy"].tap()
        XCTAssertTrue(element("code_copied").appears(within: 5), "Copied is not shown")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "Copy opened the keyboard")

        tapEndOfFirstLine(textField)
        _ = shownKeyboard()
        textField.press(forDuration: 1.2)
        let paste = app.menuItems["Paste"]
        XCTAssertTrue(paste.appears(within: 5), "No Paste action")
        paste.tap()
        XCTAssertEqual(textField.value as? String, "Introval a = 1\n  a", "The copied code changed")
        XCTAssertEqual(app.textViews.matching(identifier: "code_block_input").count, 1, "Paste made a code block")
        app.buttons["editor_tool_undo"].tap()

        app.buttons["code_more"].tap()
        XCTAssertTrue(app.buttons["code_option_delete"].appears(within: 5))
        XCTAssertFalse(app.keyboards.firstMatch.exists, "The sheet left the keyboard open")
        app.buttons["code_option_delete"].tap()
        XCTAssertFalse(codeField.appears(within: 1), "The block is still there")
        XCTAssertEqual(textField.value as? String, "Intro")
        app.buttons["editor_tool_undo"].tap()
        XCTAssertTrue(codeField.appears(within: 5), "Undo did not bring the block back")
        XCTAssertEqual(codeField.value as? String, "val a = 1\n  a")
    }

    // state:code-block-readonly code-blocks#AC-011 code-blocks#AC-027 code-blocks#AC-049 code-blocks#AC-053
    func testAReadOnlyNoteOffersOnlyCopy() throws {
        try open(try codeItem([code("c1", "x"), code("c2", ""), code("c3", "1\n2\n3")], access: "read_only"))
        XCTAssertTrue(codeField.appears(within: 10))
        XCTAssertFalse(app.buttons["code_language"].exists, "A read-only note offers to change the language")
        // An empty block has its first line; each further line is one line height more.
        let fields = app.textViews.matching(identifier: "code_block_input")
        XCTAssertEqual(fields.element(boundBy: 1).frame.height, fields.element(boundBy: 0).frame.height, accuracy: 1)
        XCTAssertEqual(fields.element(boundBy: 2).frame.height - fields.element(boundBy: 0).frame.height, 40,
                       accuracy: 2)
        app.buttons.matching(identifier: "code_more").element(boundBy: 1).tap()
        XCTAssertTrue(app.buttons["code_option_copy"].appears(within: 5))
        XCTAssertFalse(app.buttons["code_option_copy"].isEnabled, "Copy is offered on an empty block")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        XCTAssertTrue(app.buttons["code_option_copy"].waitForNonExistence(timeout: 5))

        fields.element(boundBy: 0).tap()
        XCTAssertFalse(app.keyboards.firstMatch.waitForExistence(timeout: 2), "Read-only code opened the keyboard")
        app.buttons.matching(identifier: "code_more").element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["code_option_copy"].appears(within: 5))
        XCTAssertFalse(app.buttons["code_option_delete"].exists, "Delete is offered on a read-only note")
        XCTAssertTrue(patchReceipts.isEmpty)
    }

    // code-blocks#AC-013
    func testWithLargeTextTheCardAndItsOptionsStayReachable() throws {
        try open(try codeItem([code("c1", "x")]),
                 arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        XCTAssertTrue(codeField.appears(within: 10))
        let language = element("code_language")
        let more = app.buttons["code_more"]

        XCTAssertTrue(language.isHittable && codeField.isHittable && more.isHittable)
        XCTAssertGreaterThanOrEqual(more.frame.minY, language.frame.maxY - 1, "The controls did not wrap below")
        XCTAssertLessThanOrEqual(more.frame.maxX, app.windows.firstMatch.frame.maxX)
        more.tap()
        XCTAssertTrue(app.buttons["code_option_copy"].appears(within: 5))
        XCTAssertTrue(app.buttons["code_option_copy"].isHittable && app.buttons["code_option_delete"].isHittable)
    }

    // code-blocks#AC-012 code-blocks#AC-015 note-editor#AC-058 note-editor#AC-062
    /// A finger: sideways moves the long line only, up and down moves the note, and a tap moves the cursor between
    /// text and code with the keyboard staying open.
    func testDraggingAndTappingInAndAroundACodeCard() throws {
        let long = "let value = " + String(repeating: "abcdefgh ", count: 20)
        let lines = ([long] + (2...30).map { "line \($0)" }).joined(separator: "\n")
        try open(try codeItem([paragraph("p1", "Intro"), code("c1", lines), paragraph("p2", "After")]))
        XCTAssertTrue(codeField.appears(within: 10))
        let language = element("code_language")

        let start = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 300, dy: codeField.frame.minY + 10))
        let fieldBefore = codeField.frame
        let headerBefore = language.frame
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -200, dy: 0)))
        XCTAssertLessThan(codeField.frame.minX, fieldBefore.minX - 50, "The long line did not scroll sideways")
        XCTAssertEqual(language.frame.minX, headerBefore.minX, accuracy: 1, "The card moved sideways")
        XCTAssertEqual(language.frame.minY, headerBefore.minY, accuracy: 1, "The note moved on a sideways drag")

        let lower = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 200, dy: codeField.frame.minY + 200))
        lower.press(forDuration: 0.05, thenDragTo: lower.withOffset(CGVector(dx: 0, dy: -150)))
        XCTAssertLessThan(language.frame.minY, headerBefore.minY - 50, "A drag up on the code did not scroll the note")
        lower.press(forDuration: 0.05, thenDragTo: lower.withOffset(CGVector(dx: 0, dy: 300)))

        tapEndOfFirstLine(textField)
        let keyboard = shownKeyboard()
        textField.typeText("!")
        XCTAssertEqual(textField.value as? String, "Intro!")
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 120, dy: codeField.frame.minY + 30)).tap()
        XCTAssertTrue(keyboard.exists, "The keyboard closed on the way into code")
        app.typeText("?")
        XCTAssertTrue((codeField.value as? String)?.contains("?") == true, "The tap did not move the cursor to code")
        textField.tap()
        XCTAssertTrue(keyboard.exists, "The keyboard closed on the way back to text")
        app.typeText("#")
        XCTAssertTrue((textField.value as? String)?.contains("#") == true, "The tap did not move the cursor to text")

        app.buttons["editor_tool_format"].tap()
        XCTAssertTrue(app.buttons["editor_format_bold"].appears(within: 5), "The format row did not open")
        XCTAssertTrue(app.buttons["editor_format_bold"].isEnabled)
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 120, dy: codeField.frame.minY + 30)).tap()
        XCTAssertFalse(app.buttons["editor_format_bold"].isEnabled, "Bold is on inside code")
    }

    // code-blocks#AC-007
    func testEnterAddsACodeLine() throws {
        try open(try codeItem([code("c1", "a")]))
        XCTAssertTrue(codeField.appears(within: 10))
        codeField.tap()
        _ = shownKeyboard()
        tapEndOfFirstLine(codeField)
        codeField.typeText("\nb")
        XCTAssertEqual(codeField.value as? String, "a\nb", "Enter did not add a code line")
        XCTAssertTrue(waitForSave(containing: "\"text\":\"a\\nb\""), "The new code line was never saved")
    }

    // code-blocks#AC-010 code-blocks#AC-017
    /// Select All inside code selects only that block: the code is replaced and the body text stays.
    func testSelectAllInCodeStaysInTheBlock() throws {
        try open(try codeItem([paragraph("p1", "Intro"), code("c1", "abc")]))
        XCTAssertTrue(codeField.appears(within: 10))
        codeField.tap()
        _ = shownKeyboard()
        tapEndOfFirstLine(codeField)
        codeField.typeText("q")
        XCTAssertEqual(codeField.value as? String, "abcq")
        codeField.press(forDuration: 1.2)
        let selectAll = app.menuItems["Select All"]
        XCTAssertTrue(selectAll.appears(within: 5), "No Select All action")
        selectAll.tap()
        XCTAssertFalse(app.buttons["editor_tool_format"].isEnabled, "Format is on for selected code")
        XCTAssertFalse(app.buttons["editor_tool_add"].isEnabled, "Add is on for selected code")
        XCTAssertTrue(app.buttons["editor_tool_undo"].isEnabled, "Undo is off for selected code")
        codeField.typeText("z")
        XCTAssertEqual(codeField.value as? String, "z", "Select All did not stay in the code block")
        XCTAssertEqual(textField.value as? String, "Intro", "The body text changed")
    }

    // code-blocks#AC-016
    func testTappingEmptySpaceBelowTheLastBlockStartsALine() throws {
        try open(try codeItem([paragraph("p1", "Intro"), code("c1", "ab")]))
        XCTAssertTrue(codeField.appears(within: 10))
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 200, dy: codeField.frame.maxY + 30)).tap()
        _ = shownKeyboard()
        app.typeText("x")
        XCTAssertEqual(codeField.value as? String, "ab", "The tap changed the code block")
        XCTAssertTrue(waitForSave(containing: "\"text\":\"x\""), "The line below the block was never saved")
    }

    // code-blocks#AC-019
    /// Backspace at the start of a code block removes nothing, neither the code nor the text before it.
    func testBackspaceAtTheStartOfACodeBlockChangesNothing() throws {
        try open(try codeItem([paragraph("p1", "Intro"), code("c1", "ab")]))
        XCTAssertTrue(codeField.appears(within: 10))
        codeField.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 4, dy: 10)).tap()
        let keyboard = shownKeyboard()
        tapKeys(["delete"])
        XCTAssertEqual(codeField.value as? String, "ab", "Backspace changed the code")
        XCTAssertEqual(textField.value as? String, "Intro", "Backspace removed text before the block")
        XCTAssertTrue(keyboard.exists, "Backspace at the start of the block closed the keyboard")
    }

    // code-blocks#AC-021
    /// Backspace at the start of a text line after a block removes nothing, neither the block nor the line.
    func testBackspaceAtTheStartOfTextAfterACodeBlockChangesNothing() throws {
        try open(try codeItem([code("c1", "ab"), paragraph("p1", "Intro")]))
        XCTAssertTrue(codeField.appears(within: 10))
        textField.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 4, dy: 10)).tap()
        _ = shownKeyboard()
        tapKeys(["delete"])
        XCTAssertEqual(codeField.value as? String, "ab", "Backspace removed the block above")
        XCTAssertEqual(textField.value as? String, "Intro", "Backspace changed the text after the block")
    }

    // code-blocks#AC-020
    /// Backspace on a blank line directly after a block removes that line only. The cursor then sits at the end of the
    /// code, so typing goes there and the saved note has no paragraph left.
    func testBackspaceOnABlankLineAfterACodeBlockRemovesOnlyThatLine() throws {
        try open(try codeItem([code("c1", "ab"), paragraph("p1", "")]))
        XCTAssertTrue(codeField.appears(within: 10))
        textField.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 4, dy: 10)).tap()
        let keyboard = shownKeyboard()
        tapKeys(["delete"])
        XCTAssertEqual(codeField.value as? String, "ab", "Backspace changed the code")
        XCTAssertTrue(keyboard.exists, "Backspace on the blank line closed the keyboard")
        app.typeText("x")
        XCTAssertEqual(codeField.value as? String, "abx", "The cursor did not go to the end of the code")
        XCTAssertTrue(waitForSave(containing: "\"text\":\"abx\""), "The code block was never saved")
        let contents = patchReceipts.compactMap { (try? jsonObject($0.body))?["content"] as? String }
        let content = contents.first { $0.contains("\"text\":\"abx\"") } ?? ""
        XCTAssertFalse(content.contains("\"type\":\"paragraph\""), "The blank line after the block was not removed")
    }

    // code-blocks#AC-048
    /// Copy shows its feedback once and leaves the reader where they were: no keyboard opens and neither field's text
    /// changes. The spoken announcement is posted through UIAccessibility, which XCUITest cannot read, so it is not
    /// asserted here.
    func testCopyShowsItsFeedbackOnceAndKeepsFocusWhere() throws {
        try open(try codeItem([paragraph("p1", "Intro"), code("c1", "val a")]))
        XCTAssertTrue(codeField.appears(within: 10))
        app.buttons["code_more"].tap()
        app.buttons["code_option_copy"].tap()
        XCTAssertTrue(element("code_copied").appears(within: 5), "Copied is not shown")
        XCTAssertEqual(app.staticTexts.matching(identifier: "code_copied").count, 1,
                       "The copied feedback is not one text")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "Copy opened the keyboard")
        XCTAssertEqual(codeField.value as? String, "val a", "Copy changed the code")
        XCTAssertEqual(textField.value as? String, "Intro", "Copy changed the body")
    }

    // code-blocks#AC-008
    /// Code copied from its options and pasted into a code block stays in that block as plain text.
    func testPasteIntoCodeStaysInTheBlock() throws {
        try open(try codeItem([paragraph("p1", "Intro"), code("c1", "val a")]))
        XCTAssertTrue(codeField.appears(within: 10))
        app.buttons["code_more"].tap()
        app.buttons["code_option_copy"].tap()
        XCTAssertTrue(element("code_copied").appears(within: 5), "Copied is not shown")

        tapEndOfFirstLine(codeField)
        _ = shownKeyboard()
        codeField.press(forDuration: 1.2)
        let paste = app.menuItems["Paste"]
        XCTAssertTrue(paste.appears(within: 5), "No Paste action")
        paste.tap()
        XCTAssertEqual(codeField.value as? String, "val aval a", "The paste did not stay in the code block")
        XCTAssertEqual(app.textViews.matching(identifier: "code_block_input").count, 1, "Paste made a code block")
        XCTAssertEqual(textField.value as? String, "Intro", "The body text changed")
    }

    // code-blocks#AC-054
    /// Dismissing the options sheet changes nothing: the code, the body and the block stay as they were.
    func testDismissingTheOptionsChangesNothing() throws {
        try open(try codeItem([paragraph("p1", "Intro"), code("c1", "val a")]))
        XCTAssertTrue(codeField.appears(within: 10))
        app.buttons["code_more"].tap()
        XCTAssertTrue(app.buttons["code_option_delete"].appears(within: 5))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        XCTAssertTrue(app.buttons["code_option_delete"].waitForNonExistence(timeout: 5), "The sheet did not close")
        XCTAssertEqual(codeField.value as? String, "val a", "Dismissing changed the code")
        XCTAssertEqual(textField.value as? String, "Intro", "Dismissing changed the body")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "Dismissing opened the keyboard")
    }

    // code-blocks#AC-034
    /// Code copied from its options and pasted outside the body arrives as plain text, with no code block.
    func testCodeCopiedAndPastedIntoTheTitleIsPlainText() throws {
        try open(try codeItem([paragraph("p1", "Intro"), code("c1", "val a")]))
        XCTAssertTrue(codeField.appears(within: 10))
        app.buttons["code_more"].tap()
        app.buttons["code_option_copy"].tap()
        XCTAssertTrue(element("code_copied").appears(within: 5), "Copied is not shown")

        let title = app.textFields["editor_title"]
        title.tap()
        _ = shownKeyboard()
        title.press(forDuration: 1.2)
        let paste = app.menuItems["Paste"]
        XCTAssertTrue(paste.appears(within: 5), "No Paste action")
        paste.tap()
        XCTAssertTrue((title.value as? String)?.contains("val a") == true, "The copied code was not pasted as text")
        XCTAssertEqual(app.textViews.matching(identifier: "code_block_input").count, 1, "Paste made a code block")
    }
}
