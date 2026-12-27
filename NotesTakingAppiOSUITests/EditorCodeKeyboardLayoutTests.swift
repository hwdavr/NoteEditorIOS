import XCTest

/// Structural checks of the code-block states with a keyboard against their frames: the bar, the code card's 16 pt
/// margins, and the controls above the real keyboard.
final class EditorCodeKeyboardLayoutTests: EditorCodeScreensTestCase {
    // state:editor-code-empty
    func testEditorCodeEmpty() throws {
        try showEmptyCodeBlock()
        assertTopBar()
        assertCodeCardMargins()
        assertAboveKeyboard("editor_tool_undo")
    }

    // state:editor-code-keyboard
    func testEditorCodeKeyboard() throws {
        try showTypingInCode()
        assertTopBar()
        assertCodeCardMargins()
        assertAboveKeyboard("editor_tool_undo")
    }

    // state:editor-code-text-keyboard
    func testEditorCodeTextKeyboard() throws {
        try showTextBetweenBlocks()
        assertTopBar()
        assertCodeCardMargins()
        assertAboveKeyboard("editor_tool_undo")
    }

    // state:editor-code-format-row
    func testEditorCodeFormatRow() throws {
        try showFormatRowInCode()
        assertTopBar()
        assertAboveKeyboard("editor_format_collapse")
        XCTAssertFalse(app.buttons["editor_format_bold"].isEnabled, "Bold is offered inside code")
    }

    // state:editor-link-bar-dark
    func testEditorLinkBarDark() throws {
        try showDarkLinkBar()
        assertTopBar()
        assertAboveKeyboard("editor_link_open")
        assertAboveKeyboard("editor_link_remove")
        assertScreenIsDark("editor-link-bar-dark", in: app)
    }

    private func assertTopBar() {
        let back = app.buttons["editor_back"]
        let more = app.buttons["editor_more"]
        XCTAssertTrue(back.appears(within: 10) && more.exists, "The editor bar is missing")
        XCTAssertEqual(back.frame.midY, more.frame.midY, accuracy: 1)
        XCTAssertLessThanOrEqual(back.frame.maxY, 120, "The editor bar is not at the top")
    }

    private func assertCodeCardMargins() {
        let options = app.buttons.matching(identifier: "code_more").firstMatch
        XCTAssertTrue(options.appears(within: 10), "The code card is missing")
        // The card's trailing edge is 16 pt from the screen's; its options button sits inside it.
        XCTAssertLessThanOrEqual(options.frame.maxX, app.windows.firstMatch.frame.maxX - 16)
    }
}
