import CommonCrypto
import CryptoKit
import Foundation
import Security

/// Certificates made at run time for the loopback TLS server, so that no key is ever stored in the repository.
struct TestCertificateAuthority {
    let certificate: SecCertificate
    private let key: SecKey
    private let name: Data

    init(name commonName: String = "Notes test authority") throws {
        key = try Self.makeKey()
        name = DER.name(commonName)
        certificate = try Self.certificate(
            issuer: name, subject: name, publicKeyOf: Self.publicPoint(of: key), signedBy: key,
            validity: (Date(timeIntervalSinceNow: -86_400), Date(timeIntervalSinceNow: 86_400 * 30)),
            extensions: [
                DER.extension([0x55, 0x1D, 0x13], critical: true, DER.sequence([DER.boolean(true)])),
                DER.extension([0x55, 0x1D, 0x0F], critical: true, DER.tlv(0x03, Data([0x01, 0x06])))
            ]
        )
    }

    var certificateData: Data { SecCertificateCopyData(certificate) as Data }

    /// A server identity for `host` and any `others`, valid now unless `expired`.
    func identity(for host: String, _ others: String..., expired: Bool = false) throws -> SecIdentity {
        let leafKey = P256.Signing.PrivateKey()
        let now = Date()
        let validity = expired
            ? (now.addingTimeInterval(-86_400 * 60), now.addingTimeInterval(-86_400 * 30))
            : (now.addingTimeInterval(-86_400), now.addingTimeInterval(86_400 * 20))
        let leaf = try Self.certificate(
            issuer: name, subject: DER.name(host), publicKeyOf: leafKey.publicKey.x963Representation, signedBy: key, validity: validity,
            extensions: [
                DER.extension([0x55, 0x1D, 0x13], critical: true, DER.sequence([])),
                DER.extension([0x55, 0x1D, 0x0F], critical: true, DER.tlv(0x03, Data([0x07, 0x80]))),
                DER.extension([0x55, 0x1D, 0x25], critical: false,
                              DER.sequence([DER.oid([0x2B, 0x06, 0x01, 0x05, 0x05, 0x07, 0x03, 0x01])])),
                DER.extension([0x55, 0x1D, 0x11], critical: false,
                              DER.sequence(([host] + others).map { DER.tlv(0x82, Data($0.utf8)) }))
            ]
        )
        return try PKCS12.identity(certificate: leaf, privateKey: leafKey.derRepresentation)
    }

    private static func makeKey() throws -> SecKey {
        var error: Unmanaged<CFError>?
        let attributes: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom,
                                           kSecAttrKeySizeInBits: 256]
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else {
            throw TestCertificateError.key
        }
        return key
    }

    private static func publicPoint(of key: SecKey) throws -> Data {
        var error: Unmanaged<CFError>?
        guard let publicKey = SecKeyCopyPublicKey(key),
              let point = SecKeyCopyExternalRepresentation(publicKey, &error) as Data? else {
            throw TestCertificateError.key
        }
        return point
    }

    private static func certificate(
        issuer: Data, subject: Data, publicKeyOf point: Data, signedBy signer: SecKey, validity: (Date, Date),
        extensions: [Data]
    ) throws -> SecCertificate {
        var error: Unmanaged<CFError>?
        // ecdsa-with-SHA256; the public key is an uncompressed P-256 point.
        let algorithm = DER.sequence([DER.oid([0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x04, 0x03, 0x02])])
        let publicKeyInfo = DER.sequence([
            DER.sequence([DER.oid([0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01]),
                          DER.oid([0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x03, 0x01, 0x07])]),
            DER.tlv(0x03, Data([0x00]) + point)
        ])
        var serial = Data([0x01])
        serial.append(contentsOf: (0..<8).map { _ in UInt8.random(in: 0...255) })
        let body = DER.sequence([
            DER.tlv(0xA0, DER.tlv(0x02, Data([0x02]))), DER.tlv(0x02, serial), algorithm, issuer,
            DER.sequence([DER.time(validity.0), DER.time(validity.1)]), subject, publicKeyInfo,
            DER.tlv(0xA3, DER.sequence(extensions))
        ])
        guard let signature = SecKeyCreateSignature(
            signer, .ecdsaSignatureMessageX962SHA256, body as CFData, &error
        ) as Data? else { throw TestCertificateError.key }
        let signed = DER.sequence([body, algorithm, DER.tlv(0x03, Data([0x00]) + signature)])
        guard let certificate = SecCertificateCreateWithData(nil, signed as CFData) else {
            throw TestCertificateError.encoding
        }
        return certificate
    }
}

enum TestCertificateError: Error { case key, encoding, identity(OSStatus) }

/// Pairs a certificate with its key through an in-memory PKCS #12 file. The Keychain is not used, because the UI
/// test runner may not write to it. The key and the passphrase exist only for this run.
private enum PKCS12 {
    static func identity(certificate: SecCertificate, privateKey: Data) throws -> SecIdentity {
        let passphrase = UUID().uuidString
        let salt = Data((0..<8).map { _ in UInt8.random(in: 0...255) })
        let bags = DER.sequence([
            bag([0x02], try shrouded(privateKey, passphrase: passphrase, salt: salt)),
            bag([0x03], DER.sequence([
                DER.oid([0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x09, 0x16, 0x01]),
                DER.tlv(0xA0, DER.tlv(0x04, SecCertificateCopyData(certificate) as Data))
            ]))
        ])
        let safe = DER.sequence([data(bags)])
        let macKey = derived(3, count: 20, passphrase: passphrase, salt: salt)
        let mac = Data(HMAC<Insecure.SHA1>.authenticationCode(for: safe, using: SymmetricKey(data: macKey)))
        let sha1 = DER.sequence([DER.oid([0x2B, 0x0E, 0x03, 0x02, 0x1A]), DER.tlv(0x05, Data())])
        let file = DER.sequence([
            DER.tlv(0x02, Data([0x03])), data(safe),
            DER.sequence([DER.sequence([sha1, DER.tlv(0x04, mac)]), DER.tlv(0x04, salt), DER.tlv(0x02, Data([0x01]))])
        ])
        var items: CFArray?
        let options = [kSecImportExportPassphrase: passphrase] as CFDictionary
        let status = SecPKCS12Import(file as CFData, options, &items)
        guard status == errSecSuccess,
              let value = (items as? [[CFString: Any]])?.first?[kSecImportItemIdentity],
              CFGetTypeID(value as CFTypeRef) == SecIdentityGetTypeID() else {
            throw TestCertificateError.identity(status)
        }
        // A Core Foundation type has no conditional cast; its type was checked above.
        return unsafeDowncast(value as AnyObject, to: SecIdentity.self)
    }

    private static func data(_ content: Data) -> Data {
        DER.sequence([DER.oid([0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x07, 0x01]),
                      DER.tlv(0xA0, DER.tlv(0x04, content))])
    }

    /// A key or certificate bag; the shared local key id says they belong together.
    private static func bag(_ kind: [UInt8], _ value: Data) -> Data {
        let localKeyID = DER.sequence([DER.oid([0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x09, 0x15]),
                                       DER.tlv(0x31, DER.tlv(0x04, Data([0x01])))])
        return DER.sequence([DER.oid([0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x0C, 0x0A, 0x01] + kind),
                             DER.tlv(0xA0, value), DER.tlv(0x31, localKeyID)])
    }

    /// The key bag must be encrypted to be imported: pbeWithSHAAnd3-KeyTripleDES-CBC, one iteration.
    private static func shrouded(_ privateKey: Data, passphrase: String, salt: Data) throws -> Data {
        let key = derived(1, count: kCCKeySize3DES, passphrase: passphrase, salt: salt)
        let vector = derived(2, count: kCCBlockSize3DES, passphrase: passphrase, salt: salt)
        var output = [UInt8](repeating: 0, count: privateKey.count + kCCBlockSize3DES)
        var written = 0
        let status = CCCrypt(
            CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithm3DES), CCOptions(kCCOptionPKCS7Padding),
            [UInt8](key), key.count, [UInt8](vector), [UInt8](privateKey), privateKey.count,
            &output, output.count, &written
        )
        guard status == kCCSuccess else { throw TestCertificateError.encoding }
        let algorithm = DER.sequence([
            DER.oid([0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x0C, 0x01, 0x03]),
            DER.sequence([DER.tlv(0x04, salt), DER.tlv(0x02, Data([0x01]))])
        ])
        return DER.sequence([algorithm, DER.tlv(0x04, Data(output.prefix(written)))])
    }

    /// RFC 7292 appendix B with SHA-1 and one iteration: `purpose` 1 is a key, 2 a vector, 3 an integrity key.
    private static func derived(_ purpose: UInt8, count: Int, passphrase: String, salt: Data) -> Data {
        func repeated(_ bytes: [UInt8]) -> [UInt8] {
            (0..<(64 * ((bytes.count + 63) / 64))).map { bytes[$0 % bytes.count] }
        }
        var wide = passphrase.utf16.flatMap { unit -> [UInt8] in [UInt8(unit >> 8), UInt8(unit & 0xFF)] }
        wide += [0, 0]
        var input = repeated([UInt8](salt)) + repeated(wide)
        var output = [UInt8]()
        while output.count < count {
            let digest = [UInt8](Insecure.SHA1.hash(data: [UInt8](repeating: purpose, count: 64) + input))
            output += digest
            // Every 64-byte block of the input becomes itself plus the repeated digest plus one.
            for start in stride(from: 0, to: input.count, by: 64) {
                var carry = 1
                for offset in (0..<64).reversed() {
                    carry += Int(input[start + offset]) + Int(digest[offset % digest.count])
                    input[start + offset] = UInt8(carry & 0xFF)
                    carry >>= 8
                }
            }
        }
        return Data(output.prefix(count))
    }
}

/// Just enough of ASN.1 DER to write a certificate and the file that carries it.
private enum DER {
    static func tlv(_ tag: UInt8, _ value: Data) -> Data {
        var length = [UInt8]()
        if value.count < 128 {
            length = [UInt8(value.count)]
        } else {
            var rest = value.count
            while rest > 0 {
                length.insert(UInt8(rest & 0xFF), at: 0)
                rest >>= 8
            }
            length.insert(0x80 | UInt8(length.count), at: 0)
        }
        return Data([tag] + length) + value
    }

    static func sequence(_ items: [Data]) -> Data { tlv(0x30, items.reduce(Data(), +)) }
    static func oid(_ bytes: [UInt8]) -> Data { tlv(0x06, Data(bytes)) }
    static func boolean(_ value: Bool) -> Data { tlv(0x01, Data([value ? 0xFF : 0x00])) }

    static func name(_ commonName: String) -> Data {
        sequence([tlv(0x31, sequence([oid([0x55, 0x04, 0x03]), tlv(0x0C, Data(commonName.utf8))]))])
    }

    static func time(_ date: Date) -> Data {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyMMddHHmmss'Z'"
        return tlv(0x17, Data(formatter.string(from: date).utf8))
    }

    static func `extension`(_ id: [UInt8], critical: Bool, _ value: Data) -> Data {
        sequence([oid(id)] + (critical ? [boolean(true)] : []) + [tlv(0x04, value)])
    }
}
