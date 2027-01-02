#if DEBUG
import Foundation
import Network
import Security

/// Debug builds only: the page lookup of a UI test. Under `-UITesting` no name resolves, so no live website is ever
/// contacted, except one reserved test host, which the shipped rules treat as public and whose connection goes to the
/// test's loopback server:
/// `-UITestPageHost <name.example> -UITestPagePort <port> -UITestPageAnchor <base64 DER certificate>`.
enum UITestPageComposition {
    /// `nil` when the app was not launched for UI testing.
    static func transport(arguments: [String]) -> PageTransport? {
        guard arguments.contains(UITestLaunchConfiguration.uiTestingArgument) else { return nil }
        func value(_ name: String) -> String? { UITestLaunchConfiguration.value(after: name, in: arguments) }
        let host = value("-UITestPageHost").flatMap { $0.hasSuffix(".example") ? $0 : nil }
        let port = value("-UITestPagePort").flatMap(UInt16.init).flatMap(NWEndpoint.Port.init(rawValue:))
        let anchor = value("-UITestPageAnchor").flatMap { Data(base64Encoded: $0) }
            .flatMap { SecCertificateCreateWithData(nil, $0 as CFData) }
        guard let host, let port, let anchor, let checked = PageAddress(literal: "8.8.8.8") else {
            return PageTransport(resolve: { _ in [] })
        }
        return PageTransport(
            resolve: { $0 == host ? [checked] : [] },
            endpoint: { _, _ in .hostPort(host: .ipv4(.loopback), port: port) },
            secure: PageTestTrust.anchoring([anchor])
        )
    }
}
#endif
