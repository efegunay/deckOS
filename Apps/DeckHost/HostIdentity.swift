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

    enum IdentityError: Error, CustomStringConvertible {
        case keychain(OSStatus)
        case key(String)
        /// The stored identity's private key does not work or does not match its certificate.
        case unusable(String)
        /// The user denied DeckHost access to its own Keychain item.
        case accessDenied

        var description: String {
            switch self {
            case .keychain(let status):
                let text = SecCopyErrorMessageString(status, nil) as String? ?? "bilinmeyen hata"
                return "Keychain hatası \(status) (\(text))"
            case .key(let reason):
                return reason
            case .unusable(let reason):
                return "Keychain'deki host anahtarı kullanılamıyor (\(reason))"
            case .accessDenied:
                return "Keychain erişimi reddedildi. DeckHost'u yeniden aç ve sorulunca"
                    + " \"Her Zaman İzin Ver\"i seç."
            }
        }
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
        do {
            if let existing = try load(dataProtection: dataProtection) {
                return existing
            }
        } catch IdentityError.unusable {
            // A broken identity (key missing or not matching its certificate) never worked for
            // TLS, so no pairing depends on it: replace it rather than fail on every launch.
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
        // The fingerprint comes from the certificate, not from the private key: a private key in
        // the file-based login Keychain does not always give its public key back
        // (SecKeyCopyPublicKey returns nil), which broke the first launch (security.md 4.1).
        var certificate: SecCertificate?
        guard SecIdentityCopyCertificate(identity, &certificate) == errSecSuccess,
              let certificate, let publicKey = SecCertificateCopyKey(certificate),
              let x963 = SecKeyCopyExternalRepresentation(publicKey, nil) as Data?,
              let fingerprint = DeckCrypto.fingerprint(p256X963: x963) else {
            throw IdentityError.unusable("sertifikada P-256 açık anahtarı yok")
        }
        try checkPrivateKey(of: identity, matches: publicKey)
        return HostIdentity(identity: identity, fingerprint: fingerprint)
    }

    /// Signs a test message with the identity's private key and verifies it with the
    /// certificate's key, so a key TLS cannot use is found at launch and not at the first
    /// pairing.
    private static func checkPrivateKey(of identity: SecIdentity, matches publicKey: SecKey) throws {
        var privateKey: SecKey?
        let status = SecIdentityCopyPrivateKey(identity, &privateKey)
        if status == errSecAuthFailed || status == errSecUserCanceled { throw IdentityError.accessDenied }
        if status == errSecItemNotFound || (status == errSecSuccess && privateKey == nil) {
            throw IdentityError.unusable("özel anahtar bulunamadı")
        }
        // Anything else (locked or unavailable Keychain) may pass: report it, never replace a
        // key that paired iPads have pinned.
        guard status == errSecSuccess, let privateKey else { throw IdentityError.keychain(status) }
        let message = Data("deckOS host identity check".utf8) as CFData
        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(privateKey, .ecdsaSignatureMessageX962SHA256,
                                                    message, &error) else {
            let code = error.map { CFErrorGetCode($0.takeRetainedValue()) } ?? Int(errSecParam)
            if code == Int(errSecAuthFailed) || code == Int(errSecUserCanceled) {
                throw IdentityError.accessDenied
            }
            // Any other refusal (for example an access list that does not match this build) is
            // reported, not repaired: deleting a key the user may still need is not ours to do.
            throw IdentityError.keychain(OSStatus(truncatingIfNeeded: code))
        }
        guard SecKeyVerifySignature(publicKey, .ecdsaSignatureMessageX962SHA256, message,
                                    signature, nil) else {
            throw IdentityError.unusable("özel anahtar sertifikayla eşleşmiyor")
        }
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
            let code = err.map(CFErrorGetCode) ?? Int(errSecParam)
            throw IdentityError.keychain(OSStatus(truncatingIfNeeded: code))
        }
        guard let publicKey = SecKeyCopyPublicKey(privateKey),
              let x963 = SecKeyCopyExternalRepresentation(publicKey, nil) as Data? else {
            throw IdentityError.key("açık anahtar dışa aktarılamadı")
        }
        let der = try HostCertificate.make(
            hostID: hostID, publicKey: x963, serial: Data([0x01]) + DeckCrypto.randomBytes(15),
            notBefore: Date().addingTimeInterval(-86_400)
        ) { tbs in
            var signError: Unmanaged<CFError>?
            guard let sig = SecKeyCreateSignature(privateKey, .ecdsaSignatureMessageX962SHA256,
                                                  tbs as CFData, &signError) as Data? else {
                throw IdentityError.key("sertifika imzalanamadı")
            }
            return sig
        }
        guard let certificate = SecCertificateCreateWithData(nil, der as CFData) else {
            throw IdentityError.key("Security.framework sertifikayı kabul etmedi")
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
