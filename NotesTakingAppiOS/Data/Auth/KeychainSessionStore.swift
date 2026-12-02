import Foundation
import Security

enum SessionStoreError: Error, Equatable, Sendable {
    /// The Keychain reported an error (OSStatus).
    case keychain(OSStatus)
    /// The stored payload could not be encoded.
    case encoding
}

protocol SessionStoring: Sendable {
    /// Returns `nil` when no session is stored or the stored payload is unusable (it is then removed).
    func load() throws -> Session?
    func save(_ session: Session) throws
    func delete() throws
}

/// One versioned generic-password item holding the complete session, readable after the first unlock and
/// never migrated to another device.
struct KeychainSessionStore: SessionStoring {
    static let schemaVersion = 1

    private struct Payload: Codable {
        let version: Int
        let subject: String
        let generation: UUID
        let accessToken: String
        let refreshToken: String?
        let idToken: String?
        let expiresAt: Date
        let name: String?
        let email: String?
    }

    let service: String
    let account: String

    init(service: String, account: String = "session") {
        self.service = service
        self.account = account
    }

    private var identityQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    func load() throws -> Session? {
        var query = identityQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw SessionStoreError.keychain(status) }
        guard let session = Self.decode(data) else {
            try delete()
            return nil
        }
        return session
    }

    func save(_ session: Session) throws {
        let payload = Payload(
            version: Self.schemaVersion,
            subject: session.identity.subject,
            generation: session.identity.generation,
            accessToken: session.credentials.accessToken,
            refreshToken: session.credentials.refreshToken,
            idToken: session.credentials.idToken,
            expiresAt: session.credentials.expiresAt,
            name: session.profile.name,
            email: session.profile.email
        )
        guard let data = try? JSONEncoder().encode(payload) else { throw SessionStoreError.encoding }
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        var status = SecItemUpdate(identityQuery as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(identityQuery.merging(attributes) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw SessionStoreError.keychain(status) }
    }

    func delete() throws {
        let status = SecItemDelete(identityQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw SessionStoreError.keychain(status) }
    }

    private static func decode(_ data: Data) -> Session? {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data),
              payload.version == schemaVersion,
              !payload.subject.isEmpty, !payload.accessToken.isEmpty else { return nil }
        return Session(
            identity: SessionIdentity(subject: payload.subject, generation: payload.generation),
            credentials: SessionCredentials(
                accessToken: payload.accessToken,
                refreshToken: payload.refreshToken,
                idToken: payload.idToken,
                expiresAt: payload.expiresAt
            ),
            profile: AccountProfile(name: payload.name, email: payload.email)
        )
    }
}
