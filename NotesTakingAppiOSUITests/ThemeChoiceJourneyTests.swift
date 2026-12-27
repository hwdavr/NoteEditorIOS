import XCTest

/// The theme choice of the shipped app, held against the real device setting. The hosted Auth0 login is faked;
/// the repository, view models, screens and saved preference are production code.
final class ThemeChoiceJourneyTests: UITestHTTPTestCase {
    private static let keepTheme = "-UITestKeepTheme"
    private var baseArguments: [String] = []

    private var row: XCUIElement { app.buttons["settings_theme"] }
    private var options: XCUIElementQuery { app.buttons.matching(identifier: "theme_option") }

    override func setUpWithError() throws {
        try super.setUpWithError()
        baseArguments = app.launchArguments
    }

    // settings-tab#AC-014 settings-tab#AC-015 settings-tab#AC-017 settings-tab#FR-007
    func testTheThemeRowOffersTheThreeChoicesAndLeavingChangesNothing() throws {
        setDeviceTheme(.light)
        try requireSignedInTabs()
        openSettings()
        XCTAssertEqual(row.label, "Theme")
        XCTAssertEqual(row.value as? String, "System")
        XCTAssertGreaterThanOrEqual(row.frame.height, 48)

        row.tap()
        XCTAssertTrue(options.firstMatch.appears(within: 5), "No choices")
        XCTAssertEqual(options.allElementsBoundByIndex.map(\.label), ["Light", "Dark", "System"])
        XCTAssertEqual(options.allElementsBoundByIndex.map(\.isSelected), [false, false, true])
        app.buttons["theme_cancel"].tap()
        expectChoicesGone()

        row.tap()
        XCTAssertTrue(options.firstMatch.appears(within: 5))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        expectChoicesGone()
        XCTAssertEqual(row.value as? String, "System")
        expectTheme(dark: false, "after-leaving")
    }

    // settings-tab#AC-016 settings-tab#AC-019
    func testAPickedThemeAppliesAtOnceAndHoldsAgainstTheDevice() throws {
        setDeviceTheme(.light)
        try requireSignedInTabs()
        openSettings()

        choose("Dark")
        expectTheme(dark: true, "dark-chosen-device-light")
        XCTAssertEqual(row.value as? String, "Dark")
        XCTAssertTrue(app.buttons["sample_tab_settings"].isSelected, "The user did not stay in Settings")
        setDeviceTheme(.dark)
        setDeviceTheme(.light)
        expectTheme(dark: true, "dark-chosen-after-device-change")
        row.tap()
        XCTAssertTrue(options.firstMatch.appears(within: 5))
        assertScreenIsDark("theme-sheet-dark-chosen", in: app)
        app.buttons["theme_cancel"].tap()
        expectChoicesGone()

        setDeviceTheme(.dark)
        choose("Light")
        expectTheme(dark: false, "light-chosen-device-dark")
        setDeviceTheme(.light)
        setDeviceTheme(.dark)
        expectTheme(dark: false, "light-chosen-after-device-change")

        choose("System")
        expectTheme(dark: true, "system-device-dark")
        setDeviceTheme(.light)
        expectTheme(dark: false, "system-device-light")
    }

    // settings-tab#AC-020 settings-tab#AC-021 intent#SC-008
    func testTheChosenThemeIsKeptAfterRestartAndSignOut() throws {
        setDeviceTheme(.light)
        try requireSignedInTabs(extra: try UITestAuth.hostedLogout("logoutSuccess"))
        openSettings()
        choose("Dark")

        app.terminate()
        launch(try UITestAuth.hostedLogout("logoutSuccess") + (try UITestAuth.hostedLogin("callbackSuccess")))
        XCTAssertTrue(XCUIApplication().wait(for: .runningForeground, timeout: 15), "The app did not restart")
        XCTAssertTrue(app.buttons["sample_tab_home"].appears(within: 15), "The session was not restored")
        expectTheme(dark: true, "first-screen-after-restart")
        openSettings()
        XCTAssertEqual(row.value as? String, "Dark")

        app.buttons["settings_sign_out"].tap()
        XCTAssertTrue(app.buttons["onboarding_log_in"].appears(within: 10), "Onboarding is not shown")
        expectTheme(dark: true, "onboarding-after-sign-out")
        app.buttons["onboarding_log_in"].tap()
        XCTAssertTrue(app.buttons["sample_tab_settings"].appears(within: 30), "Signing in did not open the tabs")
        openSettings()
        XCTAssertEqual(row.value as? String, "Dark")
        expectTheme(dark: true, "settings-after-sign-in")
    }

    /// Relaunches on the stored session and the saved theme, without reset or seed.
    private func launch(_ extra: [String]) {
        app.launchArguments = baseArguments + [Self.keepTheme] + extra
        app.launch()
    }

    private func openSettings() {
        app.buttons["sample_tab_settings"].tap()
        XCTAssertTrue(row.appears(within: 5), "No Theme row")
    }

    private func choose(_ title: String) {
        row.tap()
        let option = options.matching(NSPredicate(format: "label == %@", title)).firstMatch
        XCTAssertTrue(option.appears(within: 5), "\(title) is not offered")
        option.tap()
        expectChoicesGone()
    }

    private func expectChoicesGone() {
        let gone = expectation(for: NSPredicate(format: "count == 0"), evaluatedWith: options)
        wait(for: [gone], timeout: 5)
    }

    /// The screen is light or dark, and the status bar has content that stands out against it.
    private func expectTheme(dark: Bool, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        if dark {
            assertScreenIsDark(name, in: app, file: file, line: line)
        } else {
            let deadline = Date().addingTimeInterval(10)
            while lightShare(of: app) < Self.leastLightInLight && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.2)
            }
            XCTAssertGreaterThan(lightShare(of: app), Self.leastLightInLight, "\(name): the screen is not light",
                                 file: file, line: line)
        }
        XCTAssertGreaterThan(statusBarContrastShare(dark: dark), 0.005, "\(name): the status bar is not readable",
                             file: file, line: line)
    }

    /// The share of the status bar band that is light on a dark screen, or dark on a light one.
    private func statusBarContrastShare(dark: Bool) -> Double {
        guard let source = XCUIScreen.main.screenshot().image.cgImage else { return -1 }
        let width = source.width, rows = source.height / 20
        var pixels = [UInt8](repeating: 0, count: width * rows * 4)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: width, height: rows, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
            context?.draw(source, in: CGRect(x: 0, y: rows - source.height, width: width, height: source.height))
        }
        let standsOut = stride(from: 0, to: pixels.count, by: 4).filter { offset in
            let brightness = (Int(pixels[offset]) + Int(pixels[offset + 1]) + Int(pixels[offset + 2])) / 3
            return dark ? brightness > 180 : brightness < 90
        }
        return Double(standsOut.count) / Double(width * rows)
    }
}
