import XCTest

private struct FormulaReviewSheetControls {
    let source: XCUIElement
    let confirm: XCUIElement
    let cancel: XCUIElement
}

extension EditorReviewStructureTests {
    private func captureFormulaState(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func configureFormulaReviewNote(
        content: String, accessRole: String = "full_access"
    ) throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        guard let mock = (scenario.json["apiMocks"] as? [[String: Any]])?.first,
              let sourceItems = mock["response"] as? [[String: Any]],
              let sourceItem = sourceItems.first(where: { $0["id"] as? String == "note-1" }) else {
            throw SharedScenarioError.malformed("home-preview-items.json#apiMocks[0].response.note-1")
        }
        var selected = sourceItem
        selected["id"] = "review-note"
        selected["name"] = Self.reviewTitle
        selected["content"] = content
        selected["accessRole"] = accessRole
        let items = sourceItems.map { ($0["id"] as? String) == "note-1" ? selected : $0 }
        let home = try NotesFixture.homePreviewSteps(scenario: scenario, items: items)[0]
        let encoded = try JSONSerialization.data(withJSONObject: items)
        let detail = NotesStep(authorization: home.authorization, status: 200, body: encoded, hold: false)
        fixture.registerNotesSteps([home, detail], scenario: "formula-review-structure")
        fixture.configure(for: [LoopbackFixtureServer.scenarioArgument, "formula-review-structure"])
        app.launchArguments += try seededSession("authorizationCodeGrant")
            + [LoopbackFixtureServer.scenarioArgument, "formula-review-structure"]
    }

    private func launchFormulaReviewNote(
        content: String, accessRole: String = "full_access"
    ) throws -> (title: XCUIElement, body: XCUIElement) {
        try configureFormulaReviewNote(content: content, accessRole: accessRole)
        app.launch()
        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 20), "Home did not open")
        openHomeNote(containing: Self.reviewTitle)
        let title = app.textFields["editor_title"]
        let body = app.textViews["editor_body"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "The editor did not open")
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The editor body did not open")
        return (title, body)
    }

    private func openFormulaReviewNote(
        _ source: String = "x^2", accessRole: String = "full_access"
    ) throws -> (title: XCUIElement, body: XCUIElement) {
        try launchFormulaReviewNote(content: formulaDocument(source), accessRole: accessRole)
    }

    private func openFormulaInsertionSheet() throws -> FormulaReviewSheetControls {
        try configureFormulaReviewNote(content: formulaReviewBackgroundDocument())
        app.launch()
        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 20), "Home did not open")
        openHomeNote(containing: Self.reviewTitle)
        let body = app.textViews["editor_body"]
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The editor body did not open")
        XCTAssertTrue(body.exists)
        app.buttons["editor_tool_format"].tap()
        markControl("formula").tap()
        let source = app.textFields["formula_source"]
        XCTAssertTrue(source.waitForExistence(timeout: 5), "The formula source field did not appear")
        return FormulaReviewSheetControls(
            source: source, confirm: app.buttons["formula_confirm"], cancel: app.buttons["formula_cancel"]
        )
    }

    private func assertFormulaSheetAboveKeyboard(
        _ controls: [XCUIElement], keyboard: XCUIElement,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        for control in controls {
            XCTAssertTrue(control.isHittable, "\(control.identifier) is not hittable over the keyboard", file: file,
                          line: line)
            XCTAssertLessThanOrEqual(control.frame.maxY, keyboard.frame.minY,
                                     "\(control.identifier) overlaps the keyboard", file: file, line: line)
        }
    }

    // state:formula-format-row
    // note-editor#AC-058 note-editor#AC-059 note-editor#AC-060 note-editor#AC-061 note-editor#AC-062
    func testFormulaFormatRow() throws {
        let (_, body) = try launchFormulaReviewNote(content: formulaReviewBackgroundDocument())
        app.buttons["editor_tool_format"].tap()
        let formula = markControl("formula")
        XCTAssertTrue(formula.waitForExistence(timeout: 5))
        XCTAssertTrue(formula.isEnabled, "Formula is disabled on the editable note")
        XCTAssertTrue(body.exists)
        assertWindowIs390x844()
        captureFormulaState("formula-format-row")
    }

    // state:formula-insert-empty
    // note-editor#AC-114 note-editor#AC-121 note-editor#AC-123
    func testFormulaInsertEmpty() throws {
        let sheet = try openFormulaInsertionSheet()
        XCTAssertEqual(sheet.source.value as? String, "Enter a formula", "The empty source placeholder is missing")
        XCTAssertFalse(sheet.confirm.isEnabled, "Insert is enabled for an empty formula")
        XCTAssertTrue(sheet.cancel.isHittable, "Cancel is not reachable")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "The empty source opened the keyboard")
        XCTAssertTrue(app.staticTexts["Insert formula"].exists, "The insert title is missing")
        XCTAssertTrue(app.staticTexts["Enter a formula to preview it."].exists, "The preview hint is missing")
        assertWindowIs390x844()
        // The buttons end at the 34 pt home-indicator area: not under it, and with no extra band above it.
        XCTAssertEqual(app.windows.firstMatch.frame.maxY - sheet.confirm.frame.maxY, 34, accuracy: 1,
                       "Wrong space under the sheet buttons")
        captureFormulaState("formula-insert-empty")
    }

    // state:formula-insert-keyboard
    // note-editor#AC-005 note-editor#AC-115 note-editor#AC-120 note-editor#AC-122
    // keyboard-open:formula_source
    func testFormulaInsertKeyboard() throws {
        let sheet = try openFormulaInsertionSheet()
        sheet.source.tap()
        sheet.source.typeText(#"\begin{pmatrix}\sum_{i=1}^{n}x_i\\\int_{0}^{1}f(x)\,dx\\\frac{a}{b}\end{pmatrix}"#)
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The formula keyboard did not appear")
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The formula keyboard did not settle")
        XCTAssertTrue(waitUntilEnabled(sheet.confirm), "Insert did not enable for a valid matrix")
        let preview = app.descendants(matching: .any)["formula_preview_image"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 10), "The matrix preview is missing")
        XCTAssertGreaterThan(preview.frame.height, 60, "The matrix preview is not drawn over three rows")
        assertFormulaSheetAboveKeyboard([sheet.source, sheet.cancel, sheet.confirm], keyboard: keyboard)
        XCTAssertTrue(sheet.source.frame.maxY <= keyboard.frame.minY, "The formula source overlaps the keyboard")
        assertWindowIs390x844()
        captureFormulaState("formula-insert-keyboard")

        sheet.confirm.tap()
        let inNote = app.descendants(matching: .any)["editor_formula_rendered"].firstMatch
        XCTAssertTrue(inNote.waitForExistence(timeout: 10), "The matrix is missing from the note")
        XCTAssertGreaterThan(inNote.frame.height, 44, "The note does not draw the matrix over three rows")
    }

    // note-editor#AC-120
    func testFormulaWidePreviewScrolls() throws {
        let sheet = try openFormulaInsertionSheet()
        sheet.source.tap()
        sheet.source.typeText(String(repeating: "a+b+c+d+", count: 8) + "e")
        XCTAssertTrue(waitUntilEnabled(sheet.confirm), "Insert did not enable for a valid formula")
        let preview = app.descendants(matching: .any)["formula_preview_image"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 10), "The wide preview is missing")
        let start = preview.frame.minX

        preview.swipeLeft()

        XCTAssertLessThan(preview.frame.minX, start, "The wide preview did not scroll")
    }

    // note-editor#AC-120
    func testFormulaTallPreviewScrolls() throws {
        let sheet = try openFormulaInsertionSheet()
        sheet.source.tap()
        sheet.source.typeText("x")
        XCTAssertTrue(waitUntilEnabled(sheet.confirm), "Insert did not enable for a short formula")
        XCTAssertTrue(waitForKeyboardSettled(app.keyboards.firstMatch), "The formula keyboard did not settle")
        let shortFormulaButtonsBottom = sheet.confirm.frame.maxY
        let rows = Array(repeating: #"\frac{a}{b}"#, count: 14).joined(separator: #"\\"#)
        sheet.source.typeText(XCUIKeyboardKey.delete.rawValue + #"\begin{pmatrix}"# + rows + #"\end{pmatrix}"#)
        XCTAssertTrue(waitUntilEnabled(sheet.confirm), "Insert did not enable for a tall matrix")
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The formula keyboard did not settle")
        let preview = app.descendants(matching: .any)["formula_preview_image"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 10), "The tall preview is missing")
        XCTAssertGreaterThan(preview.frame.maxY, sheet.confirm.frame.minY, "The matrix is not taller than the sheet")

        captureFormulaState("tall-before")
        for _ in 0..<4 where preview.frame.maxY > sheet.confirm.frame.minY {
            // Drag the sheet content upwards, starting just above the buttons.
            let from = sheet.confirm.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: -0.5))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -250)))
            print("TALL preview \(preview.frame) confirm \(sheet.confirm.frame)")
        }
        captureFormulaState("tall-after")

        XCTAssertLessThanOrEqual(preview.frame.maxY, sheet.confirm.frame.minY, "The preview end is not reachable")
        assertFormulaSheetAboveKeyboard([sheet.cancel, sheet.confirm], keyboard: keyboard)
        XCTAssertEqual(sheet.confirm.frame.maxY, shortFormulaButtonsBottom, accuracy: 1,
                       "The buttons moved down to the keyboard with a tall formula")
    }

    // keyboard-dismiss:formula_source
    func testFormulaSourceCancelDismissesKeyboardAndReturnsToNote() throws {
        let sheet = try openFormulaInsertionSheet()
        sheet.source.tap()
        sheet.source.typeText("x^2")
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The formula keyboard did not appear")
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The formula keyboard did not settle")
        XCTAssertTrue(waitUntilEnabled(sheet.confirm), "Insert did not enable for a valid formula")

        sheet.cancel.tap()

        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 10), "Cancel did not dismiss the formula keyboard")
        XCTAssertTrue(sheet.source.waitForNonExistence(timeout: 5), "Cancel left the formula sheet open")
        let body = app.textViews["editor_body"]
        XCTAssertTrue(body.exists, "Cancel removed the note editor")
        XCTAssertTrue(app.windows.firstMatch.frame.contains(body.frame), "The note did not return inside the window")
        assertWindowIs390x844()
    }

    // state:formula-invalid
    // note-editor#AC-114 note-editor#AC-117 note-editor#AC-121
    func testFormulaInvalid() throws {
        let sheet = try openFormulaInsertionSheet()
        sheet.source.tap()
        sheet.source.typeText("\\frac{")
        let error = app.staticTexts["formula_error"]
        XCTAssertTrue(error.waitForExistence(timeout: 10), "The invalid formula message is missing")
        XCTAssertFalse(sheet.confirm.isEnabled, "Insert is enabled for invalid input")
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The formula keyboard did not appear")
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The formula keyboard did not settle")
        XCTAssertEqual(app.staticTexts["formula_preview_source"].label, "\\frac{",
                       "The preview does not show the raw source")
        assertFormulaSheetAboveKeyboard([sheet.source, error, sheet.cancel, sheet.confirm], keyboard: keyboard)
        assertWindowIs390x844()
        captureFormulaState("formula-invalid")
    }

    // state:formula-edit-existing
    // note-editor#AC-115 note-editor#AC-116 note-editor#AC-123
    func testFormulaEditExisting() throws {
        let (_, body) = try openFormulaReviewNote()
        let formula = app.descendants(matching: .any)["editor_formula_rendered"].firstMatch
        XCTAssertTrue(formula.waitForExistence(timeout: 10), "The rendered formula is missing")
        formula.tap()
        let source = app.textFields["formula_source"]
        XCTAssertTrue(source.waitForExistence(timeout: 5), "The formula editor did not open")
        XCTAssertEqual(source.value as? String, "x^2")
        XCTAssertTrue(app.buttons["formula_confirm"].isEnabled)
        XCTAssertTrue(app.staticTexts["Edit formula"].exists, "The edit title is missing")
        XCTAssertEqual(app.buttons["formula_confirm"].label, "Update")
        XCTAssertTrue(body.exists)
        assertWindowIs390x844()
        captureFormulaState("formula-edit-existing")
    }

    // state:formula-rendered
    // note-editor#AC-117
    func testFormulaRendered() throws {
        let (_, body) = try openFormulaReviewNote()
        let formula = app.descendants(matching: .any)["editor_formula_rendered"].firstMatch
        XCTAssertTrue(formula.waitForExistence(timeout: 10), "The rendered formula is missing")
        XCTAssertEqual(formula.value as? String, "x^2")
        XCTAssertLessThan(formula.frame.width, 80,
                          "A short rendered formula should take its math width so surrounding text stays inline")
        XCTAssertLessThanOrEqual(formula.frame.height, 32,
                                 "A short rendered formula should not add a full-line attachment height")
        XCTAssertLessThanOrEqual(formula.frame.width, body.frame.width)
        assertWindowIs390x844()
        captureFormulaState("formula-rendered")
    }

    // state:formula-readonly
    // note-editor#AC-112
    func testFormulaReadonly() throws {
        let (title, body) = try openFormulaReviewNote(accessRole: "read_only")
        let formula = app.descendants(matching: .any)["editor_formula_rendered"].firstMatch
        XCTAssertTrue(formula.waitForExistence(timeout: 10), "The read-only formula is missing")
        XCTAssertFalse(title.isEnabled, "The read-only title is editable")
        XCTAssertFalse(body.isEnabled, "The read-only body is editable")
        XCTAssertFalse(app.buttons["editor_tool_format"].exists, "The read-only formula shows the main rail")
        let formulaControl = app.buttons["editor_format_formula"]
        XCTAssertTrue(formulaControl.waitForExistence(timeout: 5), "The disabled format row is missing")
        XCTAssertFalse(formulaControl.isEnabled, "The formula control is enabled in a read-only note")
        XCTAssertFalse(app.buttons["editor_format_collapse"].isEnabled, "The disabled format row can collapse")
        assertWindowIs390x844()
        captureFormulaState("formula-readonly")
    }

    // state:formula-title-keyboard
    // note-editor#AC-060
    func testFormulaTitleKeyboard() throws {
        let (title, _) = try launchFormulaReviewNote(content: formulaTitleReviewDocument())
        title.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The title keyboard did not appear")
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The title keyboard did not settle")
        XCTAssertFalse(app.descendants(matching: .any)["editor_formula_rendered"].firstMatch.exists)
        XCTAssertFalse(app.buttons["editor_tool_format"].exists,
                       "The bottom toolbar remained while the title is focused")
        assertWindowIs390x844()
    }

    // state:formula-body-keyboard
    // note-editor#AC-060 note-editor#AC-061
    func testFormulaBodyKeyboard() throws {
        let (_, body) = try openFormulaReviewNote()
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.95)).tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The body keyboard did not appear")
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The body keyboard did not settle")
        assertToolbarAboveKeyboard(keyboard)
        XCTAssertTrue(app.descendants(matching: .any)["editor_formula_rendered"].firstMatch.exists)
        assertWindowIs390x844()
    }

    // state:formula-unavailable
    // note-editor#AC-112 note-editor#AC-113
    func testFormulaUnavailable() throws {
        let (_, body) = try launchFormulaReviewNote(content: formulaDocument(
            "a \\ll b", prefix: "The result is: ", suffix: " for the next review."
        ))
        let formula = app.descendants(matching: .any)["editor_formula_rendered"].firstMatch
        XCTAssertTrue(formula.waitForExistence(timeout: 10), "The unavailable formula fallback is missing")
        XCTAssertEqual(formula.label, "Formula unavailable")
        XCTAssertEqual(formula.value as? String, "a \\ll b")
        XCTAssertTrue(body.isEnabled, "The surrounding note cannot be edited")
        XCTAssertTrue(app.buttons["editor_tool_format"].isEnabled,
                      "Formatting is disabled around the formula")
        assertWindowIs390x844()
        captureFormulaState("formula-unavailable")
    }

    // state:formula-wide-scroll
    // note-editor#AC-118
    func testFormulaWideScroll() throws {
        let source = "\\sum_{i=1}^{n}(a_i + b_i + c_i + d_i + e_i + f_i + g_i + h_i "
            + "+ i_i + j_i + k_i + l_i + m_i + n_i "
            + "+ a_i + b_i + c_i + d_i + e_i + f_i + g_i + h_i + i_i + j_i + k_i + l_i + m_i + n_i "
            + "+ a_i + b_i + c_i + d_i + e_i + f_i + g_i + h_i + i_i + j_i + k_i + l_i + m_i + n_i)"
        let (_, body) = try launchFormulaReviewNote(content: formulaDocument(source, prefix: "", suffix: ""))
        let formula = app.descendants(matching: .any)["editor_formula_rendered"].firstMatch
        XCTAssertTrue(formula.waitForExistence(timeout: 10), "The wide formula is missing")
        XCTAssertEqual(formula.value as? String, source)
        XCTAssertLessThanOrEqual(formula.frame.width, body.frame.width)
        XCTAssertGreaterThan(formula.frame.height, 22,
                             "The wide formula did not reserve its 6-point horizontal scroll indicator")
        formula.swipeLeft()
        formula.tap()
        let sourceField = app.textFields["formula_source"]
        XCTAssertTrue(sourceField.waitForExistence(timeout: 5), "Tapping the wide formula did not open its source")
        XCTAssertEqual(sourceField.value as? String, source)
        assertWindowIs390x844()
        captureFormulaState("formula-wide-scroll")
    }
}
