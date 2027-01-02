import Foundation
import Network

/// Why an exchange with a page server ended without a connection or a request going out.
struct PageConnectionFailure: Error {}

/// One TLS connection to an address the caller has already checked. The certificate is verified against the host name
/// by the system, whatever address is dialed, and no proxy is used.
final class PageConnection: @unchecked Sendable {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "page-connection")
    /// Only touched on `queue`, which delivers every state change.
    private var opening: CheckedContinuation<Void, Error>?
    private let maximumRead = 16 * 1024

    /// `secure` adjusts the TLS options of a test composition; the app passes none.
    init(endpoint: NWEndpoint, serverName: String, secure: (@Sendable (sec_protocol_options_t) -> Void)? = nil) {
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        sec_protocol_options_set_tls_server_name(options, serverName)
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv12)
        sec_protocol_options_add_tls_application_protocol(options, "http/1.1")
        secure?(options)
        let parameters = NWParameters(tls: tls)
        parameters.preferNoProxies = true
        connection = NWConnection(to: endpoint, using: parameters)
    }

    /// Returns once TLS is established. A refused certificate, an unreachable address or a cancellation throws.
    func open() async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                queue.async { [self] in
                    opening = continuation
                    connection.stateUpdateHandler = { [weak self] state in self?.changed(to: state) }
                    connection.start(queue: queue)
                }
            }
        } onCancel: {
            connection.cancel()
        }
    }

    private func changed(to state: NWConnection.State) {
        switch state {
        case .ready: finishOpening(.success(()))
        // A connection that waits for a better path is not worth the deadline; a refused certificate waits too.
        case .waiting, .failed, .cancelled:
            connection.cancel()
            finishOpening(.failure(PageConnectionFailure()))
        default: break
        }
    }

    private func finishOpening(_ result: Result<Void, Error>) {
        opening?.resume(with: result)
        opening = nil
    }

    func send(_ data: Data) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                connection.send(content: data, completion: .contentProcessed { error in
                    continuation.resume(with: error.map { .failure($0) } ?? .success(()))
                })
            }
        } onCancel: {
            connection.cancel()
        }
    }

    /// The next bytes, or `nil` once the server has no more to give.
    func receive() async -> Data? {
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
                connection.receive(minimumIncompleteLength: 1, maximumLength: maximumRead) { data, _, _, _ in
                    // The end of the stream and a dropped connection both arrive without data.
                    continuation.resume(returning: data.flatMap { $0.isEmpty ? nil : $0 })
                }
            }
        } onCancel: {
            connection.cancel()
        }
    }

    func close() { connection.cancel() }
}
