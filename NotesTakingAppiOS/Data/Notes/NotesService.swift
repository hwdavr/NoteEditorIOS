import Foundation
import os

extension Logger {
    /// Notes transport events. Only status categories are logged: never tokens, URLs with data or note content.
    static let network = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.example.notesapp", category: "Network")
}

/// Wire shape of one `Item` from `GET /v1/items`. Every field is optional so a malformed item is dropped by the
/// mapper instead of failing the whole list. It never leaves the data layer.
struct NoteItemDTO: Decodable, Sendable {
    let id: String?
    let type: String?
    let name: String?
    var content: String?
    let parentId: String?
    let updatedAt: String?
    let deletedAt: String?
    static let fullAccessRole = "full_access"

    /// `full_access` marks an editable note; any other or missing role is read-only (fail closed).
    var accessRole: String?
    /// Item version this device last synced; Archive sends it back as `lastSyncedVersion`.
    var version: Int64?
    var isFavorite: Bool?
    /// Fractional-index position among the siblings; the Folders tree orders by it.
    var sortKey: String?
    /// `true` for an item shared with this account; the My Notes tree lists owned items only.
    var isShared: Bool?
}

/// Body of `POST /v1/folders` and `POST /v1/notes`. `parentId` is sent as an explicit `null` at the top level;
/// `content` is sent for notes only.
struct CreateItemRequestDTO: Encodable, Sendable {
    let parentId: String?
    let name: String
    let content: String?
    let sortKey: String
    let deviceId: String

    enum CodingKeys: String, CodingKey { case parentId, name, content, sortKey, deviceId }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(parentId, forKey: .parentId)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(content, forKey: .content)
        try container.encode(sortKey, forKey: .sortKey)
        try container.encode(deviceId, forKey: .deviceId)
    }
}

enum CreateItemResponse: Sendable {
    case created
    /// HTTP 401: the access token was refused.
    case unauthorized
}

/// Body of `DELETE /v1/items/{itemID}`: the device and the item version this device last synced.
struct DeleteItemRequestDTO: Encodable, Sendable {
    let deviceId: String
    let lastSyncedVersion: Int64
}

struct FavoriteItemRequestDTO: Encodable, Sendable {
    let isFavorite: Bool
    let deviceId: String
    let lastSyncedVersion: Int64
}

struct RenameItemRequestDTO: Encodable, Sendable {
    let name: String
    let deviceId: String
    let lastSyncedVersion: Int64
}

struct UpdateItemContentRequestDTO: Encodable, Sendable {
    let content: String
    let deviceId: String
    let lastSyncedVersion: Int64
}

/// Body of `PATCH /v1/items/{itemID}/move`; a move to the top level sends an explicit `null` parent.
struct MoveItemRequestDTO: Encodable, Sendable {
    let parentId: String?
    let deviceId: String
    let lastSyncedVersion: Int64

    enum CodingKeys: String, CodingKey { case parentId, deviceId, lastSyncedVersion }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(parentId, forKey: .parentId)
        try container.encode(deviceId, forKey: .deviceId)
        try container.encode(lastSyncedVersion, forKey: .lastSyncedVersion)
    }
}

/// Answer to an item change. It is applied only when `status` is `merged`.
struct MutationResultDTO: Decodable, Sendable {
    let status: String?
    let item: NoteItemDTO?
}

enum MutationResponse: Sendable {
    case result(MutationResultDTO)
    /// HTTP 401: the access token was refused.
    case unauthorized
}

enum NotesListResponse: Sendable {
    case items([NoteItemDTO])
    /// HTTP 401: the access token was refused.
    case unauthorized
}

enum NotesServiceError: Error, Equatable, Sendable {
    /// No valid Notes endpoint is configured.
    case notConfigured
    /// Connectivity, timeout or a non-HTTP answer.
    case transport
    /// Any HTTP status other than 200 and 401, including 429 and 5xx.
    case unexpectedStatus(Int)
    /// The 200 body was oversized or not the contracted array.
    case malformedBody
}

/// `GET /v1/items` with a bearer token, per `sharedContracts/openapi.yaml`.
struct NotesService: Sendable {
    static let maxResponseBytes = 4 * 1_024 * 1_024

    let configuration: NotesAPIConfiguration?
    let session: URLSession

    init(configuration: NotesAPIConfiguration?, session: URLSession = NotesService.makeSession()) {
        self.configuration = configuration
        self.session = session
    }

    /// Ephemeral session: nothing is cached or persisted, and no cookies are sent.
    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 40
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }

    func listNotes(accessToken: String) async throws -> NotesListResponse {
        try await list(accessToken: accessToken, query: nil)
    }

    /// Every item including archived ones (`deletedAt` set), for the Folders collections.
    func listAllItems(accessToken: String) async throws -> NotesListResponse {
        try await list(accessToken: accessToken, query: [URLQueryItem(name: "includeDeleted", value: "true")])
    }

    private func list(accessToken: String, query: [URLQueryItem]?) async throws -> NotesListResponse {
        let request = try makeRequest(path: "/v1/items", method: "GET", accessToken: accessToken, query: query)
        let data = try await perform(request)
        guard let http = data.response as? HTTPURLResponse else { throw NotesServiceError.transport }
        switch http.statusCode {
        case 200:
            guard data.body.count <= Self.maxResponseBytes,
                  let items = try? JSONDecoder().decode([NoteItemDTO].self, from: data.body) else {
                Logger.network.error("notes response rejected: malformed body")
                throw NotesServiceError.malformedBody
            }
            return .items(items)
        case 401:
            Logger.network.notice("notes request unauthorized")
            return .unauthorized
        default:
            Logger.network.notice("notes request failed: status \(http.statusCode)")
            throw NotesServiceError.unexpectedStatus(http.statusCode)
        }
    }

    /// The one endpoint of `change` on an item: favorite, rename, content and move are `PATCH`; Archive is `DELETE`.
    func changeItem(
        accessToken: String,
        itemID: String,
        change: ItemChange,
        deviceID: String,
        version: Int64
    ) async throws -> MutationResponse {
        let suffix: String
        let body: any Encodable
        var method = "PATCH"
        switch change {
        case .favorite(let isFavorite):
            suffix = "/favorite"
            body = FavoriteItemRequestDTO(isFavorite: isFavorite, deviceId: deviceID, lastSyncedVersion: version)
        case .rename(let name):
            suffix = "/rename"
            body = RenameItemRequestDTO(name: name, deviceId: deviceID, lastSyncedVersion: version)
        case .description(let content):
            suffix = "/content"
            body = UpdateItemContentRequestDTO(content: content, deviceId: deviceID, lastSyncedVersion: version)
        case .move(let parentId):
            suffix = "/move"
            body = MoveItemRequestDTO(parentId: parentId, deviceId: deviceID, lastSyncedVersion: version)
        case .archive:
            suffix = ""
            method = "DELETE"
            body = DeleteItemRequestDTO(deviceId: deviceID, lastSyncedVersion: version)
        }
        let request = try makeRequest(path: "/v1/items/\(itemID)\(suffix)", method: method, accessToken: accessToken)
        let (responseBody, http) = try await performJSON(request, body: body)
        switch http.statusCode {
        case 200:
            guard responseBody.count <= Self.maxResponseBytes,
                  let result = try? JSONDecoder().decode(MutationResultDTO.self, from: responseBody) else {
                Logger.network.error("item change response rejected: malformed body")
                throw NotesServiceError.malformedBody
            }
            return .result(result)
        case 401:
            Logger.network.notice("item change unauthorized")
            return .unauthorized
        default:
            Logger.network.notice("item change failed: status \(http.statusCode)")
            throw NotesServiceError.unexpectedStatus(http.statusCode)
        }
    }

    /// `POST /v1/folders` or `POST /v1/notes`; any 2xx answer is a created item.
    func createItem(
        accessToken: String,
        isFolder: Bool,
        request body: CreateItemRequestDTO
    ) async throws -> CreateItemResponse {
        let request = try makeRequest(
            path: isFolder ? "/v1/folders" : "/v1/notes",
            method: "POST",
            accessToken: accessToken
        )
        let (_, http) = try await performJSON(request, body: body)
        switch http.statusCode {
        case 200...299:
            return .created
        case 401:
            Logger.network.notice("create request unauthorized")
            return .unauthorized
        default:
            Logger.network.notice("create request failed: status \(http.statusCode)")
            throw NotesServiceError.unexpectedStatus(http.statusCode)
        }
    }

    private func performJSON(_ request: URLRequest, body: any Encodable) async throws -> (Data, HTTPURLResponse) {
        var request = request
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let data = try await perform(request)
        guard let response = data.response as? HTTPURLResponse else { throw NotesServiceError.transport }
        return (data.body, response)
    }

    private func makeRequest(
        path: String,
        method: String,
        accessToken: String,
        query: [URLQueryItem]? = nil
    ) throws -> URLRequest {
        guard let configuration,
              var components = URLComponents(url: configuration.baseURL, resolvingAgainstBaseURL: false) else {
            Logger.network.error("notes request blocked: endpoint is not configured")
            throw NotesServiceError.notConfigured
        }
        components.path = path
        components.queryItems = query
        guard let url = components.url else { throw NotesServiceError.notConfigured }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func perform(_ request: URLRequest) async throws -> (body: Data, response: URLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            return (data, response)
        } catch {
            Logger.network.notice("notes request failed: transport error")
            throw NotesServiceError.transport
        }
    }
}
