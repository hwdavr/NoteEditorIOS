import Foundation

/// What a bookmark block shows besides its address. `description` is `nil` when the stored block has none. A bookmark
/// that is not `isAvailable` stands in for stored data that cannot be kept on a save, so it is shown and never written.
struct BookmarkDetails: Equatable, Sendable {
    var title: String
    var description: String?
    var isAvailable = true

    /// The details of a bookmark whose page was not looked up.
    static func hostOnly(_ address: String) -> BookmarkDetails {
        BookmarkDetails(title: BookmarkAddress.host(of: address), description: "")
    }

    static let unavailable = BookmarkDetails(title: "", isAvailable: false)
}

/// The one rule for the address a bookmark may save, open and hold. It is applied to the trimmed text itself, so that
/// the app and a browser cannot disagree about the host (web-bookmarks#AC-001, AC-002, AC-028).
enum BookmarkAddress {
    private static let maxLength = 2_048
    private static let maxPort = 65_535
    private static let schemes = ["http://", "https://"]
    private static let pathStarts: Set<Unicode.Scalar> = ["/", "?", "#"]
    private static let forbidden: Set<Unicode.GeneralCategory> = [
        .spaceSeparator, .lineSeparator, .paragraphSeparator, .control, .format
    ]
    private static let labelCategories: Set<Unicode.GeneralCategory> = [
        .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber,
        .nonspacingMark, .spacingMark
    ]

    /// The address to store, or `nil` when `input` may not be saved or opened.
    static func accepted(_ input: String) -> String? {
        let address = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard address.utf16.count <= maxLength, !address.unicodeScalars.contains(where: isForbidden),
              let authority = authority(of: address), host(in: authority) != nil else { return nil }
        return address
    }

    /// The host of an accepted address, as written.
    static func host(of address: String) -> String {
        authority(of: address).flatMap(host(in:)) ?? ""
    }

    private static func isForbidden(_ scalar: Unicode.Scalar) -> Bool {
        scalar == "\\" || scalar.properties.isWhitespace || forbidden.contains(scalar.properties.generalCategory)
    }

    /// What lies between the scheme and the path; `nil` for another scheme.
    private static func authority(of address: String) -> [Unicode.Scalar]? {
        guard let scheme = schemes.first(where: { address.lowercased().hasPrefix($0) }) else { return nil }
        let rest = address.unicodeScalars.dropFirst(scheme.unicodeScalars.count)
        return Array(rest.prefix { !pathStarts.contains($0) })
    }

    /// The host of "host", "host:port" or "[ipv6]:port"; `nil` for userinfo, a bad host or a bad port.
    private static func host(in authority: [Unicode.Scalar]) -> String? {
        guard !authority.contains("@") else { return nil }
        let bracketed = authority.first == "["
        let end: Int
        if bracketed {
            guard let close = authority.firstIndex(of: "]") else { return nil }
            end = close + 1
        } else {
            end = authority.firstIndex(of: ":") ?? authority.count
        }
        let host = authority[..<end]
        let rest = authority[end...]
        let portValid = rest.isEmpty || rest.first == ":" && isPort(rest.dropFirst())
        let hostValid = bracketed ? isIPv6(host.dropFirst().dropLast()) : isName(host)
        return portValid && hostValid ? String(String.UnicodeScalarView(host)) : nil
    }

    private static func isPort(_ port: ArraySlice<Unicode.Scalar>) -> Bool {
        guard !port.isEmpty, port.count <= 5, port.allSatisfy({ ("0"..."9").contains($0) }) else { return false }
        return (1...maxPort).contains(Int(String(String.UnicodeScalarView(port))) ?? 0)
    }

    private static func isIPv6(_ literal: ArraySlice<Unicode.Scalar>) -> Bool {
        literal.filter { $0 == ":" }.count >= 2
            && literal.allSatisfy { $0.properties.isASCIIHexDigit || $0 == ":" || $0 == "." }
    }

    /// Labels of letters, digits, combining marks, hyphen and underscore; one trailing dot is allowed.
    private static func isName(_ host: ArraySlice<Unicode.Scalar>) -> Bool {
        let name = host.last == "." ? host.dropLast() : host
        return name.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
            !label.isEmpty && label.allSatisfy {
                $0 == "-" || $0 == "_" || $0.value > 0xFFFF || labelCategories.contains($0.properties.generalCategory)
            }
        }
    }
}
