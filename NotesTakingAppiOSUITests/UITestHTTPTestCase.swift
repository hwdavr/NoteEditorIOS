import Foundation
import Network
import XCTest

/// One canned response of the loopback fixture server.
struct FixtureRoute {
    let method: String
    let path: String
    let status: Int
    let body: Data
    let headers: [String: String]

    init(method: String = "GET", path: String, status: Int = 200, body: Data = Data(), headers: [String: String] = [:]) {
        self.method = method
        self.path = path
        self.status = status
        self.body = body
        self.headers = headers
    }
}

/// Redacted record of a request the app made: method, path and whether credentials were present, never their values.
struct FixtureReceipt: Equatable {
    let method: String
    let path: String
    let hasAuthorization: Bool
}

enum FixtureServerError: Error {
    case listenerFailed(String)
    case listenerTimedOut
}

/// Minimal HTTP server bound to the IPv4 loopback interface only. Routes are selected per scenario
/// (`-UITestScenario <name>`, default `default`); unregistered requests get 404.
final class LoopbackFixtureServer: @unchecked Sendable {
    static let scenarioArgument = "-UITestScenario"

    private let queue = DispatchQueue(label: "ui-test.loopback-fixture")
    private let lock = NSLock()
    private var listener: NWListener?
    private var routesByScenario: [String: [FixtureRoute]] = [:]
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

    /// Selects the server state for the launch arguments the app is about to receive and clears earlier receipts.
    func configure(for launchArguments: [String]) {
        lock.lock(); defer { lock.unlock() }
        recorded = []
        if let index = launchArguments.firstIndex(of: Self.scenarioArgument), launchArguments.indices.contains(index + 1) {
            activeScenario = launchArguments[index + 1]
        } else {
            activeScenario = "default"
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
        lock.unlock()
        current?.cancel()
    }

    private final class FailureBox: @unchecked Sendable { var message: String? }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, _, _ in
            guard let self, let data, let request = String(data: data, encoding: .utf8) else {
                connection.cancel()
                return
            }
            connection.send(content: self.respond(to: request), completion: .contentProcessed { _ in connection.cancel() })
        }
    }

    private func respond(to request: String) -> Data {
        let lines = request.components(separatedBy: "\r\n")
        let requestLine = (lines.first ?? "").split(separator: " ")
        let method = requestLine.first.map(String.init) ?? ""
        let target = requestLine.count > 1 ? String(requestLine[1]) : ""
        let path = target.split(separator: "?", maxSplits: 1).first.map(String.init) ?? target
        let hasAuthorization = lines.contains { $0.lowercased().hasPrefix("authorization:") }

        lock.lock()
        recorded.append(FixtureReceipt(method: method, path: path, hasAuthorization: hasAuthorization))
        let route = routesByScenario[activeScenario]?.first { $0.method == method && $0.path == path }
        lock.unlock()

        let status = route?.status ?? 404
        let body = route?.body ?? Data()
        var head = "HTTP/1.1 \(status) \(HTTPURLResponse.localizedString(forStatusCode: status))\r\n"
        head += "Content-Length: \(body.count)\r\nConnection: close\r\n"
        for (name, value) in route?.headers ?? [:] { head += "\(name): \(value)\r\n" }
        return Data(head.utf8) + Data("\r\n".utf8) + body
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
