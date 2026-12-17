import XCTest

/// Shared base for the folders-tree journey classes: the My Notes tree fixture, the item and step helpers,
/// and the Folders opening every class uses against the loopback fixture. It declares no test methods, so each
/// journey file is its own XCTestCase class.
class FoldersTreeJourneyTestCase: UITestHTTPTestCase {
    private static let scenarioName = "folders-tree"

    static func item(
        _ id: String,
        _ type: String,
        _ name: String,
        parent: String? = nil,
        key: String
    ) -> [String: Any] {
        [
            "id": id, "userId": "fixture-account", "type": type, "parentId": parent as Any? ?? NSNull(),
            "name": name, "content": "", "sortKey": key, "version": 1, "deviceId": "fixture-device",
            "lastSyncedVersion": 1, "createdAt": "2026-01-01T00:00:00Z", "updatedAt": "2026-05-01T00:00:00Z",
            "deletedAt": NSNull(), "isFavorite": false, "isShared": false, "accessRole": "full_access"
        ]
    }

    static let first: [[String: Any]] = [
        item("work", "folder", "Work", key: "a0"),
        item("plan", "note", "Roadmap", parent: "work", key: "a0"),
        item("ideas", "folder", "Ideas", key: "a1")
    ]

    static var second: [[String: Any]] {
        first + [item("new", "folder", "Projects", parent: "work", key: "a00")]
    }

    // MARK: Helpers

    /// The scrim above the sheet dismisses it.
    func tapOutsideSheet() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
    }

    func row(_ name: String) -> XCUIElement {
        app.buttons.matching(identifier: "folders_tree_row").matching(NSPredicate(format: "label == %@", name))
            .firstMatch
    }

    func waitForDisappearance(of element: XCUIElement) -> Bool {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter.wait(for: [gone], timeout: 10) == .completed
    }

    /// The Folders tree items of `folders-tree-items.json`: Work with Roadmap inside, and Ideas.
    static func sharedTree(_ scenario: SharedScenario) throws -> [[String: Any]] {
        let mocks = scenario.json["apiMocks"] as? [[String: Any]] ?? []
        return try XCTUnwrap(mocks.first?["response"] as? [[String: Any]])
    }

    static func step(items: [[String: Any]], status: Int = 200, hold: Bool = false) throws -> NotesStep {
        let base = try NotesFixture.homePreviewSteps(items: items, holdFirst: hold)[0]
        return NotesStep(authorization: base.authorization, status: status, body: base.body, hold: hold)
    }

    func openFolders(
        treeStep: NotesStep? = nil,
        posts: [FixtureRoute]? = nil,
        later: [[String: Any]]? = nil,
        initial: [[String: Any]]? = nil,
        waitForRows: Bool = true
    ) throws {
        let home = try NotesFixture.homePreviewSteps(items: [])
        let opening = try treeStep.map { [$0] } ?? NotesFixture.homePreviewSteps(items: initial ?? Self.first)
        let reloaded = try NotesFixture.homePreviewSteps(items: later ?? Self.second)
        // Each editor open and each tree reload takes one `GET /v1/items` step; unused steps are never sent.
        fixture.registerNotesSteps(home + opening + Array(repeating: reloaded, count: 6).flatMap { $0 },
                                   scenario: Self.scenarioName)
        fixture.register(posts ?? [
            FixtureRoute(method: "POST", path: "/v1/folders", status: 201, body: Data("{}".utf8)),
            FixtureRoute(method: "POST", path: "/v1/notes", status: 201, body: Data("{}".utf8))
        ], scenario: Self.scenarioName)
        let arguments = [LoopbackFixtureServer.scenarioArgument, Self.scenarioName]
        fixture.configure(for: arguments)
        app.launchArguments += try seededSession("authorizationCodeGrant") + arguments
        app.launch()
        XCTAssertTrue(app.buttons["sample_tab_folders"].waitForExistence(timeout: 20))
        app.buttons["sample_tab_folders"].tap()
        if waitForRows {
            XCTAssertTrue(row("Work").waitForExistence(timeout: 20), "the tree did not load")
        }
    }
}
