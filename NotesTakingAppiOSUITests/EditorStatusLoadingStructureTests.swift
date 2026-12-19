import XCTest

/// US-1 editor loading, top-bar status and draft-banner checks on the shipped app. Frames are read on the 390 x 844 pt
/// screen; layout claims compare frames before and after the status changes.
final class EditorStatusLoadingStructureTests: EditorJourneyTestCase {
    // note-editor#AC-013
    func testLoadFailureShowsErrorAndRetryWithoutSendingAnySave() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        _ = try openStatusNote(scenario: scenario, detailStatus: 500, waitForEditor: false)
        let retry = app.buttons["editor_load_retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 15), "Retry is missing after the load failed")
        XCTAssertTrue(retry.isHittable, "Retry is not hittable after the load failed")
        XCTAssertFalse(app.textFields["editor_title"].exists, "A title shows after the load failed")
        XCTAssertTrue(textElement(containing: "Could not load note").exists, "The load error message is missing")
        XCTAssertFalse(fixture.receipts.contains { $0.method == "PATCH" }, "A failed load sent a save")
    }

    // note-editor#AC-084
    func testSkeletonIsTitleBarAndSevenLinesWithoutRingOrLabel() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        _ = try openStatusNote(scenario: scenario, hold: true, waitForEditor: false)
        let skeleton = element("editor_loading_skeleton")
        XCTAssertTrue(skeleton.waitForExistence(timeout: 15), "The loading skeleton is missing")
        let window = app.windows.firstMatch.frame
        let back = app.buttons["editor_back"]
        assertTopBar(back)
        XCTAssertGreaterThanOrEqual(
            skeleton.frame.minY, back.frame.maxY - 0.5, "The skeleton starts inside the top bar"
        )
        XCTAssertEqual(skeleton.frame.width, window.width, accuracy: 1, "The skeleton does not fill the content width")
        // A 28 pt title bar and seven 14 pt lines in two paragraphs with 20 and 44 pt gaps span at least 280 pt.
        XCTAssertGreaterThanOrEqual(
            skeleton.frame.height, 280, "The skeleton is shorter than a title bar and seven lines"
        )
        XCTAssertEqual(app.activityIndicators.count, 0, "A progress ring shows while the note loads")
        let loadingText = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Loading note")).count
        XCTAssertEqual(loadingText, 0, "A loading label is visible text")
        XCTAssertFalse(app.textFields["editor_title"].exists, "The title field shows before the note loads")
        XCTAssertFalse(app.textViews["editor_body"].exists, "The body field shows before the note loads")
        fixture.releaseHeldResponses()
    }

    // note-editor#AC-086
    func testLoadingLabelIsExposedAndBackIsLabelled() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        _ = try openStatusNote(scenario: scenario, hold: true, waitForEditor: false)
        let skeleton = element("editor_loading_skeleton")
        XCTAssertTrue(skeleton.waitForExistence(timeout: 15), "The loading skeleton is missing")
        XCTAssertTrue(skeleton.label.contains("Loading note"), "The loading label is \"\(skeleton.label)\"")
        XCTAssertEqual(skeleton.descendants(matching: .any).count, 0, "The skeleton blocks are exposed to the reader")
        XCTAssertEqual(app.buttons["editor_back"].label, "Back", "Back is not labelled for the reader")
        fixture.releaseHeldResponses()
    }

    // note-editor#AC-088
    func testSkeletonStaysInsideTheScreenAtLargestTextAndRightToLeft() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        app.launchArguments += Self.largestTextArguments + ["-AppleLanguages", "(ar)", "-AppleLocale", "ar"]
        _ = try openStatusNote(scenario: scenario, hold: true, waitForEditor: false)
        let skeleton = element("editor_loading_skeleton")
        XCTAssertTrue(skeleton.waitForExistence(timeout: 15), "The loading skeleton is missing")
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThanOrEqual(skeleton.frame.minX, window.minX - 0.5, "The skeleton runs past the left edge")
        XCTAssertLessThanOrEqual(skeleton.frame.maxX, window.maxX + 0.5, "The skeleton runs past the right edge")
        XCTAssertLessThanOrEqual(skeleton.frame.maxY, window.maxY + 0.5, "The skeleton runs past the bottom edge")
        XCTAssertTrue(app.buttons["editor_back"].isHittable, "Back is not reachable at the largest text size")
        XCTAssertTrue(app.buttons["editor_more"].exists, "More is missing at the largest text size")
        fixture.releaseHeldResponses()
    }

    // note-editor#AC-090
    func testStatusNeverMovesTitleOrBody() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        let (title, body) = try openStatusNote(scenario: scenario, routes: [heldStatusPatch()])
        body.tap()
        let before = statusLayout(title, body)
        body.typeText(" Pending")
        XCTAssertTrue(waitForStatusLabel(Self.pendingSyncFragment), "The status never showed Pending sync")
        assertLayoutUnchanged(statusLayout(title, body), from: before, "The status moved the note")
        fixture.releaseHeldResponses()
    }

    // note-editor#AC-091
    func testBackAndMoreKeepPositionSizeAndTargets() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        let (title, body) = try openStatusNote(scenario: scenario, routes: [heldStatusPatch()])
        body.tap()
        let before = statusLayout(title, body)
        XCTAssertFalse(app.staticTexts["editor_sync_status"].exists, "A status shows before any edit")
        body.typeText(" Pending")
        XCTAssertTrue(waitForStatusLabel(Self.pendingSyncFragment), "The status never showed Pending sync")
        assertLayoutUnchanged(statusLayout(title, body), from: before, "The status pushed Back or More")
        XCTAssertGreaterThanOrEqual(app.buttons["editor_back"].frame.height, 43, "Back is below its touch target")
        XCTAssertGreaterThanOrEqual(app.buttons["editor_more"].frame.height, 43, "More is below its touch target")
        XCTAssertGreaterThanOrEqual(app.buttons["editor_more"].frame.width, 43, "More is below its touch target")
        fixture.releaseHeldResponses()
    }

    // note-editor#AC-092
    func testLongStatusStaysOnOneLineBetweenBackAndMoreAtLargestText() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        app.launchArguments += Self.largestTextArguments
        let (_, body) = try openStatusNote(scenario: scenario, routes: [heldStatusPatch()])
        body.tap()
        body.typeText(" Pending")
        XCTAssertTrue(waitForStatusLabel(Self.pendingSyncFragment), "The status never showed Pending sync")
        let status = app.staticTexts["editor_sync_status"]
        let back = app.buttons["editor_back"]
        let more = app.buttons["editor_more"]
        XCTAssertGreaterThanOrEqual(status.frame.minX, back.frame.maxX - 0.5, "The status overlaps Back")
        XCTAssertLessThanOrEqual(status.frame.maxX, more.frame.minX + 0.5, "The status overlaps More")
        XCTAssertLessThanOrEqual(status.frame.height, 48, "The status wraps onto a second line")
        XCTAssertTrue(
            status.label.contains("Saved on this device, pending sync"), "The reader does not get the full wording"
        )
        fixture.releaseHeldResponses()
    }

    // note-editor#AC-096
    func testStatusStaysVisibleWithTheKeyboardOpen() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        let (title, body) = try launchNewDraftEditor(scenario: scenario, writeFailure: "none")
        title.tap()
        title.typeText("Keyboard status")
        XCTAssertTrue(waitForStatusLabel(Self.pendingSyncFragment), "The draft never showed Pending sync")
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The software keyboard did not open for the title")
        let statusBefore = app.staticTexts["editor_sync_status"].frame

        body.tap()

        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The software keyboard did not stay open for the body")
        let status = app.staticTexts["editor_sync_status"]
        XCTAssertTrue(status.exists, "The status left the top bar with the keyboard open")
        XCTAssertTrue(status.label.contains(Self.pendingSyncFragment), "The status changed with the keyboard open")
        XCTAssertEqual(status.frame.minY, statusBefore.minY, accuracy: 0.5, "The status moved with the keyboard open")
        XCTAssertEqual(status.frame.minX, statusBefore.minX, accuracy: 0.5, "The status moved with the keyboard open")
        XCTAssertTrue(app.buttons["editor_back"].isHittable, "Back is obscured with the keyboard open")
        XCTAssertLessThanOrEqual(status.frame.maxY, keyboard.frame.minY, "The status is covered by the keyboard")
    }

    // note-editor#AC-098
    func testDraftNotSavedBannerShowsRetryAndKeepsTheTypedText() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        let (title, _) = try launchNewDraftEditor(scenario: scenario, writeFailure: "always")
        title.tap()
        title.typeText("Banner draft")
        let banner = element("editor_draft_banner")
        XCTAssertTrue(banner.waitForExistence(timeout: 15), "The draft-not-saved banner did not appear")
        XCTAssertTrue(textElement(containing: "Draft not saved locally").exists, "The banner text is missing")
        XCTAssertFalse(app.staticTexts["editor_sync_status"].exists, "A draft status shows while the banner applies")
        let retry = app.buttons["editor_retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5), "Retry is missing from the banner")
        XCTAssertTrue(retry.isHittable, "Retry is not hittable")
        XCTAssertEqual(title.value as? String, "Banner draft", "The banner lost the typed title")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "The banner took focus from the field being edited")

        retry.tap()

        XCTAssertTrue(banner.waitForExistence(timeout: 5), "Retry removed the banner while the write still fails")
        XCTAssertEqual(title.value as? String, "Banner draft", "Retry changed the typed title")
        XCTAssertFalse(app.staticTexts["editor_sync_status"].exists, "A draft status shows after a failed Retry")
    }

    // note-editor#AC-098
    func testDraftBannerDisappearsAfterASuccessfulRetry() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        // One typed character is one local write. The single injected failure lands on that write, and Retry's write
        // succeeds, so the banner must be removed and the typed text kept.
        let (title, _) = try launchNewDraftEditor(scenario: scenario, writeFailure: "once")
        title.tap()
        title.typeText("B")
        let banner = element("editor_draft_banner")
        XCTAssertTrue(banner.waitForExistence(timeout: 15), "The draft-not-saved banner did not appear")
        let retry = app.buttons["editor_retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5), "Retry is missing from the banner")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "The banner took focus from the field being edited")

        retry.tap()

        XCTAssertTrue(banner.waitForNonExistence(timeout: 10), "The banner stayed after a successful Retry")
        XCTAssertEqual(title.value as? String, "B", "Retry changed the typed title")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "Retry took focus from the field being edited")
        XCTAssertTrue(waitForStatusLabel(Self.pendingSyncFragment), "The draft did not show Pending sync after Retry")
    }

    // note-editor#AC-102
    func testDraftBannerWrapsAtLargestTextAndIsNeverCut() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        app.launchArguments += Self.largestTextArguments
        let (title, _) = try launchNewDraftEditor(scenario: scenario, writeFailure: "always")
        title.tap()
        title.typeText("Wrapped banner")
        let banner = element("editor_draft_banner")
        XCTAssertTrue(banner.waitForExistence(timeout: 15), "The draft-not-saved banner did not appear")
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThanOrEqual(banner.frame.minX, window.minX - 0.5, "The banner runs past the left edge")
        XCTAssertLessThanOrEqual(banner.frame.maxX, window.maxX + 0.5, "The banner runs past the right edge")
        XCTAssertGreaterThanOrEqual(banner.frame.height, 60, "The banner did not grow to fit its wrapped text")
        XCTAssertLessThanOrEqual(banner.frame.maxY, title.frame.minY + 0.5, "The banner covers the title")
        XCTAssertTrue(textElement(containing: "Draft not saved locally").exists, "The banner heading is missing")
    }

    // note-editor#AC-107
    func testReadOnlyStatusIsPlainTextFromTheFirstFrame() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        let (title, body) = try openStatusNote(scenario: scenario, accessRole: "read_only")
        let status = app.staticTexts["editor_sync_status"]
        XCTAssertTrue(status.waitForExistence(timeout: 15), "The read-only status is missing on the first frame")
        XCTAssertTrue(status.label.contains("Read-only"), "The status reads \"\(status.label)\"")
        XCTAssertFalse(app.buttons["editor_sync_status"].exists, "The read-only status is a control")
        XCTAssertFalse(element("editor_draft_banner").exists, "Read-only is shown as a banner")
        XCTAssertFalse(title.isEnabled, "A read-only title is editable")
        XCTAssertFalse(body.isEnabled, "A read-only body is editable")
        let before = statusLayout(title, body)
        pause(1.0)
        assertLayoutUnchanged(statusLayout(title, body), from: before, "The read-only status changed the note")
    }

    // note-editor#AC-107
    func testUnsupportedStatusIsPlainTextFromTheFirstFrame() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        // A checked block is unsupported content: the note opens with its text kept and cannot be edited.
        let checked = #"{"version":1,"blocks":[{"id":"block-1","type":"paragraph","children":[{"text":"Done","#
            + #""marks":[]}],"checked":true}]}"#
        let (title, body) = try openStatusNote(scenario: scenario, body: checked)
        let status = app.staticTexts["editor_sync_status"]
        XCTAssertTrue(status.waitForExistence(timeout: 15), "The unsupported status is missing on the first frame")
        XCTAssertTrue(status.label.contains("Editing unavailable"), "The status reads \"\(status.label)\"")
        XCTAssertFalse(app.buttons["editor_sync_status"].exists, "The unsupported status is a control")
        XCTAssertFalse(element("editor_draft_banner").exists, "Editing unavailable is shown as a banner")
        XCTAssertFalse(title.isEnabled, "An unsupported title is editable")
        XCTAssertFalse(body.isEnabled, "An unsupported body is editable")
    }
}
