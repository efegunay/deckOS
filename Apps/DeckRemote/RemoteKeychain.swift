import CryptoKit
import DeckCore
import Foundation
import Security

/// What the iPad remembers about its Mac (security.md 6): pinned fingerprint, hostID, name and
/// the optional remote-access address (protocol.md 10). Records saved before Phase 5 have none.
struct PairingRecord: Codable, Equatable {
    var hostID: String
    var fingerprint: String
    var hostName: String
    var deviceID: String
    /// Host name or IP to try over the user's VPN when Bonjour finds nothing. Only says where
    /// to look: the pinned fingerprint and the device key still decide (security.md 9).
    var address: String?
}

/// Keychain storage on the iPad, all `AfterFirstUnlockThisDeviceOnly`, never synced.
enum RemoteKeychain {
    private static let service = "com.efegunay.deckos.remote"
    private static let pairingAccount = "pairing"
    private static let keyAccount = "device-key"

    static func loadPairing() -> PairingRecord? {
        read(pairingAccount).flatMap { try? JSONDecoder().decode(PairingRecord.self, from: $0) }
    }

    static func savePairing(_ record: PairingRecord) throws {
        try write(pairingAccount, JSONEncoder().encode(record))
    }

    /// "Forget this Mac": pinned fingerprint and device key are both deleted (security.md 4.4).
    static func forget() {
        delete(pairingAccount)
        delete(keyAccount)
    }

    /// The device key. On hardware it is a Secure Enclave key (non-exportable; the Keychain
    /// holds only its encrypted handle). The simulator has no Secure Enclave and gets a
    /// software key, for development only.
    static func deviceSigner(createIfMissing: Bool) throws -> DeviceSigner? {
        if let blob = read(keyAccount) {
            if SecureEnclave.isAvailable {
                let key = try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: blob)
                return SecureEnclaveSigner(key: key)
            }
            return SoftwareDeviceSigner(privateKey: try P256.Signing.PrivateKey(rawRepresentation: blob))
        }
        guard createIfMissing else { return nil }
        if SecureEnclave.isAvailable {
            var error: Unmanaged<CFError>?
            guard let access = SecAccessControlCreateWithFlags(
                nil, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly, .privateKeyUsage, &error) else {
                throw error!.takeRetainedValue() as Error
            }
            let key = try SecureEnclave.P256.Signing.PrivateKey(accessControl: access)
            try write(keyAccount, key.dataRepresentation)
            return SecureEnclaveSigner(key: key)
        }
        let key = P256.Signing.PrivateKey()
        try write(keyAccount, key.rawRepresentation)
        return SoftwareDeviceSigner(privateKey: key)
    }

    // MARK: Generic password items

    private static func query(_ account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account,
         kSecAttrSynchronizable: false]
    }

    private static func read(_ account: String) -> Data? {
        var q = query(account)
        q[kSecReturnData] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    private static func write(_ account: String, _ data: Data) throws {
        delete(account)
        var q = query(account)
        q[kSecValueData] = data
        q[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(q as CFDictionary, nil)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }

    private static func delete(_ account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}

final class SecureEnclaveSigner: DeviceSigner {
    private let key: SecureEnclave.P256.Signing.PrivateKey

    init(key: SecureEnclave.P256.Signing.PrivateKey) { self.key = key }

    var publicKey: Data { key.publicKey.x963Representation }

    func sign(_ message: Data) throws -> Data {
        try key.signature(for: message).rawRepresentation
    }
}
