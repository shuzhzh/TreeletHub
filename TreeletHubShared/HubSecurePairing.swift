import CryptoKit
import Foundation
import Security

/// 配对证明：PIN 不出现在链路上。双方用一次性 nonce 与 TLS 证书指纹做 HMAC。
public enum HubSecurePairing {
    public static let protocolVersion = 2

    public static func makeNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess {
            bytes = (0..<16).map { _ in UInt8.random(in: 0...255) }
        }
        return Data(bytes).base64EncodedString()
    }

    public static func proof(
        pin: String,
        serverNonce: String,
        clientNonce: String,
        certSHA256: String
    ) -> String {
        let key = SymmetricKey(data: Data(pin.utf8))
        let message = Data("\(serverNonce)|\(clientNonce)|\(certSHA256.lowercased())".utf8)
        let mac = HMAC<SHA256>.authenticationCode(for: message, using: key)
        return mac.map { String(format: "%02x", $0) }.joined()
    }

    public static func verify(
        pin: String,
        serverNonce: String,
        clientNonce: String,
        certSHA256: String,
        proof: String
    ) -> Bool {
        let expected = Self.proof(
            pin: pin,
            serverNonce: serverNonce,
            clientNonce: clientNonce,
            certSHA256: certSHA256
        )
        let a = Array(expected.utf8)
        let b = Array(proof.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().utf8)
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<a.count {
            diff |= a[i] ^ b[i]
        }
        return diff == 0
    }
}
