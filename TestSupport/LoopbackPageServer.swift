import Foundation
import Network
import Security

/// The answer of the loopback page server to one request.
enum PageServerAnswer {
    /// Sent after `delay`, then the connection is closed.
    case bytes(Data, delay: TimeInterval = 0)
    /// The request is read and never answered.
    case silence
}

/// One request as the server received it.
struct PageServerReceipt {
    let method: String
    let target: String
    /// Header names in lower case.
    let headers: [String: String]
    let raw: String
    var url: String { "https://\(headers["host"] ?? "")\(target)" }
}

/// A TLS server on the IPv4 loopback interface that stands in for a website. It fails loudly when it cannot listen.
final class LoopbackPageServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "test.loopback-page-server")
    private let lock = NSLock()
    private var listener: NWListener?
    private var connections: [NWConnection] = []
    private var recorded: [PageServerReceipt] = []
    private let answer: @Sendable (PageServerReceipt) -> PageServerAnswer
    private(set) var port: UInt16 = 0

    var receipts: [PageServerReceipt] {
        lock.lock(); defer { lock.unlock() }
        return recorded
    }

    init(identity: SecIdentity, answer: @escaping @Sendable (PageServerReceipt) -> PageServerAnswer) throws {
        self.answer = answer
        let tls = NWProtocolTLS.Options()
        guard let secured = sec_identity_create(identity) else { throw TestCertificateError.encoding }
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, secured)
        let parameters = NWParameters(tls: tls)
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready, .failed: ready.signal()
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        listener.start(queue: queue)
        guard ready.wait(timeout: .now() + 5) == .success, let bound = listener.port?.rawValue else {
            listener.cancel()
            throw FixtureServerFailure()
        }
        self.listener = listener
        port = bound
    }

    struct FixtureServerFailure: Error {}

    func stop() {
        lock.lock()
        let open = connections
        connections = []
        lock.unlock()
        open.forEach { $0.cancel() }
        listener?.cancel()
    }

    private func accept(_ connection: NWConnection) {
        lock.lock()
        connections.append(connection)
        lock.unlock()
        connection.start(queue: queue)
        receive(connection, collected: Data())
    }

    private func receive(_ connection: NWConnection, collected: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, _, _ in
            guard let self, let data else {
                connection.cancel()
                return
            }
            let all = collected + data
            guard let text = String(data: all, encoding: .utf8), text.contains("\r\n\r\n") else {
                self.receive(connection, collected: all)
                return
            }
            self.respond(to: text, on: connection)
        }
    }

    private func respond(to text: String, on connection: NWConnection) {
        let lines = text.components(separatedBy: "\r\n")
        let parts = (lines.first ?? "").split(separator: " ").map(String.init)
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let receipt = PageServerReceipt(
            method: parts.first ?? "", target: parts.count > 1 ? parts[1] : "", headers: headers, raw: text
        )
        lock.lock()
        recorded.append(receipt)
        lock.unlock()
        guard case .bytes(let data, let delay) = answer(receipt) else { return }
        queue.asyncAfter(deadline: .now() + delay) {
            connection.send(content: data, contentContext: .finalMessage, isComplete: true,
                            completion: .contentProcessed { _ in connection.cancel() })
        }
    }
}
