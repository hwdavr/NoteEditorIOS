import Auth0
import Foundation

/// Tenant registration read from the bundle (values come from the untracked `Config/Secrets.xcconfig`).
struct AuthConfiguration: Equatable, Sendable {
    static let defaultScope = "openid profile email offline_access"

    let domain: String
    let clientId: String
    let scheme: String
    let audience: String?
    let scope: String
    let redirectURL: URL

    /// Fails closed: an absent, placeholder or malformed value yields `SessionError.notConfigured`.
    static func load(from info: [String: Any], bundleIdentifier: String) throws -> AuthConfiguration {
        func value(_ key: String) -> String? {
            guard let raw = (info[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty, !raw.hasPrefix("$("), !raw.hasPrefix("YOUR_") else { return nil }
            return raw
        }
        guard let domain = value("AUTH0_DOMAIN"), isHostName(domain),
              let clientId = value("AUTH0_CLIENT_ID"),
              let scheme = value("AUTH0_SCHEME"), isURLScheme(scheme),
              !bundleIdentifier.isEmpty,
              let redirectURL = URL(string: "\(scheme)://\(domain)/ios/\(bundleIdentifier)/callback") else {
            throw SessionError.notConfigured
        }
        return AuthConfiguration(
            domain: domain,
            clientId: clientId,
            scheme: scheme,
            audience: value("AUTH0_AUDIENCE"),
            scope: value("AUTH0_SCOPE") ?? defaultScope,
            redirectURL: redirectURL
        )
    }

    private static func isHostName(_ value: String) -> Bool {
        value.range(of: "^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$", options: .regularExpression) != nil
    }

    private static func isURLScheme(_ value: String) -> Bool {
        value.range(of: "^[A-Za-z][A-Za-z0-9+.-]*$", options: .regularExpression) != nil
    }
}

struct AuthorizationResult: Sendable {
    let subject: String
    let credentials: SessionCredentials
    let profile: AccountProfile
}

enum BrowserAuthError: Error, Equatable, Sendable {
    case cancelled
    case failed
}

protocol BrowserAuthGateway: Sendable {
    /// Hosted Authorization Code + PKCE sign-in. Throws `BrowserAuthError.cancelled` when the user dismisses it.
    func authorize() async throws -> AuthorizationResult
    /// Clears the hosted browser session. Throws `BrowserAuthError.cancelled` when the user dismisses it.
    func clearBrowserSession() async throws
}

/// Auth0.swift Web Auth adapter. The SDK performs PKCE, state and ID-token validation; the app is a public client.
struct Auth0Gateway: BrowserAuthGateway {
    let configuration: AuthConfiguration?

    private func webAuth() throws -> WebAuth {
        guard let configuration else { throw SessionError.notConfigured }
        var auth = Auth0
            .webAuth(clientId: configuration.clientId, domain: configuration.domain)
            .redirectURL(configuration.redirectURL)
            .scope(configuration.scope)
        if let audience = configuration.audience {
            auth = auth.audience(audience)
        }
        return auth
    }

    @MainActor
    func authorize() async throws -> AuthorizationResult {
        let auth = try webAuth()
        do {
            let credentials = try await auth.start()
            guard !credentials.accessToken.isEmpty,
                  let claims = IDTokenClaims(idToken: credentials.idToken) else { throw BrowserAuthError.failed }
            return AuthorizationResult(
                subject: claims.subject,
                credentials: SessionCredentials(
                    accessToken: credentials.accessToken,
                    refreshToken: credentials.refreshToken,
                    idToken: credentials.idToken,
                    expiresAt: credentials.expiresAt
                ),
                profile: AccountProfile(name: claims.name, email: claims.email)
            )
        } catch let error as WebAuthError {
            throw error == .userCancelled ? BrowserAuthError.cancelled : BrowserAuthError.failed
        }
    }

    @MainActor
    func clearBrowserSession() async throws {
        let auth = try webAuth()
        do {
            try await auth.logout()
        } catch let error as WebAuthError {
            throw error == .userCancelled ? BrowserAuthError.cancelled : BrowserAuthError.failed
        }
    }
}

/// Subject and optional display claims read from an ID token the SDK has already validated (signature, issuer,
/// audience, nonce and expiry). Nothing here is trusted for authorisation.
struct IDTokenClaims {
    let subject: String
    let name: String?
    let email: String?

    private struct Payload: Decodable {
        let sub: String?
        let name: String?
        let email: String?
    }

    init?(idToken: String) {
        let parts = idToken.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var base64 = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let data = Data(base64Encoded: base64),
              let payload = try? JSONDecoder().decode(Payload.self, from: data),
              let subject = payload.sub, !subject.isEmpty else { return nil }
        self.subject = subject
        self.name = payload.name
        self.email = payload.email
    }
}
