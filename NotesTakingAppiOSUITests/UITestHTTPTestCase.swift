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
            let answer = self.respond(to: request)
            if answer.hold {
                self.lock.lock()
                self.heldResponses.append(HeldResponse(connection: connection, data: answer.data))
                self.lock.unlock()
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

    private func respond(to request: String) -> (data: Data, hold: Bool) {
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
        } else if let route = routesByScenario[activeScenario]?
            .first(where: { $0.method == method && $0.path == path }) {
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
        lock.unlock()

        var head = "HTTP/1.1 \(status) \(HTTPURLResponse.localizedString(forStatusCode: status))\r\n"
        head += "Content-Length: \(body.count)\r\nConnection: close\r\n"
        for (name, value) in headers { head += "\(name): \(value)\r\n" }
        return (Data(head.utf8) + Data("\r\n".utf8) + body, hold)
    }
}

/// Base class for every UI test that needs controlled network state. It starts the loopback server before the
/// app launches, passes only the loopback endpoint through launch arguments, and stops the server at teardown.
class UITestHTTPTestCase: XCTestCase {
    let fixture = LoopbackFixtureServer()
    private(set) var app = XCUIApplication()

    /// Extra launch arguments that select server state (for example `-UITestScenario empty`).
    var launchArguments: [String] { [] }

    override func setUpWithError() throws {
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
