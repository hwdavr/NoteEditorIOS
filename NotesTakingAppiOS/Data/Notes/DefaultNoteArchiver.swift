import Foundation

/// Sends Archive as `DELETE /v1/items/{itemID}` with the session's token. The note is archived only when the server
/// answers `merged`; a `conflict`, an HTTP error or a missing response leaves it unchanged on this device.
struct DefaultNoteArchiver: NoteArchiving {
    let service: NotesService
    let credentials: SessionCredentialProviding
    let deviceIDs: DeviceIdentifierStore

    func archive(_ note: NoteTitle, for identity: SessionIdentity) async throws -> NoteArchiveOutcome {
        guard note.editable, let version = note.version else { return .failed }
        var grant = try await grant { try await credentials.accessGrant(for: identity) }
        var replayed = false
        while true {
            let body = DeleteItemRequestDTO(deviceId: deviceIDs.deviceID(), lastSyncedVersion: version)
            let response: ArchiveResponse
            do {
                response = try await service.archiveItem(accessToken: grant.accessToken, itemID: note.id, request: body)
            } catch {
                return .failed
            }
            switch response {
            case .result(let result):
                // A sign-out or newer sign-in during the request makes this answer stale.
                _ = try await self.grant { try await credentials.accessGrant(for: identity) }
                guard result.status == "merged" else { return .failed }
                return .archived(noteID: note.id)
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
}
