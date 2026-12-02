import Foundation

/// Opaque identity of one authenticated session. A new `generation` is issued for every sign-in so work started
/// for an earlier session can be recognised and dropped.
struct SessionIdentity: Hashable, Sendable {
    let subject: String
    let generation: UUID
}

/// Display values taken from the provider profile. Only trimmed, non-blank values are kept; a value that
/// repeats the name is dropped from `email` so the same text is never displayed twice.
struct AccountProfile: Equatable, Sendable {
    static let maxLength = 256

    let name: String?
    let email: String?

    static let unavailable = AccountProfile(name: nil, email: nil)

    init(name: String?, email: String?) {
        let cleanName = Self.sanitize(name)
        let cleanEmail = Self.sanitize(email)
        self.name = cleanName
        self.email = cleanEmail == cleanName ? nil : cleanEmail
    }

    private static func sanitize(_ value: String?) -> String? {
        guard let value else { return nil }
        let printable = value.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        let trimmed = String(String.UnicodeScalarView(printable)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(maxLength))
    }
}

/// Credentials that authorise and renew one session. They never leave the domain and data layers.
struct SessionCredentials: Equatable, Sendable {
    let accessToken: String
    let refreshToken: String?
    let idToken: String?
    let expiresAt: Date
}

struct Session: Equatable, Sendable {
    let identity: SessionIdentity
    let credentials: SessionCredentials
    let profile: AccountProfile
}

/// Token-free view of the current session, the only form handed to view models.
struct ActiveAccount: Equatable, Sendable {
    let identity: SessionIdentity
    let profile: AccountProfile
}

extension Session {
    var account: ActiveAccount { ActiveAccount(identity: identity, profile: profile) }
}
