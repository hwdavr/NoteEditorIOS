import XCTest

/// The dark theme of the shipped app's editor, switched by the real device setting.
final class DarkThemeJourneyTests: EditorJourneyTestCase {
    // app-navigation-and-settings#AC-010 app-navigation-and-settings#AC-012 app-navigation-and-settings#AC-013
    // app-navigation-and-settings#FR-005
    func testADeviceThemeChangeKeepsTheScreenAndTypedText() throws {
        setDeviceTheme(.light)
        try open(try codeItem([paragraph("p1", "Milk")]))
        XCTAssertTrue(textField.appears(within: 15), "The editor body did not appear")
        tapEndOfFirstLine(textField)
        _ = shownKeyboard()
        textField.typeText(" and tea")
        XCTAssertEqual(textField.value as? String, "Milk and tea")
        XCTAssertGreaterThan(lightShare(of: app), 0.3, "The light editor is not light")

        setDeviceTheme(.dark)
        assertScreenIsDark("editor-with-keyboard", in: app)
        XCTAssertEqual(app.state, XCUIApplication.State.runningForeground, "The app stopped on the theme change")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "The keyboard closed")
        XCTAssertEqual(textField.value as? String, "Milk and tea", "The typed text was not kept")
        textField.typeText("!")
        XCTAssertEqual(textField.value as? String, "Milk and tea!", "The body lost focus or the cursor moved")
        XCTAssertTrue(waitForSave(containing: "Milk and tea!"), "The text was never saved")
        let saves = patchReceipts.count

        setDeviceTheme(.light)
        setDeviceTheme(.dark)
        assertScreenIsDark("editor-after-second-change", in: app)
        XCTAssertEqual(textField.value as? String, "Milk and tea!")
        XCTAssertEqual(patchReceipts.count, saves, "The theme changed the stored note")

        app.buttons["editor_back"].tap()
        XCTAssertTrue(app.buttons["home_floating_add"].appears(within: 15), "Back did not return to Home")
        assertScreenIsDark("home-after-editor", in: app)
    }

    // app-navigation-and-settings#AC-008 intent#SC-006
    func testTheEditorAndItsPanelsAreDarkWhenTheDeviceIsDark() throws {
        setDeviceTheme(.dark)
        try open(try codeItem([paragraph("p1", "Intro")]))
        XCTAssertTrue(textField.appears(within: 15))
        assertScreenIsDark("editor", in: app)

        app.buttons["editor_more"].tap()
        XCTAssertTrue(element("editor_more_sheet").appears(within: 5) || app.buttons["editor_move"].appears(within: 5),
                      "No more sheet")
        assertScreenIsDark("more-sheet", in: app)
    }

    // app-navigation-and-settings#AC-008 app-navigation-and-settings#AC-012 intent#SC-006
    func testEveryKindOfNoteContentIsDark() throws {
        setDeviceTheme(.dark)
        try open(try codeItem(richBlocks()))
        XCTAssertTrue(app.textViews["editor_body"].firstMatch.appears(within: 15))
        XCTAssertFalse(textElement(containing: "Editing unavailable").exists, "The content was not rendered")
        assertScreenIsDark("note-content", in: app)
        app.swipeUp()
        assertScreenIsDark("note-content-lower", in: app)
        XCTAssertTrue(patchReceipts.isEmpty, "Showing the note in dark changed it")
    }

    // code-blocks#AC-057
    func testACodeCardInDarkColorsItsCodeWithTheDarkColors() throws {
        setDeviceTheme(.dark)
        try open(try codeItem([code("c1", "val a = \"b\" // c")]))
        XCTAssertTrue(codeField.appears(within: 15), "No code card")
        XCTAssertTrue(app.buttons["code_language"].isHittable)
        XCTAssertTrue(app.buttons["code_more"].isHittable)
        assertScreenIsDark("code-card", in: app)
        XCTAssertTrue(waitForColor([138, 180, 248]), "The keyword does not have the dark keyword color")
        XCTAssertTrue(waitForColor([242, 169, 126]), "The string does not have the dark string color")

        tapEndOfFirstLine(codeField)
        _ = shownKeyboard()
        assertScreenIsDark("code-keyboard", in: app)
        app.buttons["code_language"].tap()
        XCTAssertTrue(app.buttons.matching(identifier: "code_language_option").firstMatch.appears(within: 5))
        assertScreenIsDark("code-language-sheet", in: app)
    }

    // app-navigation-and-settings#AC-014
    func testADarkStartShowsADarkFirstScreen() throws {
        setDeviceTheme(.dark)
        try launchSaveHome(scenario: try SharedScenario.load("note-editor-sync-save.json"),
                           items: [try draftItem()])
        assertScreenIsDark("first-screen", in: app)
    }

    // app-navigation-and-settings#AC-009 intent#SC-007
    func testTheLightThemeStaysLight() throws {
        setDeviceTheme(.light)
        try launchSaveHome(scenario: try SharedScenario.load("note-editor-sync-save.json"),
                           items: [try draftItem()])
        XCTAssertGreaterThan(lightShare(of: app), Self.leastLightInLight, "Home is not light")
        openHomeNote(containing: "Draft")
        XCTAssertTrue(app.textFields["editor_title"].appears(within: 15))
        XCTAssertGreaterThan(lightShare(of: app), Self.leastLightInLight, "The editor is not light")
    }

    /// One block of every kind, with a ticked item, a link, inline code and a formula.
    private func richBlocks() -> [[String: Any]] {
        func block(_ id: String, _ type: String, _ children: [[String: Any]], checked: Bool = false) -> [String: Any] {
            ["id": id, "type": type, "children": children, "checked": checked]
        }
        func run(_ text: String, _ marks: [String] = []) -> [String: Any] { ["text": text, "marks": marks] }
        return [
            block("b1", "heading_1", [run("Heading")]),
            block("b2", "paragraph", [
                run("See "),
                ["text": "Road", "marks": [], "linkTargetId": "note-road", "inlineId": "note-road"],
                run(" and "), run("code", ["code"]), run(" "), ["type": "formula", "source": "x^2"]
            ]),
            block("b3", "checkbox", [run("Ticked item")], checked: true),
            block("b4", "checkbox", [run("Open item")]),
            block("b5", "bulleted", [run("Bullet")]),
            block("b6", "numbered", [run("Number")]),
            block("b7", "quote", [run("Quote")]),
            block("b8", "callout", [run("Callout")]),
            block("b9", "toggle", [run("Toggle")])
        ]
    }

    private func waitForColor(_ wanted: [Int]) -> Bool {
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            if hasPixels(wanted, in: codeField.screenshot().image) { return true }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return false
    }

    private func hasPixels(_ wanted: [Int], in image: UIImage) -> Bool {
        guard let source = image.cgImage else { return false }
        let width = source.width, height = source.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
            context?.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return stride(from: 0, to: pixels.count, by: 4).contains { offset in
            (0..<3).allSatisfy { abs(Int(pixels[offset + $0]) - wanted[$0]) < 30 }
        }
    }
}
