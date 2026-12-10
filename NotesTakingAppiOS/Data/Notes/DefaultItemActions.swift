import Foundation

/// Sends item changes with the session's token. The change counts only when the server answers `merged`.
struct DefaultItemActions: ItemChanging {
    let service: NotesService
    let credentials: SessionCredentialProviding
    let deviceIDs: DeviceIdentifierStore

    func apply(
        _ change: ItemChange,
        itemID: String,
        version: Int64,
        for identity: SessionIdentity
    ) async throws -> Bool {
        var grant = try await grant { try await credentials.accessGrant(for: identity) }
        var replayed = false
        while true {
            let response: MutationResponse
            do {
                response = try await service.changeItem(
                    accessToken: grant.accessToken,
                    itemID: itemID,
                    change: change,
                    deviceID: deviceIDs.deviceID(),
                    version: version
                )
            } catch {
                return false
            }
            switch response {
            case .result(let result):
                // A sign-out or newer sign-in during the request makes this answer stale.
                _ = try await self.grant { try await credentials.accessGrant(for: identity) }
                return result.status == "merged"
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
