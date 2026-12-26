import XCTest

/// A prerequisite this environment does not provide. A test that reaches it fails with this reason. It is never
/// skipped and never reported as passing.
struct UITestBlocked: Error, CustomStringConvertible {
    let reason: String

    var description: String { "BLOCKED: \(reason). Not skipped, not passing." }
}

/// Builds the `-UITesting` launch arguments that compose the app's fake Auth0 gateway and session store. Values are
/// read from `sharedContracts/test-scenarios`; the app target holds no fixture data.
enum UITestAuth {
    /// Fixture account JSON (subject, tokens, profile) for the named `auth0-token-grants.json` case.
    static func grantJSON(
        _ grantCase: String,
        subjectSuffix: String? = nil,
        file: StaticString = #filePath
    ) throws -> String {
        let grant = try SharedScenario.load("auth0-token-grants.json", file: file).caseNamed(grantCase)
        let tokens = grant["tokens"] as? [String: Any] ?? [:]
        let profile = grant["profile"] as? [String: Any] ?? [:]
        let fixtureSubject = grant["subject"] as? String ?? ""
        let subject = subjectSuffix.map { "\(fixtureSubject):ui-test:\($0)" } ?? fixtureSubject
        var stub: [String: Any] = ["subject": subject]
        stub["accessToken"] = tokens["accessToken"]
        stub["refreshToken"] = tokens["refreshToken"]
        stub["idToken"] = tokens["idToken"]
        stub["name"] = profile["name"]
        stub["email"] = profile["email"]
        let data = try JSONSerialization.data(withJSONObject: stub.filter { !($0.value is NSNull) })
        return try XCTUnwrap(String(bytes: data, encoding: .utf8))
    }

    /// Arguments that reset the stored session and seed the account of `grantCase` before the app resolves it.
    static func seededSession(
        _ grantCase: String,
        subjectSuffix: String? = nil,
        file: StaticString = #filePath
    ) throws -> [String] {
        let json = try grantJSON(grantCase, subjectSuffix: subjectSuffix, file: file)
        return ["-UITestResetSession", "-UITestInitialSession", json]
    }

    static let freshSession = ["-UITestResetSession"]

    /// Arguments that make the fake gateway behave as the `auth0-authorization.json` case `authorizationCase`.
    static func hostedLogin(_ authorizationCase: String, file: StaticString = #filePath) throws -> [String] {
        let hosted = try SharedScenario.load("auth0-authorization.json", file: file).caseNamed(authorizationCase)
        guard let result = hosted["hostedResult"] as? String else {
            throw SharedScenarioError.malformed("auth0-authorization.json#\(authorizationCase)")
        }
        var arguments = ["-UITestHostedLogin", result]
        if let grantCase = hosted["grant"] as? String {
            arguments += ["-UITestHostedGrant", try grantJSON(grantCase, file: file)]
        }
        if let failure = hosted["storageFailure"] as? String {
            arguments += ["-UITestStorageFailure", failure]
        }
        return arguments
    }

    /// Arguments that make the fake gateway behave as the `auth0-logout.json` case `logoutCase`.
    static func hostedLogout(_ logoutCase: String, file: StaticString = #filePath) throws -> [String] {
        let hosted = try SharedScenario.load("auth0-logout.json", file: file).caseNamed(logoutCase)
        guard let result = hosted["hostedLogout"] as? String else {
            throw SharedScenarioError.malformed("auth0-logout.json#\(logoutCase)")
        }
        return ["-UITestHostedLogout", result]
    }
}

enum UITestPreconditions {
    /// Launches the shipping app with a stored session for `grant` (the app's own Keychain store, written before the
    /// session is resolved) plus any scripted gateway behavior in `extra`. A launch that shows onboarding is BLOCKED.
    static func requireSignedInTabs(
        _ app: XCUIApplication,
        grant: String = "authorizationCodeGrant",
        subjectSuffix: String? = nil,
        extra: [String] = [],
        file: StaticString = #filePath
    ) throws {
        app.launchArguments += try UITestAuth.seededSession(grant, subjectSuffix: subjectSuffix, file: file) + extra
        app.launch()
        guard app.buttons["sample_tab_home"].appears(within: 15) else {
            throw UITestBlocked(reason: "the seeded session did not open the signed-in tabs")
        }
    }
}

extension UITestHTTPTestCase {
    func seededSession(_ grant: String = "authorizationCodeGrant") throws -> [String] {
        try UITestAuth.seededSession(grant, subjectSuffix: accountScope)
    }

    func grantJSON(_ grant: String) throws -> String {
        try UITestAuth.grantJSON(grant, subjectSuffix: accountScope)
    }

    func sessionSubject(_ grant: String) throws -> String {
        "\(try NotesFixture.subject(ofSession: grant)):ui-test:\(accountScope)"
    }

    func requireSignedInTabs(grant: String = "authorizationCodeGrant", extra: [String] = []) throws {
        try UITestPreconditions.requireSignedInTabs(
            app,
            grant: grant,
            subjectSuffix: accountScope,
            extra: extra
        )
    }
}

extension XCTestCase {
    /// `TEST_RUNNER_SKIP_REVIEW_CAPTURES=1 xcodebuild test …` leaves out every `*ReviewCaptureTests` class. xcodebuild
    /// drops the `TEST_RUNNER_` prefix. Without the setting they run, and a skipped capture is not evidence.
    func skipReviewCaptureIfAsked() throws {
        let asked = ProcessInfo.processInfo.environment["SKIP_REVIEW_CAPTURES"] == "1"
        let isCapture = String(describing: type(of: self)).hasSuffix("ReviewCaptureTests")
        try XCTSkipIf(asked && isCapture, "Review captures are left out of this run")
    }
}
