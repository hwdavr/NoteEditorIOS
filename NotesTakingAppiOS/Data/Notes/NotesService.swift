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
    var content: String? = nil
    let parentId: String?
    let updatedAt: String?
    let deletedAt: String?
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
        guard let configuration,
              var components = URLComponents(url: configuration.baseURL, resolvingAgainstBaseURL: false) else {
            Logger.network.error("notes request blocked: endpoint is not configured")
            throw NotesServiceError.notConfigured
        }
        components.path = "/v1/items"
        components.queryItems = nil
        guard let url = components.url else { throw NotesServiceError.notConfigured }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            Logger.network.notice("notes request failed: transport error")
            throw NotesServiceError.transport
        }
        guard let http = response as? HTTPURLResponse else { throw NotesServiceError.transport }
        switch http.statusCode {
        case 200:
            guard data.count <= Self.maxResponseBytes,
                  let items = try? JSONDecoder().decode([NoteItemDTO].self, from: data) else {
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
}
