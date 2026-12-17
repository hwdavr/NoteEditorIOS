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

/// Encodes a `nil` value as an explicit `null` instead of leaving the key out.
@propertyWrapper
struct ExplicitNull: Encodable, Sendable {
    var wrappedValue: String?

    init(wrappedValue: String?) {
        self.wrappedValue = wrappedValue
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(wrappedValue)
    }
}

/// Body of `PATCH /v1/notes/{itemID}`: title and content are written together.
struct SaveNoteRequestDTO: Encodable, Sendable {
    let name: String
    let content: String
    let deviceId: String
    let expectedVersion: Int64
}

/// Body of `POST /v1/notes`; the client's `id` makes a repeated create safe.
struct CreateNoteRequestDTO: Encodable, Sendable {
    let id: String
    @ExplicitNull var parentId: String?
    let name: String
    let content: String
    let sortKey: String
    let deviceId: String
}

enum NoteWriteResponse: Sendable {
    case item(NoteItemDTO)
    /// HTTP 409: the stored note differs; nothing was written.
    case conflict
    /// HTTP 401: the access token was refused.
    case unauthorized
}

/// Body of `POST /v1/folders`. `parentId` is sent as an explicit `null` at the top level.
struct CreateFolderRequestDTO: Encodable, Sendable {
    @ExplicitNull var parentId: String?
    let name: String
    let sortKey: String
    let deviceId: String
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
    @ExplicitNull var parentId: String?
    let deviceId: String
    let lastSyncedVersion: Int64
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
            guard let result = bounded(responseBody)
                .flatMap({ try? JSONDecoder().decode(MutationResultDTO.self, from: $0) }) else {
                throw rejectedBody()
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

    /// `POST /v1/folders`; any 2xx answer is a created folder.
    func createFolder(accessToken: String, request body: CreateFolderRequestDTO) async throws -> CreateItemResponse {
        let request = try makeRequest(path: "/v1/folders", method: "POST", accessToken: accessToken)
        let (_, http) = try await performJSON(request, body: body)
        if (200...299).contains(http.statusCode) { return .created }
        guard case .unauthorized = try refusedWrite(http.statusCode) else {
            throw NotesServiceError.unexpectedStatus(http.statusCode)
        }
        return .unauthorized
    }

    /// `POST /v1/notes`: `201` created, `200` already created by the same request.
    func createNote(accessToken: String, request body: CreateNoteRequestDTO) async throws -> NoteWriteResponse {
        let request = try makeRequest(path: "/v1/notes", method: "POST", accessToken: accessToken)
        let (responseBody, http) = try await performJSON(request, body: body)
        switch http.statusCode {
        case 200, 201:
            let created = bounded(responseBody).flatMap { try? JSONDecoder().decode(NoteItemDTO.self, from: $0) }
            guard let created else { throw rejectedBody() }
            return .item(created)
        default:
            return try refusedWrite(http.statusCode)
        }
    }

    /// `PATCH /v1/notes/{itemID}`; counts only when the server answers `merged`.
    func saveNote(accessToken: String, itemID: String, request body: SaveNoteRequestDTO) async throws
        -> NoteWriteResponse {
        let request = try makeRequest(path: "/v1/notes/\(itemID)", method: "PATCH", accessToken: accessToken)
        let (responseBody, http) = try await performJSON(request, body: body)
        switch http.statusCode {
        case 200:
            let saved = bounded(responseBody)
                .flatMap { try? JSONDecoder().decode(MutationResultDTO.self, from: $0) }
            guard saved?.status == "merged", let item = saved?.item else { throw rejectedBody() }
            return .item(item)
        default:
            return try refusedWrite(http.statusCode)
        }
    }

    private func bounded(_ body: Data) -> Data? {
        body.count <= Self.maxResponseBytes ? body : nil
    }

    private func rejectedBody() -> NotesServiceError {
        Logger.network.error("item write response rejected: malformed body")
        return .malformedBody
    }

    private func refusedWrite(_ status: Int) throws -> NoteWriteResponse {
        switch status {
        case 401: return .unauthorized
        case 409: return .conflict
        default:
            Logger.network.notice("note write failed: status \(status)")
            throw NotesServiceError.unexpectedStatus(status)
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
