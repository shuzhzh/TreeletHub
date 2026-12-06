import CryptoKit
import Foundation
import Network
import Security

/// 局域网会话使用标准 TLS。Mac 出示自签证书，客户端首次连接记住指纹（TOFU），之后必须匹配。
public enum HubTLSChannel {
    public static let fingerprintDefaultsPrefix = "treelethub.tls.fp."

    public static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func storedFingerprint(for serviceName: String) -> String? {
        let key = fingerprintDefaultsPrefix + serviceName
        return UserDefaults.standard.string(forKey: key)
    }

    public static func rememberFingerprint(_ hex: String, for serviceName: String) {
        UserDefaults.standard.set(hex.lowercased(), forKey: fingerprintDefaultsPrefix + serviceName)
    }

    public static func clearFingerprint(for serviceName: String) {
        UserDefaults.standard.removeObject(forKey: fingerprintDefaultsPrefix + serviceName)
    }

    public static func clearAllFingerprints() {
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(fingerprintDefaultsPrefix) {
            defaults.removeObject(forKey: key)
        }
    }

    public static func handshakeFingerprint(of connection: NWConnection) -> String? {
        guard let metadata = connection.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata else {
            return nil
        }
        var hex: String?
        sec_protocol_metadata_access_peer_certificate_chain(metadata.securityProtocolMetadata) { certificate in
            guard hex == nil else { return }
            let cert = sec_certificate_copy_ref(certificate).takeRetainedValue()
            hex = sha256Hex(SecCertificateCopyData(cert) as Data)
        }
        return hex
    }

    public static func clientParameters(serviceName: String) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        sec_protocol_options_set_verify_block(
            tls.securityProtocolOptions,
            { _, trust, complete in
                let secTrust = sec_trust_copy_ref(trust).takeRetainedValue()
                guard let chain = SecTrustCopyCertificateChain(secTrust) as? [SecCertificate],
                      let leaf = chain.first
                else {
                    complete(false)
                    return
                }
                let der = SecCertificateCopyData(leaf) as Data
                let hex = sha256Hex(der)
                if let pinned = storedFingerprint(for: serviceName) {
                    complete(pinned == hex)
                    return
                }
                rememberFingerprint(hex, for: serviceName)
                complete(true)
            },
            DispatchQueue.global(qos: .userInitiated)
        )
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        return NWParameters(tls: tls, tcp: tcp)
    }

    #if os(macOS)
    public static func serverParameters() throws -> (NWParameters, certSHA256: String) {
        let identity = try HubTLSIdentity.loadOrCreate()
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        guard let secIdentity = sec_identity_create(identity.identity) else {
            throw HubTLSIdentity.IdentityError.identityUnavailable
        }
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, secIdentity)
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let params = NWParameters(tls: tls, tcp: tcp)
        params.allowLocalEndpointReuse = true
        return (params, identity.certSHA256)
    }
    #endif
}

#if os(macOS)
enum HubTLSIdentity {
    struct Loaded {
        let identity: SecIdentity
        let certSHA256: String
    }

    enum IdentityError: LocalizedError {
        case keyGeneration
        case certificate
        case identityUnavailable

        var errorDescription: String? {
            switch self {
            case .keyGeneration: return "无法生成本地 TLS 密钥"
            case .certificate: return "无法生成本地 TLS 证书"
            case .identityUnavailable: return "无法加载本地 TLS 身份"
            }
        }
    }

    private static let label = "com.treelet.TreeletHub.tls.v1"

    static func loadOrCreate() throws -> Loaded {
        if let existing = copyIdentity() {
            return existing
        }
        try createIdentity()
        guard let created = copyIdentity() else {
            throw IdentityError.identityUnavailable
        }
        return created
    }

    /// macOS 会把证书 `labl` 改成主题名，不能只靠自定义 label 查 identity。
    /// 用本机 TLS 私钥的公钥去匹配 `TreeletHub` 自签证书，避免误用代码签名证书。
    private static func copyIdentity() -> Loaded? {
        let expectedPublicKey = copyLabeledPrivatePublicKey()
        for identity in copyAllIdentities() {
            var cert: SecCertificate?
            guard SecIdentityCopyCertificate(identity, &cert) == errSecSuccess, let cert else { continue }
            let subject = (SecCertificateCopySubjectSummary(cert) as String?) ?? ""
            guard subject == "TreeletHub" else { continue }
            if let expectedPublicKey,
               let certKey = SecCertificateCopyKey(cert),
               let certPub = SecKeyCopyExternalRepresentation(certKey, nil) as Data?,
               certPub != expectedPublicKey
            {
                continue
            }
            let der = SecCertificateCopyData(cert) as Data
            return Loaded(identity: identity, certSHA256: HubTLSChannel.sha256Hex(der))
        }
        return nil
    }

    private static var dataProtectionQuery: [String: Any] {
        [kSecUseDataProtectionKeychain as String: true]
    }

    private static func copyAllIdentities() -> [SecIdentity] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassIdentity,
            kSecReturnRef as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll,
        ]
        query.merge(dataProtectionQuery) { _, new in new }
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else { return [] }
        if let many = item as? [SecIdentity] { return many }
        if let one = item as! SecIdentity? { return [one] }
        return []
    }

    private static func copyLabeledPrivatePublicKey() -> Data? {
        var query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrLabel as String: label,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
            kSecReturnRef as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        query.merge(dataProtectionQuery) { _, new in new }
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let key = item as! SecKey?,
              let publicKey = SecKeyCopyPublicKey(key)
        else { return nil }
        return SecKeyCopyExternalRepresentation(publicKey, nil) as Data?
    }

    private static func createIdentity() throws {
        var keyAttrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits as String: 256,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: true,
                kSecAttrLabel as String: label,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            ],
        ]
        keyAttrs.merge(dataProtectionQuery) { _, new in new }
        var error: Unmanaged<CFError>?
        guard let privateKey = SecKeyCreateRandomKey(keyAttrs as CFDictionary, &error),
              let publicKey = SecKeyCopyPublicKey(privateKey)
        else {
            throw IdentityError.keyGeneration
        }
        let certData = try SelfSignedCert.make(privateKey: privateKey, publicKey: publicKey)
        guard let certificate = SecCertificateCreateWithData(nil, certData as CFData) else {
            throw IdentityError.certificate
        }
        var addCert: [String: Any] = [
            kSecClass as String: kSecClassCertificate,
            kSecValueRef as String: certificate,
            kSecAttrLabel as String: label,
        ]
        addCert.merge(dataProtectionQuery) { _, new in new }
        let certStatus = SecItemAdd(addCert as CFDictionary, nil)
        guard certStatus == errSecSuccess || certStatus == errSecDuplicateItem else {
            throw IdentityError.certificate
        }
    }
}

/// 最小自签 X.509（ECDSA P-256 / SHA-256），仅用于本机局域网 TLS。
private enum SelfSignedCert {
    static func make(privateKey: SecKey, publicKey: SecKey) throws -> Data {
        var error: Unmanaged<CFError>?
        guard let pub = SecKeyCopyExternalRepresentation(publicKey, &error) as Data? else {
            throw HubTLSIdentity.IdentityError.certificate
        }
        let tbs = tbsCertificate(publicKeyUncompressed: pub)
        guard let signature = SecKeyCreateSignature(
            privateKey,
            .ecdsaSignatureMessageX962SHA256,
            tbs as CFData,
            &error
        ) as Data? else {
            throw HubTLSIdentity.IdentityError.certificate
        }
        return derSequence([
            tbs,
            derSequence([oid("1.2.840.10045.4.3.2")]),
            derBitString(signature),
        ])
    }

    private static func tbsCertificate(publicKeyUncompressed: Data) -> Data {
        let serial = derInteger(Data((0..<8).map { _ in UInt8.random(in: 0...255) }))
        let sigAlg = derSequence([oid("1.2.840.10045.4.3.2")])
        let name = derSequence([
            derSet([
                derSequence([
                    oid("2.5.4.3"),
                    derUTF8("TreeletHub"),
                ]),
            ]),
        ])
        let validity = derSequence([
            derUTCTime(Date().addingTimeInterval(-3600)),
            derUTCTime(Date().addingTimeInterval(60 * 60 * 24 * 365 * 8)),
        ])
        let spki = derSequence([
            derSequence([
                oid("1.2.840.10045.2.1"),
                oid("1.2.840.10045.3.1.7"),
            ]),
            derBitString(publicKeyUncompressed),
        ])
        let san = derSequence([
            oid("2.5.29.17"),
            derOctetString(
                derSequence([
                    derContext(2, Data("TreeletHub.local".utf8)),
                ])
            ),
        ])
        let extensions = derContextConstructed(3, derSequence([san]))
        return derSequence([
            derContextConstructed(0, derInteger(Data([0x02]))),
            serial,
            sigAlg,
            name,
            validity,
            name,
            spki,
            extensions,
        ])
    }

    private static func oid(_ dotted: String) -> Data {
        let parts = dotted.split(separator: ".").compactMap { Int($0) }
        var body = Data([UInt8(parts[0] * 40 + parts[1])])
        for value in parts.dropFirst(2) {
            body.append(contentsOf: encodeOIDComponent(value))
        }
        return derTLV(0x06, body)
    }

    private static func encodeOIDComponent(_ value: Int) -> [UInt8] {
        var v = value
        var stack: [UInt8] = [UInt8(v & 0x7F)]
        v >>= 7
        while v > 0 {
            stack.append(UInt8(v & 0x7F) | 0x80)
            v >>= 7
        }
        return stack.reversed()
    }

    private static func derSequence(_ items: [Data]) -> Data {
        derTLV(0x30, items.reduce(into: Data()) { $0.append($1) })
    }

    private static func derSet(_ items: [Data]) -> Data {
        derTLV(0x31, items.reduce(into: Data()) { $0.append($1) })
    }

    private static func derInteger(_ data: Data) -> Data {
        var bytes = data
        if let first = bytes.first, first & 0x80 != 0 {
            bytes.insert(0, at: 0)
        }
        return derTLV(0x02, bytes)
    }

    private static func derUTF8(_ string: String) -> Data {
        derTLV(0x0C, Data(string.utf8))
    }

    private static func derOctetString(_ data: Data) -> Data {
        derTLV(0x04, data)
    }

    private static func derBitString(_ data: Data) -> Data {
        var payload = Data([0x00])
        payload.append(data)
        return derTLV(0x03, payload)
    }

    private static func derUTCTime(_ date: Date) -> Data {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyMMddHHmmss'Z'"
        return derTLV(0x17, Data(formatter.string(from: date).utf8))
    }

    private static func derContext(_ tag: UInt8, _ data: Data) -> Data {
        derTLV(0x80 | tag, data)
    }

    private static func derContextConstructed(_ tag: UInt8, _ data: Data) -> Data {
        derTLV(0xA0 | tag, data)
    }

    private static func derTLV(_ tag: UInt8, _ value: Data) -> Data {
        var out = Data([tag])
        out.append(contentsOf: derLength(value.count))
        out.append(value)
        return out
    }

    private static func derLength(_ length: Int) -> [UInt8] {
        if length < 128 { return [UInt8(length)] }
        var value = length
        var bytes: [UInt8] = []
        while value > 0 {
            bytes.insert(UInt8(value & 0xFF), at: 0)
            value >>= 8
        }
        return [0x80 | UInt8(bytes.count)] + bytes
    }
}
#endif
