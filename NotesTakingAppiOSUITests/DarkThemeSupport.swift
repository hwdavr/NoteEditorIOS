import XCTest

/// The device theme and the share of the screen that is light, read from real screenshots.
extension XCTestCase {
    /// How much of a screen may be light in dark theme: text and icons, never a surface.
    static var mostLightInDark: Double { 0.08 }
    static var leastLightInLight: Double { 0.6 }

    /// Switches the real device setting and puts it back to light when the test ends.
    func setDeviceTheme(_ appearance: XCUIDevice.Appearance) {
        XCUIDevice.shared.appearance = appearance
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
    }

    /// The share of the screen above the keyboard that is light. The keyboard is the platform's own and is left out.
    func lightShare(of app: XCUIApplication) -> Double {
        let screen = XCUIScreen.main.screenshot().image
        let keyboard = app.keyboards.firstMatch
        let height = keyboard.exists ? keyboard.frame.minY : screen.size.height
        guard let source = screen.cgImage else { return -1 }
        let width = source.width / 4, rows = source.height / 4
        var pixels = [UInt8](repeating: 0, count: width * rows * 4)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: width, height: rows, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
            context?.draw(source, in: CGRect(x: 0, y: 0, width: width, height: rows))
        }
        let counted = Int(Double(rows) * min(1, height / screen.size.height))
        var light = 0
        for offset in stride(from: 0, to: width * counted * 4, by: 4) {
            let luminance = 0.2126 * linear(pixels[offset]) + 0.7152 * linear(pixels[offset + 1])
                + 0.0722 * linear(pixels[offset + 2])
            if luminance > 0.6 { light += 1 }
        }
        return Double(light) / Double(max(1, width * counted))
    }

    private func linear(_ channel: UInt8) -> Double {
        let value = Double(channel) / 255
        return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }

    /// Waits for the screen to be dark and keeps a screenshot of it as evidence.
    func assertScreenIsDark(_ screen: String, in app: XCUIApplication,
                            file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(10)
        var share = lightShare(of: app)
        while share > Self.mostLightInDark && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.2)
            share = lightShare(of: app)
        }
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "dark-\(screen)"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertLessThanOrEqual(share, Self.mostLightInDark, "\(screen): too much of the screen is light",
                                 file: file, line: line)
    }

    /// The sheet's bottom button ends 12 pt above the keyboard. The XCUI keyboard element can start below the 44 pt
    /// predictive bar, which belongs to the keyboard.
    func assertTwelveAboveKeyboard(_ buttons: [XCUIElement], in app: XCUIApplication,
                                   file: StaticString = #filePath, line: UInt = #line) {
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "No software keyboard", file: file, line: line)
        if app.buttons["Continue"].exists { app.buttons["Continue"].tap() }
        func gap() -> CGFloat { keyboard.frame.minY - (buttons.map { $0.frame.maxY }.max() ?? 0) }
        func isTwelve() -> Bool { [CGFloat(12), 56].contains { abs(gap() - $0) <= 1.5 } }
        let deadline = Date().addingTimeInterval(10)
        while !isTwelve() && Date() < deadline { Thread.sleep(forTimeInterval: 0.2) }
        XCTAssertTrue(isTwelve(), "The buttons end \(gap()) pt above the keyboard \(keyboard.frame), not 12 pt "
                      + "(or 56 pt with the predictive bar)", file: file, line: line)
    }
}
