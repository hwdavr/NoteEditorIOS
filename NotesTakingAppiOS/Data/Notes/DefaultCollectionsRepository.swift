import Foundation

/// Reads every item including archived ones once per load, so the three collections always agree.
struct DefaultCollectionsRepository: CollectionsRepository {
    let service: NotesService
    let credentials: SessionCredentialProviding
    var deviceIDs = DeviceIdentifierStore()

    func loadCollections(for identity: SessionIdentity) async throws -> NoteCollections {
        let items = try await authorized(for: identity) { (token: String) async throws -> [NoteItemDTO]? in
            guard case .items(let items) = try await service.listAllItems(accessToken: token) else { return nil }
            return items
        }
        return Self.map(items)
    }

    func createItem(
        isFolder: Bool,
        parentId: String?,
        name: String,
        sortKey: String,
        for identity: SessionIdentity
    ) async throws {
        let body = CreateItemRequestDTO(
            parentId: parentId,
            name: name,
            content: isFolder ? nil : "",
            sortKey: sortKey,
            deviceId: deviceIDs.deviceID()
        )
        _ = try await authorized(for: identity) { (token: String) async throws -> Bool? in
            guard case .created = try await service.createItem(accessToken: token, isFolder: isFolder, request: body)
            else { return nil }
            return true
        }
    }

    /// One authorized call: a rejected token is renewed and the call replayed at most once. `nil` means rejected.
    /// An answer from a session that ended or changed while the request ran is discarded.
    private func authorized<Result>(
        for identity: SessionIdentity,
        _ call: (String) async throws -> Result?
    ) async throws -> Result {
        var grant = try await grant { try await credentials.accessGrant(for: identity) }
        var replayed = false
        while true {
            let answer: Result?
            do {
                answer = try await call(grant.accessToken)
            } catch {
                throw NoteTitleError.unavailable
            }
            if let answer {
                _ = try await self.grant { try await credentials.accessGrant(for: identity) }
                return answer
            }
            if replayed {
                await credentials.invalidate(grant)
                throw NoteTitleError.sessionEnded
            }
            replayed = true
            grant = try await self.grant { try await credentials.renewAfterRejection(of: grant) }
        }
    }

    private func grant(_ operation: () async throws -> AccessGrant) async throws -> AccessGrant {
        do {
            return try await operation()
        } catch CredentialError.sessionChanged {
            throw NoteTitleError.sessionChanged
        } catch CredentialError.sessionEnded {
            throw NoteTitleError.sessionEnded
        } catch {
            throw NoteTitleError.unavailable
        }
    }

    /// Items without a stable identifier or a known type are dropped, as are repeated identifiers.
    static func map(_ items: [NoteItemDTO]) -> NoteCollections {
        let formatter = ISO8601DateFormatter()
        let fractionalFormatter = ISO8601DateFormatter()
        fractionalFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var seen = Set<String>()
        var entries: [Entry] = []
        for dto in items {
            guard let id = trimmed(dto.id), let kind = kind(of: dto), seen.insert(id).inserted else { continue }
            let updatedAt = dto.updatedAt.flatMap { fractionalFormatter.date(from: $0) ?? formatter.date(from: $0) }
            let item = CollectionItem(id: id, kind: kind, name: trimmed(dto.name))
            entries.append(Entry(item: item, dto: dto, updatedAt: updatedAt ?? .distantPast))
        }
        entries.sort { left, right in
            if left.updatedAt == right.updatedAt { return left.item.id < right.item.id }
            return left.updatedAt > right.updatedAt
        }
        let active = entries.filter { $0.dto.deletedAt == nil }
        return NoteCollections(
            allNotes: active.filter { $0.dto.type == "note" }.map(\.item),
            favorites: active.filter { $0.dto.isFavorite == true }.map(\.item),
            archive: entries.filter { $0.dto.deletedAt != nil }.map(\.item),
            tree: tree(of: active.filter { $0.dto.isShared != true }),
            shared: tree(of: active.filter { $0.dto.isShared == true })
        )
    }

    /// The active items of one set (owned, or shared with the account); an item whose parent is missing from the set
    /// or archived is listed at the top level. Siblings are ordered by `sortKey`, then identifier.
    private static func tree(of entries: [Entry]) -> [TreeItem] {
        let ids = Set(entries.map(\.item.id))
        let items = entries.map { entry -> TreeItem in
            let parent = trimmed(entry.dto.parentId).flatMap { ids.contains($0) ? $0 : nil }
            return TreeItem(
                id: entry.item.id,
                isFolder: entry.dto.type == "folder",
                name: entry.item.name,
                parentId: parent,
                sortKey: entry.dto.sortKey ?? "",
                version: entry.dto.version,
                isFavorite: entry.dto.isFavorite == true,
                description: entry.dto.type == "folder" ? entry.dto.content ?? "" : "",
                body: preview(of: entry.item),
                editable: entry.dto.isShared != true || entry.dto.accessRole == NoteItemDTO.fullAccessRole
            )
        }
        return items.sorted { left, right in
            left.sortKey == right.sortKey ? left.id < right.id : left.sortKey < right.sortKey
        }
    }

    private static func preview(of item: CollectionItem) -> String {
        if case .note(let preview) = item.kind { return preview ?? "" }
        return ""
    }

    private struct Entry {
        let item: CollectionItem
        let dto: NoteItemDTO
        let updatedAt: Date
    }

    private static func kind(of dto: NoteItemDTO) -> CollectionItem.Kind? {
        switch dto.type {
        case "note": .note(preview: trimmed(HomePreviewContentMapper.toPreviewText(dto.content)))
        case "folder": .folder
        default: nil
        }
    }

    private static func trimmed(_ value: String?) -> String? {
        let result = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return result.isEmpty ? nil : result
    }
}
