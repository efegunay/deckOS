import CryptoKit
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
                let text = SecCopyErrorMessageString(status, nil) as String? ?? "unknown error"
                return "Keychain error \(status) (\(text))"
            case .key(let reason):
                return reason
            case .unusable(let reason):
                return "The host key in the Keychain cannot be used (\(reason))"
            case .accessDenied:
                return "Keychain access was denied. Open DeckHost again and, when asked,"
                    + " choose \"Always Allow\"."
            }
        }
    }

    /// Loads the identity, or creates key and certificate on first launch. Prefers the data
    /// protection Keychain (a team-signed build with the keychain access group: Developer ID
    /// install or Xcode Run, so all of them share one key); an unsigned or ad-hoc dev build
    /// falls back to the login Keychain, where the item's access list allows only DeckHost.
    /// A key left in the login Keychain by an older build is not moved (security.md 4.1, 14).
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
            // A broken identity (key without certificate, or not matching it) never worked for
            // TLS, so no pairing depends on it: replace it rather than fail on every launch.
        }
        // Remove half-created leftovers (a key without a certificate, or the reverse).
        delete(hostID: hostID, dataProtection: dataProtection)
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
        let keyHashes = try hostKeys(dataProtection: dataProtection).map(\.hash)
        if keyHashes.isEmpty { return nil }
        // The identity is found by matching certificates to our key, never by label: the
        // file-based login Keychain ignores kSecAttrLabel for kSecClassIdentity and returned the
        // first identity in the Keychain (an "Apple Development" RSA identity), and it stores the
        // certificate under its CN instead of the label it was added with.
        var q: [CFString: Any] = [kSecClass: kSecClassIdentity, kSecReturnRef: true,
                                  kSecMatchLimit: kSecMatchLimitAll]
        if dataProtection { q[kSecUseDataProtectionKeychain] = true }
        var items: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &items)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw IdentityError.keychain(status)
        }
        if status == errSecSuccess && !(items is [SecIdentity]) { throw IdentityError.keychain(errSecDecode) }
        let identities = (items as? [SecIdentity]) ?? []
        var match: (identity: SecIdentity, publicKey: SecKey, fingerprint: String)?
        for identity in identities {
            // The fingerprint comes from the certificate (security.md 4.1).
            var certificate: SecCertificate?
            guard SecIdentityCopyCertificate(identity, &certificate) == errSecSuccess, let certificate,
                  let publicKey = SecCertificateCopyKey(certificate),
                  let x963 = SecKeyCopyExternalRepresentation(publicKey, nil) as Data?,
                  keyHashes.contains(Data(Insecure.SHA1.hash(data: x963))),
                  let fingerprint = DeckCrypto.fingerprint(p256X963: x963) else { continue }
            match = (identity, publicKey, fingerprint)
            break
        }
        guard let match else {
            // Our key exists but no certificate belongs to it: a half-created identity.
            throw IdentityError.unusable("the key has no certificate")
        }
        try checkPrivateKey(of: match.identity, matches: match.publicKey)
        return HostIdentity(identity: match.identity, fingerprint: match.fingerprint)
    }

    /// Signs a test message with the identity's private key and verifies it with the
    /// certificate's key, so a key TLS cannot use is found at launch and not at the first
    /// pairing.
    private static func checkPrivateKey(of identity: SecIdentity, matches publicKey: SecKey) throws {
        var privateKey: SecKey?
        let status = SecIdentityCopyPrivateKey(identity, &privateKey)
        if status == errSecAuthFailed || status == errSecUserCanceled { throw IdentityError.accessDenied }
        if status == errSecItemNotFound || (status == errSecSuccess && privateKey == nil) {
            throw IdentityError.unusable("private key not found")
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
            throw IdentityError.unusable("private key does not match the certificate")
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
            throw IdentityError.key("could not export the public key")
        }
        let der = try HostCertificate.make(
            hostID: hostID, publicKey: x963, serial: Data([0x01]) + DeckCrypto.randomBytes(15),
            notBefore: Date().addingTimeInterval(-86_400)
        ) { tbs in
            var signError: Unmanaged<CFError>?
            guard let sig = SecKeyCreateSignature(privateKey, .ecdsaSignatureMessageX962SHA256,
                                                  tbs as CFData, &signError) as Data? else {
                throw IdentityError.key("could not sign the certificate")
            }
            return sig
        }
        guard let certificate = SecCertificateCreateWithData(nil, der as CFData) else {
            throw IdentityError.key("Security.framework did not accept the certificate")
        }
        var add = base(kSecClassCertificate, dataProtection: dataProtection)
        add[kSecValueRef] = certificate
        if dataProtection { add[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly }
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess || status == errSecDuplicateItem else {
            throw IdentityError.keychain(status)
        }
    }

    /// Our private keys with their kSecAttrApplicationLabel: the SHA-1 of the public key
    /// (X9.63), the value the Keychain uses to pair a key with its certificate.
    private static func hostKeys(dataProtection: Bool) throws -> [(key: SecKey, hash: Data)] {
        // Only the private key is stored (the public key is not permanent), so the tag is enough.
        var q: [CFString: Any] = [kSecClass: kSecClassKey, kSecAttrApplicationTag: tag,
                                  kSecReturnAttributes: true, kSecReturnRef: true,
                                  kSecMatchLimit: kSecMatchLimitAll]
        if dataProtection { q[kSecUseDataProtectionKeychain] = true }
        var items: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &items)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess else { throw IdentityError.keychain(status) }
        // The login Keychain ignored a filter before (the label on identity queries), so the tag
        // is checked again here. Found but unreadable is an error, never "no key": that would
        // replace a key paired iPads have pinned.
        guard let attrs = items as? [[String: Any]] else { throw IdentityError.keychain(errSecDecode) }
        let keys: [(key: SecKey, hash: Data)] = attrs.compactMap { item in
            guard item[kSecAttrApplicationTag as String] as? Data == tag,
                  let hash = item[kSecAttrApplicationLabel as String] as? Data,
                  let ref = item[kSecValueRef as String], CFGetTypeID(ref as CFTypeRef) == SecKeyGetTypeID()
            else { return nil }
            return (ref as! SecKey, hash)
        }
        if keys.isEmpty && !attrs.isEmpty { throw IdentityError.keychain(errSecDecode) }
        return keys
    }

    /// Deletes only our own items, each by reference: keys with our application tag and
    /// certificates whose subject is exactly `deckOS <hostID>`. No delete is keyed on a label, which the
    /// login Keychain may ignore (and then delete every certificate in it).
    private static func delete(hostID: String, dataProtection: Bool) {
        var certs: [CFString: Any] = [kSecClass: kSecClassCertificate, kSecReturnRef: true,
                                      kSecMatchLimit: kSecMatchLimitAll]
        if dataProtection { certs[kSecUseDataProtectionKeychain] = true }
        var items: CFTypeRef?
        if SecItemCopyMatching(certs as CFDictionary, &items) == errSecSuccess {
            for cert in (items as? [SecCertificate]) ?? []
            where SecCertificateCopySubjectSummary(cert) as String? == "deckOS \(hostID)" {
                var one: [CFString: Any] = [kSecClass: kSecClassCertificate, kSecValueRef: cert]
                if dataProtection { one[kSecUseDataProtectionKeychain] = true }
                SecItemDelete(one as CFDictionary)
            }
        }
        for (ref, _) in (try? hostKeys(dataProtection: dataProtection)) ?? [] {
            var one: [CFString: Any] = [kSecClass: kSecClassKey, kSecValueRef: ref]
            if dataProtection { one[kSecUseDataProtectionKeychain] = true }
            SecItemDelete(one as CFDictionary)
        }
    }
}
