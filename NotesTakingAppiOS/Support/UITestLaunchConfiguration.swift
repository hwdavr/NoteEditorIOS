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
    static let keepAnimationsArgument = "-UITestKeepAnimations"
    static let keepThemeArgument = "-UITestKeepTheme"

    /// The argument that follows `name`.
    static func value(after name: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    /// UI tests run without animations to save time, unless the test observes motion.
    static func disablesAnimations(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        arguments.contains(uiTestingArgument) && !arguments.contains(keepAnimationsArgument)
    }

    /// A UI test starts with no saved theme, unless it observes that a choice was kept.
    static func resetsTheme(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        arguments.contains(uiTestingArgument) && !arguments.contains(keepThemeArgument)
    }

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

/// UI-test-only decorator: reads and discards use the real store; selected writes fail at the repository boundary.
actor UITestWriteRejectingDraftStore: EditorDraftRepository {
    private let base: any EditorDraftRepository
    private var failuresRemaining: Int?

    init(base: any EditorDraftRepository, failuresRemaining: Int?) {
        self.base = base
        self.failuresRemaining = failuresRemaining
    }

    func list(for identity: SessionIdentity) async throws -> [EditorDraftEntry] {
        try await base.list(for: identity)
    }

    func load(id: String, for identity: SessionIdentity) async throws -> EditorDraft? {
        try await base.load(id: id, for: identity)
    }

    func persist(_ draft: EditorDraft, id: String, for identity: SessionIdentity) async throws {
        if let remaining = failuresRemaining {
            if remaining > 0 {
                failuresRemaining = remaining - 1
                throw EditorDraftError.storageFailure
            }
        } else {
            throw EditorDraftError.storageFailure
        }
        try await base.persist(draft, id: id, for: identity)
    }

    func discard(id: String, generation: UInt64, for identity: SessionIdentity) async throws -> Bool {
        try await base.discard(id: id, generation: generation, for: identity)
    }

    func archiveConflictDraft(id: String, for identity: SessionIdentity) async throws {
        try await base.archiveConflictDraft(id: id, for: identity)
    }
}

extension UITestLaunchConfiguration {
    /// `-UITestDraftWriteFailure always|once` injects storage failure only in UI-test launches.
    static func draftStore(base: any EditorDraftRepository, arguments: [String]) -> any EditorDraftRepository {
        guard arguments.contains(uiTestingArgument),
              let index = arguments.firstIndex(of: "-UITestDraftWriteFailure"),
              arguments.indices.contains(index + 1) else { return base }
        switch arguments[index + 1] {
        case "always": return UITestWriteRejectingDraftStore(base: base, failuresRemaining: nil)
        case "once": return UITestWriteRejectingDraftStore(base: base, failuresRemaining: 1)
        default: return base
        }
    }
}
