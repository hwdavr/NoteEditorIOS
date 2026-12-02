import Auth0
import Foundation

/// Credentials returned by a refresh-token grant. Optional values the provider omitted stay `nil` so the
/// repository can keep the earlier ones.
struct RenewedCredentials: Equatable, Sendable {
    let accessToken: String
    let refreshToken: String?
    let idToken: String?
    let expiresAt: Date
}

enum TokenRenewalError: Error, Equatable, Sendable {
    /// The provider definitively refused the refresh credentials.
    case rejected
    /// Network, throttling, server or configuration failure; the credentials may still be valid.
    case temporary
}

protocol TokenRenewing: Sendable {
    func renew(refreshToken: String) async throws -> RenewedCredentials
}

/// Auth0.swift refresh-token grant for the public native client (no secret).
struct Auth0TokenRenewer: TokenRenewing {
    let configuration: AuthConfiguration?

    func renew(refreshToken: String) async throws -> RenewedCredentials {
        guard let configuration else { throw TokenRenewalError.temporary }
        do {
            let credentials = try await Auth0
                .authentication(clientId: configuration.clientId, domain: configuration.domain)
                .renew(withRefreshToken: refreshToken, audience: configuration.audience, scope: configuration.scope)
                .start()
            guard !credentials.accessToken.isEmpty else { throw TokenRenewalError.temporary }
            return RenewedCredentials(
                accessToken: credentials.accessToken,
                refreshToken: credentials.refreshToken.flatMap { $0.isEmpty ? nil : $0 },
                idToken: credentials.idToken.isEmpty ? nil : credentials.idToken,
                expiresAt: credentials.expiresAt
            )
        } catch let error as TokenRenewalError {
            throw error
        } catch let error as AuthenticationError {
            throw Self.isDefinitiveRejection(statusCode: error.statusCode, code: error.code)
                ? TokenRenewalError.rejected : TokenRenewalError.temporary
        } catch {
            throw TokenRenewalError.temporary
        }
    }

    /// An OAuth `invalid_grant` or a 400/401/403 refusal is final; throttling, 5xx and transport errors are not.
    static func isDefinitiveRejection(statusCode: Int, code: String) -> Bool {
        code == "invalid_grant" || [400, 401, 403].contains(statusCode)
    }
}
