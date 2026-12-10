import DeckCore
import Foundation
import Security

/// The host's TLS identity: a P-256 key in the Keychain and a self-signed certificate for it
/// (security.md 4.1). Remotes pin the SPKI fingerprint, never the chain or host name.
final class HostIdentity {
    let identity: SecIdentity
    /// base64url SHA-256 of the certificate's SPKI; goes into the pairing QR.
    let fingerprint: String

    private static let label = "deckOS host identity"
    private static let tag = Data("com.efegunay.deckos.host.key".utf8)

    private init(identity: SecIdentity, fingerprint: String) {
        self.identity = identity
        self.fingerprint = fingerprint
    }

    enum IdentityError: Error {
        case keychain(OSStatus)
        case key(String)
    }

    /// Loads the identity, or creates key and certificate on first launch. Prefers the data
    /// protection Keychain (needs a Developer ID-signed build with a keychain access group);
    /// an unsigned or ad-hoc dev build falls back to the login Keychain, where the item's
    /// access list allows only DeckHost (security.md 4.1, 14).
    static func loadOrCreate(hostID: String) throws -> HostIdentity {
        do {
            return try loadOrCreate(hostID: hostID, dataProtection: true)
        } catch IdentityError.keychain(errSecMissingEntitlement) {
            return try loadOrCreate(hostID: hostID, dataProtection: false)
        }
    }

    private static func loadOrCreate(hostID: String, dataProtection: Bool) throws -> HostIdentity {
        if let existing = try load(dataProtection: dataProtection) {
            return existing
        }
        // Remove half-created leftovers (a key without a certificate, or the reverse).
        delete(dataProtection: dataProtection)
        try create(hostID: hostID, dataProtection: dataProtection)
        guard let created = try load(dataProtection: dataProtection) else {
            throw IdentityError.keychain(errSecItemNotFound)
        }
        return created
    }

    private static func base(_ cls: CFString, dataProtection: Bool) -> [CFString: Any] {
        var q: [CFString: Any] = [kSecClass: cls, kSecAttrLabel: label]
        if dataProtection { q[kSecUseDataProtectionKeychain] = true }
        return q
    }

    private static func load(dataProtection: Bool) throws -> HostIdentity? {
        var q = base(kSecClassIdentity, dataProtection: dataProtection)
        q[kSecReturnRef] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let item, CFGetTypeID(item) == SecIdentityGetTypeID() else {
            throw IdentityError.keychain(status)
        }
        let identity = item as! SecIdentity
        var key: SecKey?
        guard SecIdentityCopyPrivateKey(identity, &key) == errSecSuccess, let key,
              let publicKey = SecKeyCopyPublicKey(key),
              let x963 = SecKeyCopyExternalRepresentation(publicKey, nil) as Data?,
              let fingerprint = DeckCrypto.fingerprint(p256X963: x963) else {
            throw IdentityError.key("identity has no usable P-256 key")
        }
        return HostIdentity(identity: identity, fingerprint: fingerprint)
    }

    private static func create(hostID: String, dataProtection: Bool) throws {
        var privateAttrs: [CFString: Any] = [
            kSecAttrIsPermanent: true,
            kSecAttrApplicationTag: tag,
            kSecAttrLabel: label,
        ]
        var attrs: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits: 256,
            kSecAttrSynchronizable: false,
        ]
        if dataProtection {
            privateAttrs[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            attrs[kSecUseDataProtectionKeychain] = true
        }
        attrs[kSecPrivateKeyAttrs] = privateAttrs
        var error: Unmanaged<CFError>?
        guard let privateKey = SecKeyCreateRandomKey(attrs as CFDictionary, &error) else {
            let err = error?.takeRetainedValue()
            throw IdentityError.keychain(OSStatus(err.map(CFErrorGetCode) ?? Int(errSecParam)))
        }
        guard let publicKey = SecKeyCopyPublicKey(privateKey),
              let x963 = SecKeyCopyExternalRepresentation(publicKey, nil) as Data? else {
            throw IdentityError.key("cannot export public key")
        }
        let der = try HostCertificate.make(
            hostID: hostID, publicKey: x963, serial: Data([0x01]) + DeckCrypto.randomBytes(15),
            notBefore: Date().addingTimeInterval(-86_400)
        ) { tbs in
            var signError: Unmanaged<CFError>?
            guard let sig = SecKeyCreateSignature(privateKey, .ecdsaSignatureMessageX962SHA256,
                                                  tbs as CFData, &signError) as Data? else {
                throw IdentityError.key("cannot sign certificate")
            }
            return sig
        }
        guard let certificate = SecCertificateCreateWithData(nil, der as CFData) else {
            throw IdentityError.key("certificate rejected by Security.framework")
        }
        var add = base(kSecClassCertificate, dataProtection: dataProtection)
        add[kSecValueRef] = certificate
        if dataProtection { add[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly }
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess || status == errSecDuplicateItem else {
            throw IdentityError.keychain(status)
        }
    }

    private static func delete(dataProtection: Bool) {
        SecItemDelete(base(kSecClassCertificate, dataProtection: dataProtection) as CFDictionary)
        var key = base(kSecClassKey, dataProtection: dataProtection)
        key[kSecAttrApplicationTag] = tag
        SecItemDelete(key as CFDictionary)
    }
}
