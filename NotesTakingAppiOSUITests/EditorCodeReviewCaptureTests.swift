import XCTest

/// Review captures of the code-block states with a keyboard (UI_contract.md of note-editor-code-blocks) and of the
/// dark link bar, which only shows while the body has the keyboard.
/// The shared editor fixture launches the app under test through its `XCUIApplication`.
final class EditorCodeReviewCaptureTests: EditorCodeScreensTestCase {
    // state:editor-code-empty keyboard-open:code_block_input code-blocks#AC-002
    func testEditorCodeEmpty() throws {
        try openEmptyCodeBlock()
        codeField.tap()
        typeAndDeleteInTheEmptyBlock()
        assertAboveKeyboard("editor_tool_undo")
        keep("editor-code-empty")
    }

    // state:editor-code-keyboard keyboard-open:code_block_input code-blocks#AC-006
    func testEditorCodeKeyboard() throws {
        try openKotlinNote()
        tapThirdLine()
        typeTheClosingQuote()
        assertAboveKeyboard("editor_tool_undo")
        keep("editor-code-keyboard")
    }

    // state:editor-code-text-keyboard keyboard-open:editor_body code-blocks#AC-008
    func testEditorCodeTextKeyboard() throws {
        try openTextBetweenBlocks()
        tapBetweenBlocks()
        typeAndDeleteInTheTextBetween()
        assertAboveKeyboard("editor_tool_undo")
        keep("editor-code-text-keyboard")
    }

    // state:editor-code-format-row keyboard-open:code_block_input code-blocks#AC-006
    func testEditorCodeFormatRow() throws {
        try openFormatRowNote()
        tapThirdLine()
        typeTheClosingQuote()
        assertAboveKeyboard("editor_format_collapse")
        keep("editor-code-format-row")
    }

    // state:editor-link-bar-dark keyboard-open:editor_body code-blocks#AC-019
    func testEditorLinkBarDark() throws {
        try openDarkLinkNote()
        tapTheLink()
        assertAboveKeyboard("editor_link_open")
        keep("editor-link-bar-dark")
    }

    private func keep(_ name: String) {
        XCTAssertTrue(waitForKeyboardSettled(app.keyboards.firstMatch))
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}

extension EditorCodeScreensTestCase {
    /// The empty line between the two code blocks, just under the first one.
    func tapBetweenBlocks() {
        let first = codeField.firstMatch.frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 100, dy: first.maxY + 20)).tap()
    }

    func typeAndDeleteInTheTextBetween() {
        _ = shownKeyboard()
        app.typeText("x")
        Thread.sleep(forTimeInterval: 1.5)
        app.typeText(XCUIKeyboardKey.delete.rawValue)
    }

    func assertAboveKeyboard(_ identifier: String) {
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "No software keyboard")
        let control = app.buttons[identifier]
        XCTAssertTrue(control.appears(within: 10), "\(identifier) is missing")
        XCTAssertTrue(control.frame.maxY <= keyboard.frame.minY, "\(identifier) is under the keyboard")
    }
}

extension EditorCodeScreensTestCase {
    /// The link's words, which opens the link bar while the body keeps the keyboard.
    func tapTheLink() {
        textField.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 90, dy: 8)).tap()
        XCTAssertTrue(app.buttons["editor_link_open"].appears(within: 10), "The link bar did not show")
    }
}

extension EditorCodeScreensTestCase {
    /// The field runs past the screen because code does not wrap; this is right of the third line's text.
    func tapThirdLine() {
        codeField.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 310, dy: 50)).tap()
    }

    func typeTheClosingQuote() {
        _ = shownKeyboard()
        codeField.typeText("\"")
    }
}

/// Opens the code-block states that show a keyboard, and the dark link bar, for their captures and layout checks.
class EditorCodeScreensTestCase: EditorJourneyTestCase {
    private let lead = "Check the tag before release."
    private let tail = "Run this after the tag is pushed."
    private let shell = "./gradlew assembleRelease\nxcodebuild archive"
    /// The sample of the frames without the closing quote of its third line, which each test types.
    private let kotlin = """
    fun releaseTag(version: String, build: Int): String {
        // Tag format agreed with both apps and CI
        return "release/$version+$build
    }
    """

    func showEmptyCodeBlock() throws {
        try openEmptyCodeBlock()
        codeField.tap()
        typeAndDeleteInTheEmptyBlock()
        assertAboveKeyboard("editor_tool_undo")
    }

    func openEmptyCodeBlock() throws {
        try openPending([paragraph("p1", lead), plain("c1", ""), paragraph("p2", tail)])
    }

    func typeAndDeleteInTheEmptyBlock() {
        _ = shownKeyboard()
        codeField.typeText("a")
        Thread.sleep(forTimeInterval: 1.5)
        codeField.typeText(XCUIKeyboardKey.delete.rawValue)
    }

    func showTypingInCode() throws {
        try openKotlinNote()
        tapThirdLine()
        typeTheClosingQuote()
        assertAboveKeyboard("editor_tool_undo")
    }

    func showTextBetweenBlocks() throws {
        try openTextBetweenBlocks()
        tapBetweenBlocks()
        typeAndDeleteInTheTextBetween()
        assertAboveKeyboard("editor_tool_undo")
    }

    func openTextBetweenBlocks() throws {
        try openPending([code("c1", kotlin.replacingOccurrences(of: "$build", with: "$build\"")),
                         paragraph("p1", ""), plain("c2", shell)])
    }

    func showFormatRowInCode() throws {
        try openFormatRowNote()
        tapThirdLine()
        typeTheClosingQuote()
        assertAboveKeyboard("editor_format_collapse")
    }

    func openKotlinNote() throws {
        try openPending([paragraph("p1", lead), code("c1", kotlin), paragraph("p2", tail)])
    }

    /// The note with the format row open, from the text above the code.
    func openFormatRowNote() throws {
        try openKotlinNote()
        tapEndOfFirstLine(textField)
        _ = shownKeyboard()
        app.buttons["editor_tool_format"].tap()
    }

    func showDarkLinkBar() throws {
        try openDarkLinkNote()
        tapTheLink()
        assertAboveKeyboard("editor_link_open")
    }

    func openDarkLinkNote() throws {
        setDeviceTheme(.dark)
        let link: [String: Any] = ["text": "Quarterly roadmap", "marks": [], "linkTargetId": "roadmap"]
        let block: [String: Any] = [
            "id": "p1", "type": "paragraph", "checked": false,
            "children": [["text": "See ", "marks": []], link, ["text": " for dates", "marks": []]]
        ]
        try openPending([block], name: "Meeting notes")
        // After the last word, where the typed full stop leaves an edit waiting to sync.
        tapEndOfFirstLine(textField)
        _ = shownKeyboard()
        app.typeText(".")
        Thread.sleep(forTimeInterval: 1.5)
    }

    private func plain(_ id: String, _ text: String) -> [String: Any] {
        var block = code(id, text)
        block["language"] = "plaintext"
        return block
    }

    /// The first save is never answered, so the note stays "Pending sync" as in the frames.
    private func openPending(_ blocks: [[String: Any]], name: String = "Build notes") throws {
        var item = try codeItem(blocks)
        item["name"] = name
        try prepareSaveHome(scenario: try SharedScenario.load("note-editor-sync-save.json"), items: [item],
                            heldPatch: 0)
        app.launch()
        openHomeNote(containing: name)
        XCTAssertTrue(app.textFields["editor_title"].appears(within: 15), "The editor did not open")
    }
}
