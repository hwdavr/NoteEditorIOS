import XCTest

/// TC-US-1-PLATFORM (AC-006): the shipped app on the iOS simulator, typed into with the software keyboard's own keys.
/// The launch comes from the shared editor fixture (`open`), which starts the app under test through its
/// `XCUIApplication`. The keys are pressed on that same application, so the code card receives what a finger types.
final class EditorCodeKeyboardBoundaryTests: EditorJourneyTestCase {
    // code-blocks#AC-006
    /// The real keyboard: two spaces in code stay two spaces and quotes and dashes stay as typed. The same two spaces
    /// in body text give the keyboard's period, which shows that the shortcut is on for this device.
    func testTheRealKeyboardAddsAndChangesNothingInCode() throws {
        try open(try codeItem([paragraph("p1", "x"), code("c1", "")]))
        XCTAssertTrue(codeField.appears(within: 10))

        codeField.tap()
        _ = shownKeyboard()
        pressSoftwareKeys(["a", "space", "space", "b", "space", "space"], on: app)
        XCTAssertEqual(codeField.value as? String, "a  b  ", "The keyboard changed the code")
        pressSoftwareKeys(["more", "\"", "-", "-"], on: app)
        XCTAssertEqual(codeField.value as? String, "a  b  \"--", "The keyboard changed the punctuation")

        tapEndOfFirstLine(textField)
        _ = shownKeyboard()
        if app.keyboards.keys["letters"].exists { app.keyboards.keys["letters"].tap() }
        pressSoftwareKeys(["space", "space"], on: app)
        XCTAssertEqual(textField.value as? String, "x. ", "The period shortcut is not active on this device")
    }

    // code-blocks#AC-006
    /// A long line makes the block scroll sideways. A tap on a short line's visible end leaves the block where it is.
    func testTappingAVisiblePlaceDoesNotScrollTheCodeSideways() throws {
        let code = [
            "fun releaseTag(version: String, build: Int): String {", "    // Tag format agreed with both apps and CI",
            "    return \"release/$version+$build\"", "}"
        ].joined(separator: "\n")
        try open(try codeItem([paragraph("p1", "Check the tag before release."), self.code("c1", code),
                               paragraph("p2", "Run this after the tag is pushed.")]))
        XCTAssertTrue(codeField.appears(within: 10))
        XCTAssertGreaterThan(codeField.frame.maxX, app.frame.maxX, "The first line is not longer than the card")
        let start = codeField.frame.minX

        codeField.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 310, dy: 50)).tap()
        _ = shownKeyboard()

        XCTAssertEqual(codeField.frame.minX, start, accuracy: 1, "The tap scrolled the block sideways")
    }

    /// Presses each named key of the software keyboard shown by `application`, failing loudly when a key is missing.
    private func pressSoftwareKeys(_ names: [String], on application: XCUIApplication) {
        for name in names {
            let key = application.keyboards.keys[name]
            XCTAssertTrue(key.appears(within: 5), "No \(name) key on the software keyboard")
            key.tap()
        }
    }
}
