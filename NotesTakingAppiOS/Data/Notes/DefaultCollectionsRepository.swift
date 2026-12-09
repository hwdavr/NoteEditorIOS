import Foundation

/// Reads every item including archived ones once per load, so the three collections always agree.
struct DefaultCollectionsRepository: CollectionsRepository {
    let service: NotesService
    let credentials: SessionCredentialProviding

    func loadCollections(for identity: SessionIdentity) async throws -> NoteCollections {
        var grant = try await grant { try await credentials.accessGrant(for: identity) }
        var replayed = false
        while true {
            let response: NotesListResponse
            do {
                response = try await service.listAllItems(accessToken: grant.accessToken)
            } catch {
                throw NoteTitleError.unavailable
            }
            switch response {
            case .items(let items):
                // A sign-out or newer sign-in during the request makes this result stale.
                _ = try await self.grant { try await credentials.accessGrant(for: identity) }
                return Self.map(items)
            case .unauthorized:
                if replayed {
                    await credentials.invalidate(grant)
                    throw NoteTitleError.sessionEnded
                }
                replayed = true
                grant = try await self.grant { try await credentials.renewAfterRejection(of: grant) }
            }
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
            archive: entries.filter { $0.dto.deletedAt != nil }.map(\.item)
        )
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
