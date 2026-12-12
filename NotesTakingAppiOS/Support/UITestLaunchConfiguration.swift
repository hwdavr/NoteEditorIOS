import Foundation

/// Base URL of the Notes service the app talks to.
struct NotesAPIConfiguration: Equatable, Sendable {
    let baseURL: URL

    /// Unreachable loopback endpoint: invalid UI-test configuration lands here and never on a live service.
    static let uiTestFailure: NotesAPIConfiguration = {
        var components = URLComponents()
        components.scheme = "http"
        components.host = "127.0.0.1"
        components.port = 1
        return NotesAPIConfiguration(baseURL: components.url ?? URL(fileURLWithPath: "/"))
    }()

    /// HTTPS-only production endpoint from the bundle. `nil` when the host is absent, a placeholder or malformed.
    static func production(from info: [String: Any]) -> NotesAPIConfiguration? {
        guard let host = (info["NOTES_API_HOST"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !host.isEmpty, !host.hasPrefix("$("), !host.hasPrefix("YOUR_"),
              host.range(of: "^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$", options: .regularExpression) != nil
        else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        return components.url.map(NotesAPIConfiguration.init)
    }
}

/// Launch-argument composition input for XCUITest. Active only when `-UITesting` is passed; it then accepts
/// nothing but an `http` loopback endpoint (`-UITestAPIBaseURL http://127.0.0.1:<port>`) and fails closed to an
/// unreachable loopback endpoint on any other input. It never falls back to the production service.
enum UITestLaunchConfiguration {
    static let uiTestingArgument = "-UITesting"
    static let apiBaseURLArgument = "-UITestAPIBaseURL"

    static var isUITesting: Bool {
        ProcessInfo.processInfo.arguments.contains(uiTestingArgument)
    }

    /// `nil` when the app was not launched for UI testing.
    static func apiConfiguration(
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> NotesAPIConfiguration? {
        guard arguments.contains(uiTestingArgument) else { return nil }
        guard let index = arguments.firstIndex(of: apiBaseURLArgument),
              arguments.indices.contains(index + 1),
              let url = URL(string: arguments[index + 1]),
              url.scheme == "http",
              let host = url.host,
              host == "127.0.0.1" || host == "::1",
              let port = url.port, (1...65_535).contains(port),
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.path.isEmpty || url.path == "/" else {
            return .uiTestFailure
        }
        return NotesAPIConfiguration(baseURL: url)
    }
}
