import XCTest

/// Choosing the language of a code block in the shipped app.
final class EditorCodeLanguageJourneyTests: EditorJourneyTestCase {
    // state:editor-code-language code-blocks#AC-002 code-blocks#AC-041 code-blocks#AC-042 code-blocks#AC-043
    // code-blocks#AC-045 code-blocks#AC-056
    func testAChosenLanguageIsShownAfterSaveAndReopen() throws {
        let kotlin = try codeItem([paragraph("p1", "Intro"), code("c1", "let a = 1")])
        var swiftBlock = code("c1", "let a = 1")
        swiftBlock["language"] = "swift"
        let swift = try codeItem([paragraph("p1", "Intro"), swiftBlock])
        try launchSaveHome(scenario: try SharedScenario.load("note-editor-sync-save.json"), items: [kotlin],
                           refetches: [[swift], [swift], [swift]], patchOutcomes: Array(repeating: "saved", count: 3))
        openHomeNote(containing: "Snippets")
        XCTAssertTrue(codeField.appears(within: 15), "No code card")
        let header = app.buttons["code_language"]
        XCTAssertEqual(header.label, "Kotlin")

        tapEndOfFirstLine(codeField)
        _ = shownKeyboard()
        header.tap()
        let options = app.buttons.matching(identifier: "code_language_option")
        XCTAssertTrue(options.firstMatch.appears(within: 5), "No language sheet")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "The keyboard stayed open under the sheet")
        XCTAssertTrue(options["Kotlin"].isSelected, "The block's language is not marked")
        app.buttons["code_language_cancel"].tap()
        XCTAssertTrue(options.firstMatch.waitForNonExistence(timeout: 5), "Cancel did not close the sheet")
        XCTAssertEqual(header.label, "Kotlin")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "Cancel opened the keyboard")

        header.tap()
        XCTAssertTrue(options["Swift"].appears(within: 5))
        options["Swift"].tap()
        XCTAssertTrue(options.firstMatch.waitForNonExistence(timeout: 5), "Choosing did not close the sheet")
        XCTAssertEqual(header.label, "Swift")
        XCTAssertEqual(codeField.label, "Code, Swift")
        XCTAssertEqual(codeField.value as? String, "let a = 1")
        XCTAssertTrue(waitForSave(containing: "\"language\":\"swift\""), "The language was never saved")

        app.buttons["editor_back"].tap()
        XCTAssertTrue(app.buttons["home_floating_add"].appears(within: 15), "Back did not return to Home")
        openHomeNote(containing: "Snippets")
        XCTAssertTrue(codeField.appears(within: 15), "The note did not open again")
        XCTAssertEqual(header.label, "Swift", "The chosen language was not kept")
    }

    // code-blocks#AC-002 code-blocks#AC-042
    /// The shipped app's own JavaScriptCore colors the code, read back from the screen.
    func testTheRealEngineColorsCodeOnScreen() throws {
        try open(try codeItem([code("c1", "val a = 1")]))
        XCTAssertTrue(codeField.appears(within: 15), "No code card")
        XCTAssertTrue(waitForKeywordColor(true, in: app), "Kotlin code shows no keyword color")

        app.buttons["code_language"].tap()
        let plain = app.buttons.matching(identifier: "code_language_option")["Plain Text"]
        XCTAssertTrue(plain.appears(within: 5), "No language sheet")
        plain.tap()

        XCTAssertTrue(waitForKeywordColor(false, in: app), "Plain Text is still colored")
    }

    private func waitForKeywordColor(_ shown: Bool, in shipped: XCUIApplication) -> Bool {
        let field = shipped.textViews["code_block_input"]
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            if field.exists, hasKeywordPixels(field.screenshot().image) == shown { return true }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return false
    }

    /// Whether any pixel is close to the keyword color, #2563EB.
    private func hasKeywordPixels(_ image: UIImage) -> Bool {
        guard let source = image.cgImage else { return false }
        let width = source.width, height = source.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return false }
        let keyword = [37, 99, 235]
        return stride(from: 0, to: pixels.count, by: 4).contains { offset in
            (0..<3).allSatisfy { channel in abs(Int(pixels[offset + channel]) - keyword[channel]) < 30 }
        }
    }
}
