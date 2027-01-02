import Foundation

/// An IP address as 4 or 16 bytes.
struct PageAddress: Equatable, Sendable {
    let bytes: [UInt8]

    init?(bytes: [UInt8]) {
        guard bytes.count == 4 || bytes.count == 16 else { return nil }
        self.bytes = bytes
    }

    /// Reads an address literal without resolving anything: four plain decimal parts, or IPv6 without a zone.
    init?(literal: String) {
        if literal.contains(":") {
            var address = in6_addr()
            guard !literal.contains("%"), inet_pton(AF_INET6, literal, &address) == 1 else { return nil }
            bytes = withUnsafeBytes(of: &address) { Array($0) }
        } else {
            let parts = literal.split(separator: ".", omittingEmptySubsequences: false)
            let values = parts.compactMap { part -> UInt8? in
                let plain = part.allSatisfy { ("0"..."9").contains($0) } && (part.count == 1 || part.first != "0")
                return plain ? UInt8(part) : nil
            }
            guard parts.count == 4, values.count == 4 else { return nil }
            bytes = values
        }
    }

    /// Whether the address is on the public Internet, by the IANA special-purpose registries. Anything not recognized
    /// as public is not (web-bookmarks#AC-014).
    var isPublic: Bool {
        if bytes.count == 4 { return Self.isPublicV4(bytes) }
        // An IPv4 address carried inside IPv6, mapped or translated by the well-known prefix, is judged as itself.
        if Self.mapped.contains(bytes) || Self.translated.contains(bytes) {
            return Self.isPublicV4(Array(bytes.suffix(4)))
        }
        return Self.globalUnicast.contains(bytes) && !Self.specialV6.contains { $0.contains(bytes) }
    }

    private static func isPublicV4(_ bytes: [UInt8]) -> Bool {
        !specialV4.contains { $0.contains(bytes) }
    }

    private struct Block: Sendable {
        let prefix: [UInt8]
        let length: Int

        init(_ text: String, _ length: Int) {
            var address = in6_addr()
            var address4 = in_addr()
            if inet_pton(AF_INET, text, &address4) == 1 {
                prefix = withUnsafeBytes(of: &address4) { Array($0) }
            } else {
                // The literals below are fixed and valid; an unreadable one would block nothing it should not.
                _ = inet_pton(AF_INET6, text, &address)
                prefix = withUnsafeBytes(of: &address) { Array($0) }
            }
            self.length = length
        }

        func contains(_ bytes: [UInt8]) -> Bool {
            guard bytes.count == prefix.count else { return false }
            return (0..<length).allSatisfy { bit in
                let mask = UInt8(0x80) >> (bit % 8)
                return bytes[bit / 8] & mask == prefix[bit / 8] & mask
            }
        }
    }

    private static let specialV4 = [
        Block("0.0.0.0", 8), Block("10.0.0.0", 8), Block("100.64.0.0", 10), Block("127.0.0.0", 8),
        Block("169.254.0.0", 16), Block("172.16.0.0", 12), Block("192.0.0.0", 24), Block("192.0.2.0", 24),
        Block("192.88.99.0", 24), Block("192.168.0.0", 16), Block("198.18.0.0", 15), Block("198.51.100.0", 24),
        Block("203.0.113.0", 24), Block("224.0.0.0", 4), Block("240.0.0.0", 4)
    ]
    private static let mapped = Block("::ffff:0:0", 96)
    private static let translated = Block("64:ff9b::", 96)
    private static let globalUnicast = Block("2000::", 3)
    private static let specialV6 = [
        Block("2001::", 23), Block("2001:db8::", 32), Block("2002::", 16), Block("3fff::", 20)
    ]
}

/// What the host of an address allows a page lookup to do.
enum PageHost: Equatable {
    /// A public-looking name: resolve it and check every address.
    case resolve
    /// An address written out: check it as it is.
    case literal(PageAddress)
    /// A single label, a local-use name or a number that a resolver could read as an address.
    case never

    private static let localSuffixes = [
        "localhost", "local", "internal", "home.arpa", "lan", "home", "corp", "intranet", "private", "onion",
        "invalid", "alt"
    ]

    /// `host` is written as in an address, an IPv6 literal in brackets.
    init(_ host: String) {
        if host.hasPrefix("["), host.hasSuffix("]") {
            self = PageAddress(literal: String(host.dropFirst().dropLast())).map(PageHost.literal) ?? .never
            return
        }
        if let address = PageAddress(literal: host) {
            self = .literal(address)
            return
        }
        var name = host.lowercased()
        if name.hasSuffix(".") { name.removeLast() }
        let labels = name.split(separator: ".", omittingEmptySubsequences: false)
        let last = labels.last ?? ""
        let numeric = last.allSatisfy { ("0"..."9").contains($0) } || last.hasPrefix("0x")
        let local = Self.localSuffixes.contains { name == $0 || name.hasSuffix("." + $0) }
        self = labels.count < 2 || labels.contains("") || numeric || local ? .never : .resolve
    }
}
