import Foundation
import Network
import os

/// How a page lookup reaches a website. The app uses the system's name lookup and dials the checked address itself;
/// a debug-only test composition replaces these.
struct PageTransport: Sendable {
    var resolve: @Sendable (String) async -> [PageAddress] = SystemResolver.addresses
    var endpoint: @Sendable (PageAddress, UInt16) -> NWEndpoint = PageTransport.direct
    /// Adjusts TLS; `nil` leaves the system's certificate and host name verification as they are.
    var secure: (@Sendable (sec_protocol_options_t) -> Void)?

    static let direct: @Sendable (PageAddress, UInt16) -> NWEndpoint = { address, port in
        let bytes = Data(address.bytes)
        let host: NWEndpoint.Host = address.bytes.count == 4
            ? .ipv4(IPv4Address(bytes) ?? .any)
            : .ipv6(IPv6Address(bytes) ?? .any)
        return .hostPort(host: host, port: NWEndpoint.Port(rawValue: port) ?? .https)
    }
}

/// The app's page lookup (web-bookmarks#AC-013, AC-014, AC-016, AC-030): one GET per destination over its own
/// connection, only to public addresses, with no cookies, credentials, referrer or cache. Only the kind of an outcome
/// is logged, never an address, a host or page text.
struct DefaultPageDetailsLookup: PageDetailsLookup {
    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "NotesTakingAppiOS", category: "PageLookup"
    )
    private static let maxRedirects = 5
    private static let maxHeadBytes = 64 * 1024
    private static let maxBodyBytes = 512 * 1024
    private static let userAgent = "NotesAppLinkPreview/1.0"

    var transport = PageTransport()

    private enum Answer {
        case redirect(String)
        case page(PageDetails)
    }

    /// One HTTPS address taken apart: the host to verify, the port to dial and what to ask for.
    private struct Destination {
        let url: URL
        let host: String
        let port: UInt16

        /// `nil` unless `address` may be saved and is HTTPS. A name in another script is taken in its ASCII form.
        init?(_ address: String) {
            guard BookmarkAddress.accepted(address) == address, address.lowercased().hasPrefix("https://"),
                  let url = URL(string: address), let encoded = URLComponents(string: address)?.encodedHost,
                  let port = UInt16(exactly: url.port ?? 443) else { return nil }
            // An IPv6 literal comes in brackets.
            let host = encoded.hasPrefix("[") ? String(encoded.dropFirst().dropLast()) : encoded
            let written = BookmarkAddress.host(of: address)
            let bare = written.hasPrefix("[") ? String(written.dropFirst().dropLast()) : written
            // The browser and this client must read the same host out of the address.
            if bare.allSatisfy(\.isASCII), bare.caseInsensitiveCompare(host) != .orderedSame { return nil }
            self.url = url
            self.host = host
            self.port = port
        }

        var isIPv6: Bool { host.contains(":") }

        var hostHeader: String {
            let name = isIPv6 ? "[\(host)]" : host
            return port == 443 ? name : "\(name):\(port)"
        }

        var target: String {
            let path = url.path(percentEncoded: true)
            let query = url.query(percentEncoded: true).map { "?" + $0 } ?? ""
            return (path.isEmpty ? "/" : path) + query
        }
    }

    func details(for address: String) async -> PageDetails? {
        var next = address
        for hop in 0...Self.maxRedirects {
            guard !Task.isCancelled, let destination = Destination(next) else { break }
            let addresses = await checkedAddresses(of: destination)
            guard !addresses.isEmpty else {
                Self.log.info("no lookup: not a public destination")
                return nil
            }
            switch await answer(from: destination, at: addresses) {
            case .page(let details):
                return details
            case .redirect(let location):
                guard hop < Self.maxRedirects,
                      let resolved = URL(string: location, relativeTo: destination.url)?.absoluteString else { break }
                next = resolved
                continue
            case nil:
                Self.log.info("lookup found no readable page")
                return nil
            }
            break
        }
        Self.log.info("lookup stopped at a redirect it does not follow")
        return nil
    }

    /// The addresses that may be dialed: all of the host's, or none when any one of them is not public.
    private func checkedAddresses(of destination: Destination) async -> [PageAddress] {
        let addresses: [PageAddress]
        switch PageHost(destination.isIPv6 ? "[\(destination.host)]" : destination.host) {
        case .never: return []
        case .literal(let address): addresses = [address]
        case .resolve: addresses = await transport.resolve(destination.host)
        }
        return addresses.allSatisfy(\.isPublic) ? addresses : []
    }

    /// The answer of the first address that accepts a verified connection.
    private func answer(from destination: Destination, at addresses: [PageAddress]) async -> Answer? {
        for address in addresses where !Task.isCancelled {
            let connection = PageConnection(
                endpoint: transport.endpoint(address, destination.port), serverName: destination.host,
                secure: transport.secure
            )
            defer { connection.close() }
            do {
                try await connection.open()
            } catch {
                Self.log.info("a page connection was not established")
                continue
            }
            return try? await exchange(destination, over: connection)
        }
        return nil
    }

    private func exchange(_ destination: Destination, over connection: PageConnection) async throws -> Answer? {
        let request = [
            "GET \(destination.target) HTTP/1.1",
            "Host: \(destination.hostHeader)",
            "User-Agent: \(Self.userAgent)",
            "Accept: text/html",
            "Accept-Encoding: identity",
            "Connection: close"
        ].joined(separator: "\r\n") + "\r\n\r\n"
        try await connection.send(Data(request.utf8))

        var received = Data()
        var headEnd: Range<Data.Index>?
        while headEnd == nil {
            guard received.count <= Self.maxHeadBytes, let data = await connection.receive() else { return nil }
            received.append(data)
            headEnd = received.range(of: Data("\r\n\r\n".utf8))
        }
        guard let headEnd, let text = String(bytes: received[..<headEnd.lowerBound], encoding: .isoLatin1) else {
            return nil
        }
        let head = try PageResponseHead(text)
        if head.isRedirect { return head.headers["location"].map(Answer.redirect) }
        guard head.isPage else { return nil }
        return .page(try await readDetails(head, over: connection, first: Data(received[headEnd.upperBound...])))
    }

    /// Reads no further than the end of the head, and never more than the limit.
    private func readDetails(
        _ head: PageResponseHead, over connection: PageConnection, first: Data
    ) async throws -> PageDetails {
        var decoder = try PageBodyDecoder(head)
        var reader = PageHeadReader()
        var body = Data()
        var arrived: Data? = first
        while let data = arrived {
            body.append(try decoder.decode(data).prefix(Self.maxBodyBytes - body.count))
            // Bytes that are not UTF-8 are replaced, never refused.
            reader.read(Array(String(decoding: body, as: UTF8.self).unicodeScalars))
            if reader.ended || decoder.finished || body.count >= Self.maxBodyBytes { break }
            arrived = await connection.receive()
        }
        return reader.details
    }
}

/// The system's name lookup. It cannot be interrupted, so a cancelled caller stops waiting for it.
enum SystemResolver {
    static let addresses: @Sendable (String) async -> [PageAddress] = { host in
        let answer = FirstAnswer<[PageAddress]>()
        DispatchQueue.global(qos: .userInitiated).async { answer.give(lookUp(host)) }
        return await withTaskCancellationHandler {
            await answer.value()
        } onCancel: {
            answer.give([])
        }
    }

    private static func lookUp(_ host: String) -> [PageAddress] {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var found: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &found) == 0 else { return [] }
        defer { freeaddrinfo(found) }
        var addresses: [PageAddress] = []
        var entry = found
        while let info = entry?.pointee {
            // An address of a family this client does not know is kept as unknown, so the host counts as not public.
            let address = bytes(of: info).flatMap { PageAddress(bytes: $0) } ?? PageAddress(bytes: [0, 0, 0, 0])
            if let address, !addresses.contains(address) { addresses.append(address) }
            entry = info.ai_next
        }
        return addresses
    }

    private static func bytes(of info: addrinfo) -> [UInt8]? {
        switch info.ai_family {
        case AF_INET:
            return info.ai_addr?.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { pointer in
                withUnsafeBytes(of: pointer.pointee.sin_addr) { Array($0) }
            }
        case AF_INET6:
            return info.ai_addr?.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { pointer in
                withUnsafeBytes(of: pointer.pointee.sin6_addr) { Array($0) }
            }
        default:
            return nil
        }
    }
}
