import Combine
import Foundation
import Security

@MainActor
final class HubPairingStore: ObservableObject {
    private static let defaultsKey = "treelethub.pairing.pin.v1"
    @Published private(set) var pin: String

    init() {
        if let existing = Self.loadPIN(),
           existing.count == 6,
           existing.allSatisfy(\.isNumber)
        {
            pin = existing
        } else {
            pin = Self.makePIN()
            Self.savePIN(pin)
        }
        UserDefaults.standard.removeObject(forKey: Self.defaultsKey)
    }

    func regenerate() {
        pin = Self.makePIN()
        Self.savePIN(pin)
    }

    private static func loadPIN() -> String? {
        if let stored = HubKeychainStore.get(account: HubKeychainStore.macPINAccount) {
            return stored
        }
        return UserDefaults.standard.string(forKey: defaultsKey)
    }

    private static func savePIN(_ pin: String) {
        HubKeychainStore.set(pin, account: HubKeychainStore.macPINAccount)
    }

    private static func makePIN() -> String {
        var value: UInt32 = 0
        let status = withUnsafeMutableBytes(of: &value) { buffer in
            SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
        }
        if status != errSecSuccess {
            value = UInt32.random(in: 0...999_999)
        }
        return String(format: "%06d", Int(value % 1_000_000))
    }

    func verifyProof(serverNonce: String, clientNonce: String, certSHA256: String, proof: String) -> Bool {
        HubSecurePairing.verify(
            pin: pin,
            serverNonce: serverNonce,
            clientNonce: clientNonce,
            certSHA256: certSHA256,
            proof: proof
        )
    }

    func verify(_ input: String) -> Bool {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let a = Array(trimmed.utf8)
        let b = Array(pin.utf8)
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<a.count {
            diff |= a[i] ^ b[i]
        }
        return diff == 0
    }
}
