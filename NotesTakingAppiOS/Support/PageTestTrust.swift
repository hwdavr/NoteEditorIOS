#if DEBUG
import Foundation
import Network
import Security

/// Debug builds only: lets a test certificate authority be trusted by a page lookup. The system's own trust
/// evaluation still runs, with the host name policy the connection set.
enum PageTestTrust {
    static func anchoring(_ anchors: [SecCertificate]) -> @Sendable (sec_protocol_options_t) -> Void {
        let certificates = CertificateList(certificates: anchors)
        return { options in
            sec_protocol_options_set_verify_block(options, { _, trustReference, complete in
                let trust = sec_trust_copy_ref(trustReference).takeRetainedValue()
                let anchored = SecTrustSetAnchorCertificates(trust, certificates.certificates as CFArray)
                complete(anchored == errSecSuccess && SecTrustEvaluateWithError(trust, nil))
            }, DispatchQueue.global(qos: .userInitiated))
        }
    }

    private struct CertificateList: @unchecked Sendable {
        let certificates: [SecCertificate]
    }
}
#endif
