import CryptoKit
import Foundation
import os
import Security

/// What the draft store reports about itself; carries no note content, only a category.
enum EditorDraftDiagnostic: Sendable {
    /// Stored formatting could not be read and was dropped; the text was kept.
    case marksDropped

    var message: String {
        switch self {
        case .marksDropped: "draft formatting could not be read and was dropped; the text was kept"
        }
    }
}

extension Logger {
    static let drafts = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.example.notesapp", category: "Drafts")
}

private enum PayloadKey: String, CodingKey { case generation, sync }

private struct EditorDraftPayload: Codable {
    let title: String
    let body: String
    let bodyMarks: [MarkSpan]
    let bodyFormulas: [FormulaElement]
    let bodyLinks: [LinkSpan]
    let bodyBlocks: [LineBlock]
    let generation: UInt64
    var sync: DraftSync?

    init(
        title: String, body: String, bodyMarks: [MarkSpan], bodyFormulas: [FormulaElement],
        bodyLinks: [LinkSpan], bodyBlocks: [LineBlock], generation: UInt64, sync: DraftSync?
    ) {
        self.title = title
        self.body = body
        self.bodyMarks = bodyMarks
        self.bodyFormulas = bodyFormulas
        self.bodyLinks = bodyLinks
        self.bodyBlocks = bodyBlocks
        self.generation = generation
        self.sync = sync
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: PayloadKey.self)
        let text = try DraftText(from: decoder)
        title = text.title
        body = text.body
        bodyMarks = text.bodyMarks
        bodyFormulas = text.bodyFormulas
        bodyLinks = text.bodyLinks
        bodyBlocks = text.bodyBlocks
        generation = try container.decode(UInt64.self, forKey: .generation)
        sync = try container.decodeIfPresent(DraftSync.self, forKey: .sync)
    }

    /// Marks are written only when there are some, so an unformatted draft keeps its earlier shape.
    func encode(to encoder: any Encoder) throws {
        let text = DraftText(
            title: title, body: body, bodyMarks: bodyMarks, bodyFormulas: bodyFormulas, bodyLinks: bodyLinks,
            bodyBlocks: bodyBlocks
        )
        try text.encode(to: encoder)
        var container = encoder.container(keyedBy: PayloadKey.self)
        try container.encode(generation, forKey: .generation)
        try container.encodeIfPresent(sync, forKey: .sync)
    }
}

/// Serializes account-container transactions across store instances in this process.
actor EditorDraftStore: EditorDraftRepository {
    private struct Record: Codable {
        let id: String
        let sealed: Data
    }

    private struct Container: Codable {
        let version: Int
        var records: [Record]
        /// Conflict drafts replaced by a saved latest version; retained and not shown.
        var history: [Record]?
    }

    private static let transactionLock = NSLock()
    private static let maximumSize = 32 * 1024 * 1024
    private let credentials: any SessionCredentialProviding
    private let root: URL
    private let keychainService: String
    private let files = FileManager.default
    private let report: @Sendable (EditorDraftDiagnostic) -> Void

    init(
        credentials: any SessionCredentialProviding, root: URL, keychainService: String,
        report: @escaping @Sendable (EditorDraftDiagnostic) -> Void = { Logger.drafts.warning("\($0.message)") }
    ) {
        self.credentials = credentials
        self.root = root
        self.keychainService = keychainService
        self.report = report
    }

    func list(for identity: SessionIdentity) async throws -> [EditorDraftEntry] {
        try await verify(identity)
        return try Self.transactionLock.withLock {
            let (container, secret) = try readContainer(subject: identity.subject)
            guard let secret else { return [] }
            return try container.records.map { record in
                EditorDraftEntry(id: record.id, draft: try open(record, subject: identity.subject, key: secret))
            }.sorted { $0.id < $1.id }
        }
    }

    func load(id: String, for identity: SessionIdentity) async throws -> EditorDraft? {
        try await verify(identity, id: id)
        return try Self.transactionLock.withLock {
            let (container, secret) = try readContainer(subject: identity.subject)
            guard let record = container.records.first(where: { $0.id == id }), let secret else { return nil }
            return try open(record, subject: identity.subject, key: secret)
        }
    }

    func persist(_ draft: EditorDraft, id: String, for identity: SessionIdentity) async throws {
        try await verify(identity, id: id)
        try Self.transactionLock.withLock {
            let subject = identity.subject
            var (container, secret) = try readContainer(subject: subject)
            if let record = container.records.first(where: { $0.id == id }), let secret,
               try open(record, subject: subject, key: secret).generation >= draft.generation {
                throw EditorDraftError.staleGeneration
            }
            let key = try secret ?? createKeyAfterPreparingDirectory(subject: subject)
            let payload = EditorDraftPayload(
                title: draft.title, body: draft.body, bodyMarks: draft.bodyMarks, bodyFormulas: draft.bodyFormulas,
                bodyLinks: draft.bodyLinks, bodyBlocks: draft.bodyBlocks, generation: draft.generation, sync: draft.sync
            )
            let record = try seal(payload, id: id, subject: subject, key: key)
            container.records.removeAll { $0.id == id }
            container.records.append(record)
            try write(container, subject: subject, key: key)
        }
    }

    func archiveConflictDraft(id: String, for identity: SessionIdentity) async throws {
        try await verify(identity, id: id)
        try Self.transactionLock.withLock {
            let subject = identity.subject
            var (container, secret) = try readContainer(subject: subject)
            guard let record = container.records.first(where: { $0.id == id }), let secret else { return }
            let draft = try open(record, subject: subject, key: secret)
            guard var sync = draft.sync, let kept = sync.kept else { return }
            sync.kept = nil
            let payload = EditorDraftPayload(
                title: draft.title, body: draft.body, bodyMarks: draft.bodyMarks, bodyFormulas: draft.bodyFormulas,
                bodyLinks: draft.bodyLinks, bodyBlocks: draft.bodyBlocks, generation: draft.generation, sync: sync
            )
            container.history = try (container.history ?? []) + [seal(kept, id: id, subject: subject, key: secret)]
            let updated = try seal(payload, id: id, subject: subject, key: secret)
            container.records.removeAll { $0.id == id }
            container.records.append(updated)
            try write(container, subject: subject, key: secret)
        }
    }

    func discard(id: String, generation: UInt64, for identity: SessionIdentity) async throws -> Bool {
        try await verify(identity, id: id)
        return try Self.transactionLock.withLock {
            let subject = identity.subject
            var (container, secret) = try readContainer(subject: subject)
            guard let record = container.records.first(where: { $0.id == id }), let secret,
                  try open(record, subject: subject, key: secret).generation == generation else { return false }
            container.records.removeAll { $0.id == id }
            try write(container, subject: subject, key: secret)
            return true
        }
    }

    private func verify(_ identity: SessionIdentity, id: String? = nil) async throws {
        guard validID(identity.subject), id.map(validID) ?? true else { throw EditorDraftError.invalidIdentity }
        do { _ = try await credentials.accessGrant(for: identity) } catch { throw EditorDraftError.sessionChanged }
    }

    private func validID(_ value: String) -> Bool {
        !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && value.utf8.count <= 1024
    }

    private func readContainer(subject: String) throws -> (Container, SymmetricKey?) {
        let url = containerURL(subject)
        guard files.fileExists(atPath: url.path) else { return (Container(version: 1, records: []), nil) }
        let data: Data
        do {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true,
                  let size = values.fileSize, size > 0, size <= Self.maximumSize else {
                throw EditorDraftError.corrupted
            }
            data = try Data(contentsOf: url)
            guard data.count <= Self.maximumSize else { throw EditorDraftError.corrupted }
        } catch let error as EditorDraftError {
            throw error
        } catch { throw EditorDraftError.storageFailure }
        let secret = try key(for: subject, create: false)
        do {
            let box = try AES.GCM.SealedBox(combined: data)
            let plaintext = try AES.GCM.open(
                box, using: secret, authenticating: associatedData(subject, "container-v1")
            )
            let container = try JSONDecoder().decode(Container.self, from: plaintext)
            guard container.version == 1, container.records.count <= 10_000,
                  (container.records + (container.history ?? [])).allSatisfy({ validID($0.id) }),
                  Set(container.records.map(\.id)).count == container.records.count else {
                throw EditorDraftError.corrupted
            }
            return (container, secret)
        } catch { throw EditorDraftError.corrupted }
    }

    private func open(_ record: Record, subject: String, key: SymmetricKey) throws -> EditorDraft {
        do {
            let box = try AES.GCM.SealedBox(combined: record.sealed)
            let plaintext = try AES.GCM.open(box, using: key, authenticating: associatedData(subject, record.id))
            let diagnostics = DraftMarksDiagnostics()
            let decoder = JSONDecoder()
            decoder.userInfo[.draftMarksDiagnostics] = diagnostics
            let payload = try decoder.decode(EditorDraftPayload.self, from: plaintext)
            // One content-free report per record, however many of its marks were unreadable.
            if diagnostics.dropped > 0 { report(.marksDropped) }
            return EditorDraft(
                title: payload.title, body: payload.body, generation: payload.generation, sync: payload.sync,
                bodyMarks: payload.bodyMarks, bodyFormulas: payload.bodyFormulas,
                bodyLinks: payload.bodyLinks, bodyBlocks: payload.bodyBlocks
            )
        } catch { throw EditorDraftError.corrupted }
    }

    private func seal(_ value: some Encodable, id: String, subject: String, key: SymmetricKey) throws -> Record {
        do {
            let sealed = try AES.GCM.seal(JSONEncoder().encode(value), using: key,
                                          authenticating: associatedData(subject, id))
            guard let combined = sealed.combined else { throw EditorDraftError.storageFailure }
            return Record(id: id, sealed: combined)
        } catch { throw EditorDraftError.storageFailure }
    }

    private func write(_ container: Container, subject: String, key: SymmetricKey) throws {
        do {
            let plaintext = try JSONEncoder().encode(container)
            let sealed = try AES.GCM.seal(
                plaintext, using: key, authenticating: associatedData(subject, "container-v1")
            )
            guard let data = sealed.combined, data.count <= Self.maximumSize, container.records.count <= 10_000 else {
                throw EditorDraftError.storageFailure
            }
            try data.write(to: containerURL(subject), options: [.atomic, .completeFileProtection])
        } catch let error as EditorDraftError {
            throw error
        } catch { throw EditorDraftError.storageFailure }
    }

    private func createKeyAfterPreparingDirectory(subject: String) throws -> SymmetricKey {
        do {
            let directory = accountDirectory(subject)
            try files.createDirectory(at: directory, withIntermediateDirectories: true,
                                      attributes: [.protectionKey: FileProtectionType.complete])
            var excluded = directory
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try excluded.setResourceValues(values)
        } catch { throw EditorDraftError.storageFailure }
        return try key(for: subject, create: true)
    }

    private func key(for subject: String, create: Bool) throws -> SymmetricKey {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: keychainService,
                                    kSecAttrAccount as String: digest(subject)]
        var lookup = query
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data, data.count == 32 {
            return SymmetricKey(data: data)
        }
        guard status == errSecItemNotFound, create else { throw EditorDraftError.keyUnavailable }
        guard (try? files.contentsOfDirectory(atPath: accountDirectory(subject).path).isEmpty) == true else {
            throw EditorDraftError.keyUnavailable
        }
        let secret = SymmetricKey(size: .bits256)
        var attributes = query
        attributes[kSecValueData as String] = secret.withUnsafeBytes { Data($0) }
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess else {
            throw EditorDraftError.keyUnavailable
        }
        return secret
    }

    private func digest(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func accountDirectory(_ subject: String) -> URL {
        root.appendingPathComponent(digest(subject), isDirectory: true)
    }

    private func containerURL(_ subject: String) -> URL {
        accountDirectory(subject).appendingPathComponent("drafts.container", isDirectory: false)
    }

    private func associatedData(_ subject: String, _ id: String) -> Data {
        Data("\(subject.utf8.count):\(subject)\(id.utf8.count):\(id)".utf8)
    }
}
