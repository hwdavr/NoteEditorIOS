import XCTest

/// Shimmer motion on the shipped app. Each test requires the Reduce Motion state its run was started with
/// (`EDITOR_EXPECTED_MOTION`, set by the run script on the simulator); a check that cannot read it fails.
/// Motion is observed by two captures of the same region a pause apart: identical means nothing moved.
final class EditorStatusLoadingMotionTests: EditorJourneyTestCase {
    /// The shipped app this file drives under Reduce Motion; each launch carries the held fixtures.
    private var shippedApp: XCUIApplication { app }

    /// A Home list held on its first answer, so the folder-strip placeholders stay on screen.
    private func openHeldHome(scenario: SharedScenario) throws {
        let steps = try NotesFixture.homePreviewSteps(scenario: scenario, holdFirst: true)
        let scenarioName = "editor-status-home-held"
        fixture.registerNotesSteps(steps, scenario: scenarioName)
        let arguments = [LoopbackFixtureServer.scenarioArgument, scenarioName]
        fixture.configure(for: arguments)
        shippedApp.launchArguments += try seededSession("authorizationCodeGrant") + arguments
        shippedApp.launch()
        XCTAssertTrue(element("home_recent_folders_heading").waitForExistence(timeout: 20), "Home did not open")
    }

    // note-editor#AC-085
    func testEditorSkeletonIsStaticWhenReduceMotionIsOn() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        guard let mode = expectedMotionState() else { return }
        XCTAssertEqual(mode, "static", "This test needs the Reduce Motion run; the run started with \(mode)")
        _ = try openStatusNote(scenario: scenario, hold: true, waitForEditor: false)
        let skeleton = element("editor_loading_skeleton")
        XCTAssertTrue(skeleton.waitForExistence(timeout: 15), "The loading skeleton is missing")
        XCTAssertTrue(
            staysStill({ skeleton.screenshot().pngRepresentation }),
            "The editor skeleton still moves with Reduce Motion on"
        )
        fixture.releaseHeldResponses()
    }

    // note-editor#AC-104
    func testHomeFolderPlaceholdersAnimateWhenMotionIsAllowed() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        guard let mode = expectedMotionState() else { return }
        XCTAssertEqual(mode, "animated", "This test needs the motion-allowed run; the run started with \(mode)")
        try openHeldHome(scenario: scenario)
        XCTAssertFalse(
            staysStill({ self.homeStripCapture() }),
            "The Home folder-strip placeholders do not animate with motion allowed"
        )
        fixture.releaseHeldResponses()
        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 20), "Home did not load after release")
        XCTAssertTrue(element("home_notes_heading").waitForExistence(timeout: 15), "Home notes did not load")
    }

    // note-editor#AC-085
    /// Motion-allowed counterpart of the static skeleton row: the same skeleton must move, so the static row cannot pass
    /// by ignoring the setting.
    func testEditorSkeletonAnimatesWhenMotionIsAllowed() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        guard let mode = expectedMotionState() else { return }
        XCTAssertEqual(mode, "animated", "This test needs the motion-allowed run; the run started with \(mode)")
        _ = try openStatusNote(scenario: scenario, hold: true, waitForEditor: false)
        let skeleton = element("editor_loading_skeleton")
        XCTAssertTrue(skeleton.waitForExistence(timeout: 15), "The loading skeleton is missing")
        XCTAssertFalse(
            staysStill({ skeleton.screenshot().pngRepresentation }),
            "The editor skeleton does not animate with motion allowed"
        )
        fixture.releaseHeldResponses()
    }

    // note-editor#AC-105
    func testEveryShimmerIsStaticWhenReduceMotionIsOn() throws {
        guard let mode = expectedMotionState() else { return }
        XCTAssertEqual(mode, "static", "This test needs the Reduce Motion run; the run started with \(mode)")
        // Requests are answered in order: the held Home list first, then the held editor load of the status note.
        let scenario = try SharedScenario.load("home-preview-items.json")
        let items = try statusItems(scenario: scenario, body: Self.statusNoteBody, accessRole: "full_access")
        let home = try NotesFixture.homePreviewSteps(scenario: scenario, items: items)[0]
        let heldHome = NotesStep(authorization: home.authorization, status: home.status, body: home.body, hold: true)
        let detail = NotesStep(
            authorization: home.authorization, status: 200,
            body: try JSONSerialization.data(withJSONObject: items), hold: true
        )
        let scenarioName = "editor-status-shimmer"
        fixture.registerNotesSteps([heldHome, detail], scenario: scenarioName)
        let arguments = [LoopbackFixtureServer.scenarioArgument, scenarioName]
        fixture.configure(for: arguments)
        shippedApp.launchArguments += try seededSession("authorizationCodeGrant") + arguments
        shippedApp.launch()
        XCTAssertTrue(element("home_recent_folders_heading").waitForExistence(timeout: 20), "Home did not open")
        XCTAssertTrue(
            staysStill({ self.homeStripCapture() }),
            "A Home folder-strip placeholder still moves with Reduce Motion on"
        )
        fixture.releaseHeldResponses()
        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 20), "Home did not load after release")

        // The editor skeleton is the second use of the shared shimmer: the held editor load keeps it on screen.
        openHomeNote(containing: Self.statusNoteTitle)
        let skeleton = element("editor_loading_skeleton")
        XCTAssertTrue(skeleton.waitForExistence(timeout: 15), "The editor skeleton is missing")
        XCTAssertTrue(
            staysStill({ skeleton.screenshot().pngRepresentation }),
            "The editor skeleton still moves with Reduce Motion on"
        )
        fixture.releaseHeldResponses()
    }
}
