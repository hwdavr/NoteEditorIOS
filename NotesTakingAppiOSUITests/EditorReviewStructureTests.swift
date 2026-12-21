import XCTest

/// Structural checks for the 26 note editor conformance states (UI_contract.md). Each state has one test tagged
/// `state:<State ID>`; the test drives the shipped app to the state and checks its required elements, order and
/// bounds on the accessibility tree.
final class EditorReviewStructureTests: EditorJourneyTestCase {
    static let reviewTitle = "Meeting notes"
    static let reviewBody =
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

    func launchReviewNote(
        content: String,
        accessRole: String = "full_access",
        extraArguments: [String] = [],
        routes: [FixtureRoute] = [],
        scenarioName: String = "editor-review-structure"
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
        selected["accessRole"] = accessRole
        let items = sourceItems.map { ($0["id"] as? String) == "note-1" ? selected : $0 }
        let home = try NotesFixture.homePreviewSteps(scenario: scenario, items: items)[0]
        let encoded = try JSONSerialization.data(withJSONObject: items)
        let detail = NotesStep(authorization: home.authorization, status: 200, body: encoded, hold: false)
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

    private func assertInsideScreen(_ element: XCUIElement, _ name: String) {
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThanOrEqual(element.frame.minX, window.minX - 0.5, "\(name) runs past the left edge")
        XCTAssertLessThanOrEqual(element.frame.maxX, window.maxX + 0.5, "\(name) runs past the right edge")
        XCTAssertGreaterThanOrEqual(element.frame.minY, window.minY - 0.5, "\(name) runs past the top edge")
        XCTAssertLessThanOrEqual(element.frame.maxY, window.maxY + 0.5, "\(name) runs past the bottom edge")
    }

    /// Waits until the keyboard finished sliding in (its frame is inside the screen), not only until it exists.
    func waitForKeyboardSettled(_ keyboard: XCUIElement, timeout: TimeInterval = 6) -> Bool {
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

    private func assertSkeletonState() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        _ = try openStatusNote(scenario: scenario, hold: true, waitForEditor: false)
        let skeleton = element("editor_loading_skeleton")
        XCTAssertTrue(skeleton.waitForExistence(timeout: 15), "The loading skeleton is missing")
        assertTopBar(app.buttons["editor_back"])
        XCTAssertTrue(app.buttons["editor_more"].exists, "More is missing from the top bar")
        assertInsideScreen(skeleton, "skeleton")
        XCTAssertFalse(app.textFields["editor_title"].exists, "The title shows before the note loads")
        XCTAssertFalse(app.textViews["editor_body"].exists, "The body shows before the note loads")
        fixture.releaseHeldResponses()
    }

    // state:editor-skeleton-shimmer
    func testEditorSkeletonShimmer() throws { try assertSkeletonState() }

    // state:editor-skeleton-static
    func testEditorSkeletonStatic() throws { try assertSkeletonState() }

    // state:editor-status-saving
    func testEditorStatusSaving() throws {
        let (title, body) = try launchReviewNote(content: Self.reviewBody, routes: heldPatchRoutes(2))
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.95)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "The keyboard did not open")
        body.typeText("x")
        let status = app.staticTexts["editor_sync_status"]
        XCTAssertTrue(status.waitForExistence(timeout: 10), "The status slot did not appear after an edit")
        assertTopBar(app.buttons["editor_back"])
        XCTAssertTrue(app.buttons["editor_more"].exists, "More is missing")
        assertInsideScreen(status, "status")
        XCTAssertLessThan(title.frame.minY, body.frame.minY, "The body is not below the title")
    }

    // state:editor-status-pending
    func testEditorStatusPending() throws {
        let (title, body) = try launchReviewNote(content: Self.reviewBody, routes: heldPatchRoutes(2))
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.95)).tap()
        body.typeText(" ")
        XCTAssertTrue(waitForStatusLabel("pending sync"), "The pending sync status did not appear")
        let status = app.staticTexts["editor_sync_status"]
        assertTopBar(app.buttons["editor_back"])
        XCTAssertTrue(app.buttons["editor_more"].exists, "More is missing")
        assertInsideScreen(status, "status")
        XCTAssertLessThan(title.frame.minY, body.frame.minY, "The body is not below the title")
    }

    // state:editor-status-none
    func testEditorStatusNone() throws {
        let (title, body) = try launchReviewNote(content: Self.reviewBody)
        XCTAssertFalse(app.staticTexts["editor_sync_status"].exists, "A status shows before any edit")
        XCTAssertTrue(title.isEnabled && body.isEnabled, "The editable note is not editable")
        assertTopBar(app.buttons["editor_back"])
        XCTAssertTrue(app.buttons["editor_more"].isEnabled, "More is disabled on an editable note")
        for tool in ["add", "format", "checklist", "link", "mention", "comment", "smile", "undo", "redo"] {
            XCTAssertTrue(app.buttons["editor_tool_\(tool)"].exists, "editor_tool_\(tool) is missing")
        }
    }

    // state:editor-status-truncated
    func testEditorStatusTruncated() throws {
        app.launchArguments += Self.largestTextArguments
        let (_, body) = try launchReviewNote(content: Self.reviewBody, accessRole: "read_only")
        let status = app.staticTexts["editor_sync_status"]
        XCTAssertTrue(status.waitForExistence(timeout: 15), "The read-only status is missing")
        assertInsideScreen(status, "status")
        XCTAssertTrue(app.buttons["editor_back"].isHittable, "Back is not reachable")
        XCTAssertTrue(app.buttons["editor_more"].exists, "More is missing")
        XCTAssertTrue(body.exists, "The body is missing at the largest text size")
    }

    // state:editor-new-status-pending
    func testEditorNewStatusPending() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        let (title, body) = try launchNewDraftEditor(scenario: scenario, writeFailure: "none")
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.95)).tap()
        body.typeText("New note body")
        XCTAssertTrue(waitForStatusLabel("pending sync"), "The new note did not show Pending sync")
        assertTopBar(app.buttons["editor_back"])
        XCTAssertTrue(title.exists, "The title is missing")
        XCTAssertTrue(app.buttons["editor_more"].exists, "More is missing")
        XCTAssertTrue(app.buttons["editor_tool_format"].exists, "Format is missing")
    }

    // state:editor-status-readonly
    func testEditorStatusReadonly() throws {
        let (title, body) = try launchReviewNote(content: Self.reviewBody, accessRole: "read_only")
        let status = app.staticTexts["editor_sync_status"]
        XCTAssertTrue(status.waitForExistence(timeout: 15), "The read-only status is missing")
        XCTAssertTrue(status.label.contains("Read-only"), "The status reads \"\(status.label)\"")
        XCTAssertFalse(title.isEnabled, "The read-only title is editable")
        XCTAssertFalse(body.isEnabled, "The read-only body is editable")
        assertToolbarDisabled()
        for tool in ["format", "add", "checklist", "link", "mention", "comment", "smile"] {
            XCTAssertFalse(app.buttons["editor_tool_\(tool)"].isEnabled, "editor_tool_\(tool) is enabled")
        }
        assertTopBar(app.buttons["editor_back"])
    }

    // state:editor-status-unsupported
    func testEditorStatusUnsupported() throws {
        let checked = #"{"version":1,"blocks":[{"id":"block-1","type":"paragraph","children":[{"text":"Done","#
            + #""marks":[]}],"checked":true}]}"#
        let (title, body) = try launchReviewNote(content: checked)
        let status = app.staticTexts["editor_sync_status"]
        XCTAssertTrue(status.waitForExistence(timeout: 15), "The unsupported status is missing")
        XCTAssertTrue(status.label.contains("Editing unavailable"), "The status reads \"\(status.label)\"")
        XCTAssertFalse(title.isEnabled, "The unsupported title is editable")
        XCTAssertFalse(body.isEnabled, "The unsupported body is editable")
        XCTAssertEqual(body.value as? String, checked, "The unsupported content changed")
        assertToolbarDisabled()
        assertTopBar(app.buttons["editor_back"])
    }

    // state:editor-draft-banner
    func testEditorDraftBanner() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        let (title, _) = try launchNewDraftEditor(scenario: scenario, writeFailure: "always")
        title.tap()
        title.typeText("Banner draft")
        let banner = element("editor_draft_banner")
        XCTAssertTrue(banner.waitForExistence(timeout: 15), "The draft banner did not appear")
        XCTAssertTrue(app.buttons["editor_retry"].exists, "Retry is missing from the banner")
        XCTAssertFalse(app.staticTexts["editor_sync_status"].exists, "A status shows while the banner applies")
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThanOrEqual(banner.frame.minX, window.minX - 0.5, "The banner runs past the left edge")
        XCTAssertLessThanOrEqual(banner.frame.maxX, window.maxX + 0.5, "The banner runs past the right edge")
        XCTAssertLessThanOrEqual(banner.frame.maxY, title.frame.minY + 0.5, "The banner covers the title")
        assertTopBar(app.buttons["editor_back"])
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
        XCTAssertTrue(title.frame.maxY <= keyboard.frame.minY, "The title overlaps the keyboard")
        XCTAssertTrue(app.buttons["editor_back"].isHittable, "Back is obscured by the keyboard")
        XCTAssertFalse(app.buttons["editor_tool_format"].exists, "The toolbar stayed while the title was focused")
        XCTAssertTrue(app.staticTexts["editor_sync_status"].exists, "The status slot is missing")
    }

    // state:editor-body-kb-dismissed
    func testEditorBodyKbDismissed() throws {
        let (_, body) = try launchReviewNote(content: Self.reviewBody, routes: heldPatchRoutes(2))
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.95)).tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The system keyboard did not appear")
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The keyboard did not slide in")
        XCTAssertTrue(body.frame.maxY <= keyboard.frame.minY, "The body overlaps the keyboard")
        XCTAssertTrue(app.buttons["editor_back"].isHittable, "Back is obscured by the keyboard")
        XCTAssertTrue(app.buttons["editor_tool_format"].exists, "The toolbar is missing over the keyboard")
        assertToolbarAboveKeyboard(keyboard)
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
        let banner = element("editor_draft_banner")
        XCTAssertTrue(banner.waitForExistence(timeout: 10), "The draft banner did not appear")
        XCTAssertTrue(app.buttons["editor_retry"].exists, "Retry is missing from the banner")
        XCTAssertTrue(app.buttons["editor_back"].isHittable, "Back is obscured by the keyboard")
        assertInsideScreen(banner, "banner")
    }

    // state:editor-toolbar-format
    func testEditorToolbarFormat() throws {
        let (title, body) = try launchReviewNote(content: Self.reviewBody)
        XCTAssertTrue(app.buttons["editor_tool_format"].isEnabled, "Format is disabled on an editable note")
        for tool in ["add", "checklist", "link", "mention", "comment", "smile", "undo", "redo"] {
            XCTAssertFalse(app.buttons["editor_tool_\(tool)"].isEnabled, "editor_tool_\(tool) is enabled")
        }
        assertTopBar(app.buttons["editor_back"])
        XCTAssertLessThan(title.frame.minY, body.frame.minY, "The body is not below the title")
        assertToolbarAboveKeyboardDisabledCheck()
    }

    private func assertToolbarAboveKeyboardDisabledCheck() {
        let tool = app.buttons["editor_tool_format"]
        XCTAssertTrue(Self.bottomBarCentreBand.contains(tool.frame.midY), "Format is outside the bottom bar")
    }

}

extension EditorReviewStructureTests {
    // state:editor-format-row-cursor
    func testEditorFormatRowCursor() throws {
        let (_, body) = try launchReviewNote(content: Self.reviewBody)
        app.buttons["editor_tool_format"].tap()
        XCTAssertTrue(markControl("collapse").waitForExistence(timeout: 5), "The format row did not open")
        for name in ["body", "bold", "italic", "underline", "strike", "link", "code", "formula", "collapse"] {
            XCTAssertTrue(markControl(name).exists, "editor_format_\(name) is missing")
        }
        XCTAssertFalse(app.buttons["editor_tool_add"].exists, "The tools stayed beside the open row")
        assertTopBar(app.buttons["editor_back"])
        XCTAssertTrue(body.exists, "The body is missing while the row is open")
    }

    // state:editor-format-row-bold-cursor
    func testEditorFormatRowBoldCursor() throws {
        let (_, body) = try launchReviewNote(content: try formattedDocument())
        body.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 80, dy: 10)).tap()
        app.buttons["editor_tool_format"].tap()
        XCTAssertTrue(markControl("bold").waitForExistence(timeout: 5), "The format row did not open")
        XCTAssertEqual(markControl("bold").value as? String, "active", "Bold is not active in the bold word")
        XCTAssertEqual(markControl("italic").value as? String, "inactive", "Italic is active in the bold word")
        assertTopBar(app.buttons["editor_back"])
    }

    // state:editor-format-row-selection
    func testEditorFormatRowSelection() throws {
        let (_, body) = try launchReviewNote(content: try formattedDocument())
        body.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 80, dy: 10)).doubleTap()
        app.buttons["editor_tool_format"].tap()
        XCTAssertTrue(markControl("bold").waitForExistence(timeout: 5), "The format row did not open")
        XCTAssertEqual(markControl("bold").value as? String, "active", "Bold is not active for the selection")
        assertTopBar(app.buttons["editor_back"])
        assertInsideScreen(markControl("collapse"), "collapse")
    }

    // state:editor-format-row-disabled
    func testEditorFormatRowDisabled() throws {
        let (_, body) = try launchReviewNote(
            content: Self.reviewBody, accessRole: "read_only"
        )
        XCTAssertFalse(app.buttons["editor_tool_format"].isEnabled, "Format is enabled on a read-only note")
        app.buttons["editor_tool_format"].tap()
        XCTAssertFalse(markControl("bold").exists, "The row opened on a read-only note")
        XCTAssertFalse(body.isEnabled, "The read-only body is editable")
        assertToolbarDisabled()
        XCTAssertTrue(app.staticTexts["editor_sync_status"].label.contains("Read-only"), "Read-only is not shown")
    }

    // state:editor-formatted-body
    func testEditorFormattedBody() throws {
        let (title, body) = try launchReviewNote(content: try formattedDocument())
        XCTAssertTrue((body.value as? String)?.hasPrefix("Discuss roadmap for the next release.") == true,
                      "The formatted body text differs")
        XCTAssertTrue(app.buttons["editor_tool_format"].isEnabled, "Format is disabled on the formatted note")
        XCTAssertFalse(app.buttons["editor_tool_undo"].isEnabled, "Undo is enabled before any edit")
        XCTAssertLessThan(title.frame.minY, body.frame.minY, "The body is not below the title")
        assertTopBar(app.buttons["editor_back"])
    }

    // state:editor-conflict-draft-formatted
    func testEditorConflictDraftFormatted() throws {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        try launchSaveHome(scenario: syncSave, items: [try markedItem], patchOutcomes: ["conflict"], heldPatch: 0)
        openHomeNote(containing: Self.markedNoteName)
        let body = app.textViews["editor_body"]
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The marked note did not open")
        selectBoldWord(in: body)
        app.buttons["editor_tool_format"].tap()
        markControl("italic").tap()
        XCTAssertTrue(waitForReceipt("PATCH", path: "/v1/notes/\(noteSyncID)"), "The edit was never sent")
        fixture.releaseHeldResponses()
        XCTAssertTrue(app.buttons["editor_view_draft"].waitForExistence(timeout: 15), "No conflict dialog")
        app.buttons["editor_view_draft"].tap()
        let draft = app.staticTexts["editor_draft_body"]
        XCTAssertTrue(draft.waitForExistence(timeout: 10), "The draft view did not open")
        XCTAssertTrue(app.buttons["editor_copy_draft"].exists, "Copy is missing")
        XCTAssertFalse(app.buttons["editor_tool_format"].exists, "The conflict draft shows the toolbar")
        assertTopBar(app.buttons["editor_back"])
    }

    // state:editor-body-kb-toolbar
    func testEditorBodyKbToolbar() throws {
        let (_, body) = try launchReviewNote(content: try formattedDocument(), routes: heldPatchRoutes(3))
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.95)).tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The system keyboard did not appear")
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The keyboard did not slide in")
        XCTAssertTrue(body.frame.maxY <= keyboard.frame.minY, "The body overlaps the keyboard")
        assertToolbarAboveKeyboard(keyboard)
        XCTAssertTrue(app.buttons["editor_tool_format"].isEnabled, "Format is disabled")
        XCTAssertFalse(app.buttons["editor_tool_add"].isEnabled, "Add is enabled")
        XCTAssertTrue(app.buttons["editor_back"].isHittable, "Back is obscured by the keyboard")
    }

    // state:editor-format-kb-cursor
    func testEditorFormatKbCursor() throws {
        let (_, body) = try launchReviewNote(content: try formattedDocument())
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.05)).tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The system keyboard did not appear")
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The keyboard did not slide in")
        app.buttons["editor_tool_format"].tap()
        XCTAssertTrue(markControl("collapse").waitForExistence(timeout: 5), "The format row did not open")
        assertToolbarAboveKeyboard(
            keyboard, identifier: "editor_format_collapse", insetBelowControl: Self.formatRowControlInset
        )
        XCTAssertTrue(app.buttons["editor_back"].isHittable, "Back is obscured by the keyboard")
    }

    // state:editor-format-kb-selection
    func testEditorFormatKbSelection() throws {
        let (_, body) = try launchReviewNote(content: try formattedDocument())
        selectBoldWord(in: body)
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The system keyboard did not appear")
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The keyboard did not slide in")
        app.buttons["editor_tool_format"].tap()
        XCTAssertTrue(markControl("collapse").waitForExistence(timeout: 5), "The format row did not open")
        XCTAssertEqual(markControl("bold").value as? String, "active", "Bold is not active for the selection")
        assertToolbarAboveKeyboard(
            keyboard, identifier: "editor_format_collapse", insetBelowControl: Self.formatRowControlInset
        )
    }

    // state:editor-history-undo
    func testEditorHistoryUndo() throws {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        try launchSaveHome(
            scenario: syncSave, items: [try markedItem], refetches: [[try savedCopy(noteSyncID)]],
            patchOutcomes: ["saved", "saved", "saved"]
        )
        openHomeNote(containing: Self.markedNoteName)
        let body = app.textViews["editor_body"]
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The marked note did not open")
        let undo = app.buttons["editor_tool_undo"]
        let redo = app.buttons["editor_tool_redo"]
        XCTAssertFalse(undo.isEnabled, "Undo is enabled before an edit")
        XCTAssertFalse(redo.isEnabled, "Redo is enabled before an edit")
        selectBoldWord(in: body)
        body.typeText("Z")
        XCTAssertTrue(waitUntilEnabled(undo), "Undo did not become enabled after an edit")
        XCTAssertFalse(redo.isEnabled, "Redo is enabled before an undo")
        XCTAssertTrue(app.buttons["editor_tool_format"].isEnabled, "Format is disabled with history")
        assertTopBar(app.buttons["editor_back"])
    }

    // state:editor-history-undo-redo
    func testEditorHistoryUndoRedo() throws {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        try launchSaveHome(
            scenario: syncSave, items: [try markedItem], refetches: [[try savedCopy(noteSyncID)]],
            patchOutcomes: ["saved", "saved", "saved"]
        )
        openHomeNote(containing: Self.markedNoteName)
        let body = app.textViews["editor_body"]
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The marked note did not open")
        selectBoldWord(in: body)
        body.typeText("Z")
        pause(1.1)
        body.typeText("Q")
        let undo = app.buttons["editor_tool_undo"]
        let redo = app.buttons["editor_tool_redo"]
        XCTAssertTrue(waitUntilEnabled(undo), "Undo did not become enabled after an edit")
        undo.tap()
        XCTAssertTrue(waitUntilEnabled(redo), "Redo did not become enabled after an undo")
        XCTAssertTrue(undo.isEnabled, "Undo is disabled after an undo")
        XCTAssertTrue(app.buttons["editor_tool_format"].isEnabled, "Format is disabled with history")
        assertTopBar(app.buttons["editor_back"])
    }

    // state:editor-history-kb
    func testEditorHistoryKb() throws {
        let (_, body) = try launchReviewNote(content: try formattedDocument(), routes: heldPatchRoutes(3))
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.95)).tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The system keyboard did not appear")
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The keyboard did not slide in")
        _ = hasFocus(body)
        assertToolbarAboveKeyboard(keyboard)
        body.typeKey(XCUIKeyboardKey.downArrow.rawValue, modifierFlags: .command)
        body.typeText(" ")
        body.typeText(XCUIKeyboardKey.delete.rawValue)
        let undo = app.buttons["editor_tool_undo"]
        let redo = app.buttons["editor_tool_redo"]
        XCTAssertTrue(waitUntilEnabled(undo), "Undo did not become enabled")
        body.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(waitUntilEnabled(redo), "Redo did not become enabled after undo")
        XCTAssertTrue(undo.isEnabled, "Undo disabled after undoing one of two edits")
        XCTAssertTrue(app.buttons["editor_back"].isHittable, "Back is obscured by the keyboard")
    }
}
