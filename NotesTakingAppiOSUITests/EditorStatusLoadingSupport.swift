import UIKit
import XCTest

// Helpers for the US-1 editor status and loading XCUITests. Each helper drives the shipped app: Home, the production
// editor route, real gestures, and frames or pixels read from the accessibility tree and the screen.

extension EditorJourneyTestCase {
    static let statusNoteID = "ui-status-note"
    static let statusNoteTitle = "Status note"
    static let statusNoteBody =
        "Discuss roadmap for the next release. Confirm priorities and share the updated timeline."
    static let pendingSyncFragment = "pending sync"
    static let largestTextArguments = [
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
    ]

    /// Frames of the top bar, the title and the body: the layout the status must not move.
    struct StatusLayout {
        let back: CGRect
        let more: CGRect
        let title: CGRect
        let body: CGRect
    }

    /// The shared Home list with its first note replaced by the status fixture note.
    func statusItems(scenario: SharedScenario, body: String, accessRole: String) throws -> [[String: Any]] {
        guard let mock = (scenario.json["apiMocks"] as? [[String: Any]])?.first,
              let sourceItems = mock["response"] as? [[String: Any]],
              let source = sourceItems.first(where: { $0["id"] as? String == "note-1" }) else {
            throw SharedScenarioError.malformed("home-preview-items.json#apiMocks[0].response.note-1")
        }
        var selected = source
        selected["id"] = Self.statusNoteID
        selected["name"] = Self.statusNoteTitle
        selected["content"] = body
        selected["accessRole"] = accessRole
        return sourceItems.map { ($0["id"] as? String) == "note-1" ? selected : $0 }
    }

    /// Opens the status fixture note from Home through the production route. `hold` withholds the editor's own load,
    /// so the skeleton stays up; `routes` answer the note's later requests in the same scenario.
    func openStatusNote(
        scenario: SharedScenario,
        body: String = statusNoteBody,
        accessRole: String = "full_access",
        detailStatus: Int = 200,
        hold: Bool = false,
        routes: [FixtureRoute] = [],
        extraArguments: [String] = [],
        waitForEditor: Bool = true
    ) throws -> (title: XCUIElement, body: XCUIElement) {
        let items = try statusItems(scenario: scenario, body: body, accessRole: accessRole)
        let home = try NotesFixture.homePreviewSteps(scenario: scenario, items: items)[0]
        let encoded = try JSONSerialization.data(withJSONObject: items)
        let detail = NotesStep(
            authorization: home.authorization,
            status: detailStatus,
            body: detailStatus == 200 ? encoded : Data("{}".utf8),
            hold: hold
        )
        let scenarioName = "editor-status-loading"
        fixture.registerNotesSteps([home, detail], scenario: scenarioName)
        fixture.register(routes, scenario: scenarioName)
        let arguments = [LoopbackFixtureServer.scenarioArgument, scenarioName]
        fixture.configure(for: arguments)
        app.launchArguments += try seededSession("authorizationCodeGrant") + arguments + extraArguments
        app.launch()
        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 20), "Home did not open")
        openHomeNote(containing: Self.statusNoteTitle)
        if waitForEditor {
            XCTAssertTrue(app.textFields["editor_title"].waitForExistence(timeout: 15), "The editor did not open")
            XCTAssertTrue(app.textViews["editor_body"].waitForExistence(timeout: 15), "The editor body did not open")
        }
        return (app.textFields["editor_title"], app.textViews["editor_body"])
    }

    /// A held PATCH of the status fixture note: the local draft is stored and shows Pending sync while the save waits.
    func heldStatusPatch() -> FixtureRoute {
        FixtureRoute(method: "PATCH", path: "/v1/notes/\(Self.statusNoteID)", status: 500, hold: true)
    }

    /// Waits until the status element's label carries `fragment`: the full wording a screen reader reads.
    func waitForStatusLabel(_ fragment: String, timeout: TimeInterval = 15) -> Bool {
        let status = app.staticTexts["editor_sync_status"]
        let predicate = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS[c] %@", fragment), object: status
        )
        return XCTWaiter.wait(for: [predicate], timeout: timeout) == .completed
    }

    /// The top bar and the note's title and body, read from their frames.
    func statusLayout(_ title: XCUIElement, _ body: XCUIElement) -> StatusLayout {
        StatusLayout(
            back: app.buttons["editor_back"].frame, more: app.buttons["editor_more"].frame,
            title: title.frame, body: body.frame
        )
    }

    /// Asserts that every frame of the layout kept its position and size (half a point of tolerance).
    func assertLayoutUnchanged(
        _ after: StatusLayout, from before: StatusLayout, _ message: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let pairs = [
            ("Back", before.back, after.back), ("More", before.more, after.more),
            ("title", before.title, after.title), ("body", before.body, after.body)
        ]
        for (name, lhs, rhs) in pairs {
            let deltas = [lhs.minX - rhs.minX, lhs.minY - rhs.minY, lhs.width - rhs.width, lhs.height - rhs.height]
            XCTAssertTrue(
                deltas.allSatisfy { abs($0) <= 0.5 }, "\(message): \(name) moved or resized", file: file, line: line
            )
        }
    }

    /// Waits without blocking on a fixed sleep: an inverted expectation that is never fulfilled.
    func pause(_ seconds: TimeInterval) {
        let never = XCTestExpectation(description: "pause for \(seconds) seconds")
        never.isInverted = true
        _ = XCTWaiter().wait(for: [never], timeout: seconds)
    }

    /// True when the capture is identical before and after a pause: nothing on the screen moved.
    func staysStill(_ capture: () -> Data, for seconds: TimeInterval = 0.8) -> Bool {
        let first = capture()
        pause(seconds)
        return first == capture()
    }

    /// The Reduce Motion state this run was started with, passed by the run script as
    /// `TEST_RUNNER_EDITOR_EXPECTED_MOTION` (`animated` or `static`). The run script sets the simulator setting to
    /// match. A missing value is BLOCKED.
    func expectedMotionState(file: StaticString = #filePath, line: UInt = #line) -> String? {
        let value = ProcessInfo.processInfo.environment["EDITOR_EXPECTED_MOTION"] ?? ""
        guard value == "animated" || value == "static" else {
            XCTFail(
                "BLOCKED: EDITOR_EXPECTED_MOTION is not set; the Reduce Motion state is unknown. "
                    + "Not skipped, not passing.",
                file: file, line: line
            )
            return nil
        }
        return value
    }

    /// The Home folder-strip placeholder band: 16 pt under the "recent folders" heading, 103 pt tall, in the margins.
    func homeStripCapture() -> Data {
        let window = app.windows.firstMatch
        let heading = element("home_recent_folders_heading")
        let band = CGRect(x: 16, y: heading.frame.maxY + 16, width: window.frame.width - 32, height: 103)
        return cropped(window.screenshot().pngRepresentation, to: band, inWindow: window.frame)
    }

    /// The part of a window capture under `rect` (both in points), as PNG data.
    func cropped(_ png: Data, to rect: CGRect, inWindow window: CGRect) -> Data {
        guard let image = UIImage(data: png)?.cgImage, window.width > 0 else { return png }
        let scale = CGFloat(image.width) / window.width
        let pixels = CGRect(
            x: (rect.minX - window.minX) * scale, y: (rect.minY - window.minY) * scale,
            width: rect.width * scale, height: rect.height * scale
        )
        guard let part = image.cropping(to: pixels) else { return png }
        return UIImage(cgImage: part).pngData() ?? png
    }

    /// Dismisses the software keyboard by dragging from the body down across it, as the keyboard tests do.
    func dismissStatusKeyboard(_ body: XCUIElement) {
        guard app.keyboards.firstMatch.exists else { return }
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(
            forDuration: 0.1,
            thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97))
        )
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "The keyboard stayed open")
    }
}
