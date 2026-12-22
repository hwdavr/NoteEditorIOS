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
        let screenBottom = app.windows.firstMatch.frame.maxY
        var previousFrame: CGRect?
        var stableSamples = 0
        while Date() < deadline {
            if keyboard.exists {
                let frame = keyboard.frame
                if frame.height >= 180, frame.minY <= screenBottom - 180, frame.maxY >= screenBottom - 80 {
                    if let previousFrame, abs(previousFrame.minY - frame.minY) < 1,
                       abs(previousFrame.height - frame.height) < 1 {
                        stableSamples += 1
                    } else {
                        stableSamples = 0
                    }
                    if stableSamples >= 2 { return true }
                } else {
                    stableSamples = 0
                }
                previousFrame = frame
            } else {
                previousFrame = nil
                stableSamples = 0
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return false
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

    private func assertFormulaSheetAboveKeyboard(_ controls: [XCUIElement], keyboard: XCUIElement) {
        for control in controls {
            XCTAssertTrue(control.isHittable, "\(control.identifier) is not reachable above the keyboard")
            XCTAssertLessThanOrEqual(control.frame.maxY, keyboard.frame.minY,
                                     "\(control.identifier) overlaps the keyboard")
        }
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

    // state:formula-insert-keyboard
    // note-editor#AC-005 note-editor#AC-115
    func testFormulaInsertKeyboard() throws {
        let (_, body) = try launchReviewNote(content: formulaReviewBackgroundDocument())
        XCTAssertTrue(body.exists)
        app.buttons["editor_tool_format"].tap()
        markControl("formula").tap()
        let source = app.textFields["formula_source"]
        XCTAssertTrue(source.waitForExistence(timeout: 5), "The formula sheet did not open")
        source.tap()
        source.typeText("x^2")
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The formula keyboard did not appear")
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The formula keyboard did not settle")
        let cancel = app.buttons["formula_cancel"]
        let confirm = app.buttons["formula_confirm"]
        XCTAssertTrue(waitUntilEnabled(confirm), "Insert did not enable for valid input")
        assertFormulaSheetAboveKeyboard([source, cancel, confirm], keyboard: keyboard)
        // XCUITest's keyboard frame starts below the system's suggestion bar.
        let suggestionBar: CGFloat = 44
        XCTAssertLessThanOrEqual(keyboard.frame.minY - confirm.frame.maxY, suggestionBar + 16,
                                 "Too much space between the sheet buttons and the keyboard")
        keepScreenshot("formula-insert-keyboard")
    }

    // state:formula-invalid
    // note-editor#AC-114 note-editor#AC-117
    func testFormulaInvalid() throws {
        let (_, body) = try launchReviewNote(content: formulaReviewBackgroundDocument())
        XCTAssertTrue(body.exists)
        app.buttons["editor_tool_format"].tap()
        markControl("formula").tap()
        let source = app.textFields["formula_source"]
        XCTAssertTrue(source.waitForExistence(timeout: 5), "The formula sheet did not open")
        source.tap()
        source.typeText("\\frac{")
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The formula keyboard did not appear")
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The formula keyboard did not settle")
        let error = app.staticTexts["formula_error"]
        XCTAssertTrue(error.waitForExistence(timeout: 10), "The invalid formula message is missing")
        XCTAssertFalse(app.buttons["formula_confirm"].isEnabled)
        assertFormulaSheetAboveKeyboard([source, error, app.buttons["formula_cancel"], app.buttons["formula_confirm"]],
                                        keyboard: keyboard)
        keepScreenshot("formula-invalid")
    }

    // state:formula-title-keyboard
    // note-editor#AC-060
    func testFormulaTitleKeyboard() throws {
        let (title, _) = try launchReviewNote(content: formulaTitleReviewDocument())
        title.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The title keyboard did not appear")
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The title keyboard did not settle")
        XCTAssertFalse(app.descendants(matching: .any)["editor_formula_rendered"].firstMatch.exists)
        XCTAssertFalse(app.buttons["editor_tool_format"].exists, "The bottom toolbar stayed while title was focused")
        keepScreenshot("formula-title-keyboard")
    }

    // state:formula-body-keyboard
    // note-editor#AC-060 note-editor#AC-061
    func testFormulaBodyKeyboard() throws {
        let (_, body) = try launchReviewNote(content: try formulaDocument("x^2"))
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.95)).tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The body keyboard did not appear")
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The body keyboard did not settle")
        assertToolbarAboveKeyboard(keyboard)
        XCTAssertTrue(app.descendants(matching: .any)["editor_formula_rendered"].firstMatch.exists)
        keepScreenshot("formula-body-keyboard")
    }

    // state:formula-wide-scroll
    // note-editor#AC-118
    func testFormulaWideScrollCapture() throws {
        let source = "\\sum_{i=1}^{n}(a_i + b_i + c_i + d_i + e_i + f_i + g_i + h_i "
            + "+ i_i + j_i + k_i + l_i + m_i + n_i "
            + "+ a_i + b_i + c_i + d_i + e_i + f_i + g_i + h_i + i_i + j_i + k_i + l_i + m_i + n_i "
            + "+ a_i + b_i + c_i + d_i + e_i + f_i + g_i + h_i + i_i + j_i + k_i + l_i + m_i + n_i)"
        let (_, body) = try launchReviewNote(content: formulaDocument(source, prefix: "", suffix: ""))
        let formula = app.descendants(matching: .any)["editor_formula_rendered"].firstMatch
        XCTAssertTrue(formula.waitForExistence(timeout: 10), "The wide formula did not appear")
        XCTAssertLessThanOrEqual(formula.frame.width, body.frame.width)
        XCTAssertGreaterThan(formula.frame.height, 22,
                             "The wide formula did not reserve its 6-point horizontal scroll indicator")
        keepScreenshot("formula-wide-scroll")
    }
}
