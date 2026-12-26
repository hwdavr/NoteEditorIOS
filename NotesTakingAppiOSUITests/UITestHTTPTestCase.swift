import Foundation
import Network
import XCTest

/// One canned response of the loopback fixture server. `hold` withholds the response until the test releases it, so
/// the app's request stays in flight while the test inspects the screen.
struct FixtureRoute {
    let method: String
    let path: String
    let status: Int
    let body: Data
    let headers: [String: String]
    let hold: Bool

    init(
        method: String = "GET",
        path: String,
        status: Int = 200,
        body: Data = Data(),
        headers: [String: String] = [:],
        hold: Bool = false
    ) {
        self.method = method
        self.path = path
        self.status = status
        self.body = body
        self.headers = headers
        self.hold = hold
    }
}

/// One ordered step of a scripted Notes endpoint (`notes-authenticated-titles.json` `notes`). It answers the first
/// unused request whose bearer token equals `authorization`. `hold` withholds the response until the test releases it.
struct NotesStep {
    let authorization: String
    let status: Int
    let body: Data
    let hold: Bool
}

/// Redacted record of a request the app made: method, path, whether credentials were present and which scripted step
/// answered it (its index, the masked authorization generation). Token values are never recorded.
struct FixtureReceipt: Equatable {
    let method: String
    let path: String
    let hasAuthorization: Bool
    var step: Int?
    var query: String?
    /// The request body of a POST, kept so a test can check what the app sent (never a credential).
    var body: String?
}

enum FixtureServerError: Error {
    case listenerFailed(String)
    case listenerTimedOut
}

/// Minimal HTTP server bound to the IPv4 loopback interface only. Routes are selected per scenario
/// (`-UITestScenario <name>`, default `default`); unregistered requests get 404. `GET /v1/items` can instead be
/// answered from ordered `NotesStep`s that match the bearer token.
final class LoopbackFixtureServer: @unchecked Sendable {
    static let scenarioArgument = "-UITestScenario"

    private struct HeldResponse {
        let connection: NWConnection
        let data: Data
    }

    private let queue = DispatchQueue(label: "ui-test.loopback-fixture")
    private let lock = NSLock()
    private var listener: NWListener?
    private var routesByScenario: [String: [FixtureRoute]] = [:]
    private var notesStepsByScenario: [String: [NotesStep]] = [:]
    private var usedSteps: [String: Set<Int>] = [:]
    private var usedRoutes: [String: Set<Int>] = [:]
    private var heldResponses: [HeldResponse] = []
    private var activeScenario = "default"
    private var recorded: [FixtureReceipt] = []
    private var port: NWEndpoint.Port?

    var baseURL: URL {
        lock.lock(); defer { lock.unlock() }
        let value = port.map { String($0.rawValue) } ?? "1"
        return URL(string: "http://127.0.0.1:\(value)") ?? URL(fileURLWithPath: "/")
    }

    var receipts: [FixtureReceipt] {
        lock.lock(); defer { lock.unlock() }
        return recorded
    }

    func register(_ routes: [FixtureRoute], scenario: String = "default") {
        lock.lock(); defer { lock.unlock() }
        routesByScenario[scenario, default: []] += routes
    }

    /// Replaces the ordered `GET /v1/items` steps of `scenario`. A request with no matching unused step gets 404 and
    /// its receipt carries no step index, so the test fails on the unexpected request.
    func registerNotesSteps(_ steps: [NotesStep], scenario: String = "default") {
        lock.lock(); defer { lock.unlock() }
        notesStepsByScenario[scenario] = steps
    }

    /// Selects the server state for the launch arguments the app is about to receive and clears earlier receipts.
    func configure(for launchArguments: [String]) {
        lock.lock(); defer { lock.unlock() }
        recorded = []
        usedSteps = [:]
        usedRoutes = [:]
        if let index = launchArguments.firstIndex(of: Self.scenarioArgument),
           launchArguments.indices.contains(index + 1) {
            activeScenario = launchArguments[index + 1]
        } else {
            activeScenario = "default"
        }
    }

    /// Sends every response withheld by a `hold` step, in arrival order.
    func releaseHeldResponses() {
        lock.lock()
        let pending = heldResponses
        heldResponses = []
        lock.unlock()
        for held in pending {
            held.connection.send(content: held.data, completion: .contentProcessed { _ in held.connection.cancel() })
        }
    }

    func start() throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        let ready = DispatchSemaphore(value: 0)
        let failure = FailureBox()
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready: ready.signal()
            case .failed(let error): failure.message = "\(error)"; ready.signal()
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        listener.start(queue: queue)
        guard ready.wait(timeout: .now() + 5) == .success else {
            listener.cancel()
            throw FixtureServerError.listenerTimedOut
        }
        if let message = failure.message {
            listener.cancel()
            throw FixtureServerError.listenerFailed(message)
        }
        lock.lock()
        port = listener.port
        self.listener = listener
        lock.unlock()
    }

    func stop() {
        lock.lock()
        let current = listener
        listener = nil
        let withheld = heldResponses
        heldResponses = []
        lock.unlock()
        for held in withheld { held.connection.cancel() }
        current?.cancel()
    }

    private final class FailureBox: @unchecked Sendable { var message: String? }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection, collected: Data())
    }

    /// Reads until the headers and the whole declared body have arrived: a POST body can follow its headers in a
    /// later segment.
    private func receive(_ connection: NWConnection, collected: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, _, _ in
            guard let self, let data else {
                connection.cancel()
                return
            }
            let all = collected + data
            guard let request = String(data: all, encoding: .utf8) else {
                connection.cancel()
                return
            }
            if !Self.isComplete(request) {
                self.receive(connection, collected: all)
                return
            }
            let answer = self.respond(to: request, connection: connection)
            if answer.hold {
                return
            }
            connection.send(content: answer.data, completion: .contentProcessed { _ in connection.cancel() })
        }
    }

    private static func isComplete(_ request: String) -> Bool {
        let parts = request.components(separatedBy: "\r\n\r\n")
        guard parts.count > 1 else { return false }
        let length = parts[0].components(separatedBy: "\r\n")
            .first { $0.lowercased().hasPrefix("content-length:") }
            .flatMap { Int($0.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)) } ?? 0
        return parts.dropFirst().joined(separator: "\r\n\r\n").utf8.count >= length
    }

    /// Routes registered for the same method and path answer in registration order, one each; the last one repeats.
    /// Called with `lock` held.
    private func takeRoute(method: String, path: String) -> FixtureRoute? {
        let routes = routesByScenario[activeScenario] ?? []
        let matching = routes.indices.filter { routes[$0].method == method && routes[$0].path == path }
        guard let last = matching.last else { return nil }
        let used = usedRoutes[activeScenario, default: []]
        let index = matching.first(where: { !used.contains($0) }) ?? last
        usedRoutes[activeScenario, default: []].insert(index)
        return routes[index]
    }

    private static func httpResponse(status: Int, body: Data, headers: [String: String]) -> Data {
        var head = "HTTP/1.1 \(status) \(HTTPURLResponse.localizedString(forStatusCode: status))\r\n"
        head += "Content-Length: \(body.count)\r\nConnection: close\r\n"
        for (name, value) in headers { head += "\(name): \(value)\r\n" }
        return Data(head.utf8) + Data("\r\n".utf8) + body
    }

    private func respond(to request: String, connection: NWConnection) -> (data: Data, hold: Bool) {
        let lines = request.components(separatedBy: "\r\n")
        let requestLine = (lines.first ?? "").split(separator: " ")
        let method = requestLine.first.map(String.init) ?? ""
        let target = requestLine.count > 1 ? String(requestLine[1]) : ""
        let parts = target.split(separator: "?", maxSplits: 1).map(String.init)
        let path = parts.first ?? target
        let query = parts.count > 1 ? parts[1] : nil
        let authorizationLine = lines.first { $0.lowercased().hasPrefix("authorization:") }
        let bearer: String? = authorizationLine
            .map { String($0.dropFirst("authorization:".count)).trimmingCharacters(in: .whitespaces) }
            .flatMap { $0.hasPrefix("Bearer ") ? String($0.dropFirst("Bearer ".count)) : nil }

        var status = 404
        var body = Data()
        var headers: [String: String] = [:]
        var hold = false

        lock.lock()
        var step: Int?
        if method == "GET", path == "/v1/items", let scripted = notesStepsByScenario[activeScenario] {
            let used = usedSteps[activeScenario, default: []]
            if let index = scripted.indices.first(where: {
                !used.contains($0) && scripted[$0].authorization == bearer
            }) {
                usedSteps[activeScenario, default: []].insert(index)
                step = index
                status = scripted[index].status
                body = scripted[index].body
                headers = ["Content-Type": "application/json"]
                hold = scripted[index].hold
            }
        } else if let route = takeRoute(method: method, path: path) {
            status = route.status
            body = route.body
            headers = route.headers
            hold = route.hold
        }
        recorded.append(FixtureReceipt(
            method: method,
            path: path,
            hasAuthorization: authorizationLine != nil,
            step: step,
            query: query,
            body: request.components(separatedBy: "\r\n\r\n").dropFirst().first.flatMap { $0.isEmpty ? nil : $0 }
        ))
        let data = Self.httpResponse(status: status, body: body, headers: headers)
        // Queued in the receipt's critical section, so a releaseHeldResponses() after the receipt never misses it.
        if hold {
            heldResponses.append(HeldResponse(connection: connection, data: data))
        }
        lock.unlock()
        return (data, hold)
    }
}

/// Base class for every UI test that needs controlled network state. It starts the loopback server before the
/// app launches, passes only the loopback endpoint through launch arguments, and stops the server at teardown.
class UITestHTTPTestCase: XCTestCase {
    let fixture = LoopbackFixtureServer()
    /// Every XCTest invocation gets an isolated local-draft account, stable across relaunches in that test.
    let accountScope = UUID().uuidString
    private(set) var app = XCUIApplication()

    /// Extra launch arguments that select server state (for example `-UITestScenario empty`).
    var launchArguments: [String] { [] }

    override func setUpWithError() throws {
        try skipReviewCaptureIfAsked()
        continueAfterFailure = false
        try fixture.start()
        fixture.configure(for: launchArguments)
        app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-UITestAPIBaseURL", fixture.baseURL.absoluteString] + launchArguments
    }

    override func tearDown() {
        fixture.stop()
    }
}

// MARK: Helpers shared by the journey test classes

extension UITestHTTPTestCase {
    /// Registers the case's ordered steps, selects them with `-UITestScenario`, and launches from the case's session
    /// seed with its renewal outcome. `expectTabs` waits for the signed-in tab shell; cases whose session ends during
    /// the first load launch without that precondition, because the tab shell may never be observed.
    func launchCase(
        _ caseName: String,
        scenario: SharedScenario,
        grants: SharedScenario,
        holdFirst: Bool = false,
        expectTabs: Bool = true,
        extra: [String] = []
    ) throws {
        let entry = try scenario.caseNamed(caseName)
        let session = try XCTUnwrap(entry["session"] as? String)
        let subject = try sessionSubject(session)
        _ = try grants.caseNamed(session)
        fixture.registerNotesSteps(try NotesFixture.steps(caseName, holdFirst: holdFirst), scenario: caseName)
        let scenarioArguments = [LoopbackFixtureServer.scenarioArgument, caseName]
        fixture.configure(for: scenarioArguments)
        let renewal = try NotesFixture.renewalArguments(key: entry["renewal"] as? String, subject: subject)
        if expectTabs {
            try requireSignedInTabs(grant: session, extra: scenarioArguments + renewal + extra)
        } else {
            app.launchArguments += try seededSession(session) + scenarioArguments + renewal + extra
            app.launch()
        }
    }

    /// Waits for the element with `identifier`. When it never appears, attaches the accessibility tree and fails.
    @discardableResult
    func expectElement(
        _ identifier: String,
        _ message: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> XCUIElement {
        let element = app.descendants(matching: .any)[identifier]
        if !element.appears(within: 15) {
            let snapshot = XCTAttachment(string: app.debugDescription)
            snapshot.name = "\(identifier)-accessibility-tree"
            snapshot.lifetime = .keepAlways
            add(snapshot)
            XCTFail("\(message) (\(identifier) not found)", file: file, line: line)
        }
        return element
    }

    // MARK: Shared assertions

    /// Waits for the Home title list and checks the displayed titles, in any grid order.
    func expectTitles(_ expected: [String], file: StaticString = #filePath, line: UInt = #line) {
        let items = app.descendants(matching: .any).matching(identifier: "notes_title_list")
        if !items.firstMatch.appears(within: 15) {
            let snapshot = XCTAttachment(string: app.debugDescription)
            snapshot.name = "home-accessibility-tree"
            snapshot.lifetime = .keepAlways
            add(snapshot)
            XCTFail("no note title is displayed; receipts=\(fixture.receipts)", file: file, line: line)
            return
        }
        let labels = app.staticTexts.matching(NSPredicate(format: "label IN %@", expected))
            .allElementsBoundByIndex.map(\.label)
        XCTAssertEqual(labels.sorted(), expected.sorted(), file: file, line: line)
    }

    /// The session ended: onboarding shows the sign-in-again message and the tab shell is gone.
    func expectSessionExpired(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(
            app.descendants(matching: .any)["onboarding_session_expired"].appears(within: 15),
            "onboarding does not show the sign-in-again message",
            file: file,
            line: line
        )
        XCTAssertTrue(app.buttons["onboarding_log_in"].exists, "onboarding is not displayed", file: file, line: line)
        XCTAssertFalse(
            app.buttons["sample_tab_home"].exists,
            "tabs remain after the session ended",
            file: file,
            line: line
        )
    }

    /// Plain-text body excerpts from the case's first answer, which Home displays in its note cards.
    func noteBodies(_ entry: [String: Any]) throws -> [String] {
        let notes = entry["notes"] as? [[String: Any]] ?? []
        let rows = notes.first?["body"] as? [[String: Any]] ?? []
        return rows.compactMap { $0["content"] as? String }
    }
}
