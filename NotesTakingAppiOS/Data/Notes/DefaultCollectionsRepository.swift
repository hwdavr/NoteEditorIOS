import Foundation

/// Reads every item including archived ones once per load, so the three collections always agree.
struct DefaultCollectionsRepository: CollectionsRepository {
    let service: NotesService
    let credentials: SessionCredentialProviding
    var deviceIDs = DeviceIdentifierStore()

    func loadCollections(for identity: SessionIdentity) async throws -> NoteCollections {
        let items = try await credentials.authorized(for: identity) { (token: String) async throws -> [NoteItemDTO]? in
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
        guard isFolder else {
            try await createNote(
                id: UUID().uuidString, parentId: parentId, name: name, sortKey: sortKey, for: identity
            )
            return
        }
        let body = CreateFolderRequestDTO(
            parentId: parentId, name: name, sortKey: sortKey, deviceId: deviceIDs.deviceID()
        )
        _ = try await credentials.authorized(for: identity) { (token: String) async throws -> Bool? in
            guard case .created = try await service.createFolder(accessToken: token, request: body)
            else { return nil }
            return true
        }
    }

    func createNote(
        id: String,
        parentId: String?,
        name: String,
        sortKey: String,
        for identity: SessionIdentity
    ) async throws {
        let body = CreateNoteRequestDTO(
            id: id, parentId: parentId, name: name, content: "", sortKey: sortKey, deviceId: deviceIDs.deviceID()
        )
        _ = try await credentials.authorized(for: identity) { (token: String) async throws -> Bool? in
            switch try await service.createNote(accessToken: token, request: body) {
            case .item: return true
            case .conflict: throw NotesServiceError.unexpectedStatus(409)
            case .unauthorized: return nil
            }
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
