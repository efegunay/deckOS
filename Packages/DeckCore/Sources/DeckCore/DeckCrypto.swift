import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// The crypto of pairing and auth (security.md 4). Primitives come from CryptoKit (swift-crypto
/// on Linux); this file only composes them (security.md 12: no home-made primitives).
public enum DeckCrypto {
    /// TLS exporter label for the channel binding `cb` (security.md 4.2 step 4).
    public static let exporterLabel = "EXPORTER-deckos-v1"
    public static let channelBindingLength = 32
    /// Length of the pairing secret `s` and of `nonce` (security.md 4.2 step 1, 4.3 step 1).
    public static let secretLength = 32
    public static let nonceLength = 32
    /// X9.63 uncompressed P-256 public key: 0x04 ‖ X ‖ Y.
    public static let p256PublicKeyLength = 65
    /// Raw ECDSA P-256 signature r ‖ s (the wire format of `signature`, security.md 4.2).
    public static let p256SignatureLength = 64

    /// DER prefix of a P-256 SubjectPublicKeyInfo (id-ecPublicKey, prime256v1, uncompressed
    /// point in a 66-byte BIT STRING). SPKI = prefix ‖ X9.63 key.
    static let p256SPKIPrefix = Data([
        0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01, 0x06, 0x08,
        0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07, 0x03, 0x42, 0x00,
    ])

    // MARK: Randomness and identifiers

    /// Bytes from the system CSPRNG (via CryptoKit's key generation).
    public static func randomBytes(_ count: Int) -> Data {
        SymmetricKey(size: SymmetricKeySize(bitCount: count * 8)).withUnsafeBytes { Data($0) }
    }

    /// `hostID`: 128 random bits, lowercase base32 without padding (protocol.md 4).
    public static func newHostID() -> String {
        Base32.encode(randomBytes(16))
    }

    /// True for a string shaped like a `hostID` (26 lowercase base32 characters).
    public static func isValidHostID(_ s: String) -> Bool {
        s.utf8.count == 26 && Base32.decode(s)?.count == 16
    }

    /// SPKI DER of a P-256 public key given as X9.63, or nil if it is not a valid point.
    public static func p256SPKI(x963 key: Data) -> Data? {
        guard isValidP256PublicKey(key) else { return nil }
        return p256SPKIPrefix + key
    }

    public static func isValidP256PublicKey(_ key: Data) -> Bool {
        key.count == p256PublicKeyLength && key.first == 0x04
            && (try? P256.Signing.PublicKey(x963Representation: key)) != nil
    }

    /// `fingerprint` = base64url(SHA-256(SPKI)) of the host certificate (protocol.md 4).
    public static func fingerprint(spki: Data) -> String {
        Base64URL.encode(Data(SHA256.hash(data: spki)))
    }

    /// Fingerprint of a host whose certificate key is this P-256 key.
    public static func fingerprint(p256X963 key: Data) -> String? {
        p256SPKI(x963: key).map(fingerprint(spki:))
    }

    /// `deviceID` = base64url(SHA-256(device public key, X9.63 bytes)) (protocol.md 4).
    public static func deviceID(publicKey: Data) -> String {
        Base64URL.encode(Data(SHA256.hash(data: publicKey)))
    }

    // MARK: Pairing proof, signatures, SAS

    /// `proof` = HMAC-SHA256(s, T_pair) (security.md 4.2 step 5).
    public static func pairingProof(secret: Data, transcript: Data) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: transcript, using: SymmetricKey(data: secret)))
    }

    /// Constant-time check of `proof` (security.md 4.2 step 6).
    public static func isValidPairingProof(_ proof: Data, secret: Data, transcript: Data) -> Bool {
        HMAC<SHA256>.isValidAuthenticationCode(proof, authenticating: transcript,
                                               using: SymmetricKey(data: secret))
    }

    /// Verifies a raw (r ‖ s) ECDSA-P256-SHA256 signature by an X9.63 public key.
    public static func verify(signature: Data, of message: Data, publicKey: Data) -> Bool {
        guard signature.count == p256SignatureLength, isValidP256PublicKey(publicKey),
              let key = try? P256.Signing.PublicKey(x963Representation: publicKey),
              let sig = try? P256.Signing.ECDSASignature(rawRepresentation: signature) else {
            return false
        }
        return key.isValidSignature(sig, for: message)
    }

    /// The 6-digit code both screens show while pairing: first 4 bytes of
    /// HMAC-SHA256(key: cb, "deckos-sas-v1"), big-endian, mod 10^6 (security.md 4.2 step 7).
    public static func sasCode(channelBinding cb: Data) -> String {
        let mac = Data(HMAC<SHA256>.authenticationCode(for: Data("deckos-sas-v1".utf8),
                                                       using: SymmetricKey(data: cb)))
        let n = mac.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let code = String(n % 1_000_000)
        return String(repeating: "0", count: 6 - code.count) + code
    }

    /// Byte comparison whose time does not depend on where the inputs differ (for pinned
    /// fingerprints). Lengths are not secret.
    public static func constantTimeEquals(_ a: Data, _ b: Data) -> Bool {
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for (x, y) in zip(a, b) { diff |= x ^ y }
        return diff == 0
    }
}

/// Signs auth transcripts with the device key. On iPad the key lives in the Secure Enclave
/// (security.md 4.2 step 3); tests and the simulator use `SoftwareDeviceSigner`.
public protocol DeviceSigner: AnyObject {
    /// X9.63 uncompressed public key.
    var publicKey: Data { get }
    /// Raw r ‖ s ECDSA-P256-SHA256 signature.
    func sign(_ message: Data) throws -> Data
}

/// A device key in memory. Only for tests and devices without a Secure Enclave (simulator).
public final class SoftwareDeviceSigner: DeviceSigner {
    public let privateKey: P256.Signing.PrivateKey

    public init(privateKey: P256.Signing.PrivateKey = P256.Signing.PrivateKey()) {
        self.privateKey = privateKey
    }

    public var publicKey: Data { privateKey.publicKey.x963Representation }

    public func sign(_ message: Data) throws -> Data {
        try privateKey.signature(for: message).rawRepresentation
    }
}

// MARK: - Transcripts (security.md 4.2 step 5, 4.3 step 2)

/// `enc(x)` = 4-byte big-endian length ‖ bytes of x. Strings are UTF-8; keys, nonces and `cb`
/// are their raw bytes (not base64).
public enum Transcript {
    public static func enc(_ bytes: Data) -> Data {
        let n = UInt32(bytes.count)
        return Data([UInt8(n >> 24), UInt8((n >> 16) & 0xff), UInt8((n >> 8) & 0xff),
                     UInt8(n & 0xff)]) + bytes
    }

    public static func enc(_ string: String) -> Data { enc(Data(string.utf8)) }

    /// T_pair = enc("deckos-pair-v1") ‖ enc(hostID) ‖ enc(publicKey) ‖ enc(cb)
    public static func pair(hostID: String, publicKey: Data, channelBinding: Data) -> Data {
        enc("deckos-pair-v1") + enc(hostID) + enc(publicKey) + enc(channelBinding)
    }

    /// T_auth = enc("deckos-auth-v1") ‖ enc(hostID) ‖ enc(nonce) ‖ enc(cb)
    public static func auth(hostID: String, nonce: Data, channelBinding: Data) -> Data {
        enc("deckos-auth-v1") + enc(hostID) + enc(nonce) + enc(channelBinding)
    }
}

// MARK: - Encodings

/// base64url without padding (RFC 4648 section 5). Decoding rejects padding and any character
/// outside the URL-safe alphabet, so every value has exactly one spelling.
public enum Base64URL {
    public static func encode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func decode(_ string: String) -> Data? {
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_".utf8)
        guard string.utf8.allSatisfy(allowed.contains), string.utf8.count % 4 != 1 else { return nil }
        var s = string.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        s += String(repeating: "=", count: (4 - s.utf8.count % 4) % 4)
        guard let data = Data(base64Encoded: s), encode(data) == string else { return nil }
        return data
    }
}

/// Lowercase base32 without padding (RFC 4648 section 6 alphabet), used for `hostID`.
public enum Base32 {
    private static let alphabet = Array("abcdefghijklmnopqrstuvwxyz234567".utf8)

    public static func encode(_ data: Data) -> String {
        var out: [UInt8] = []
        var buffer: UInt32 = 0
        var bits = 0
        for byte in data {
            buffer = (buffer << 8) | UInt32(byte)
            bits += 8
            while bits >= 5 {
                out.append(alphabet[Int((buffer >> UInt32(bits - 5)) & 31)])
                bits -= 5
            }
        }
        if bits > 0 { out.append(alphabet[Int((buffer << UInt32(5 - bits)) & 31)]) }
        return String(decoding: out, as: UTF8.self)
    }

    public static func decode(_ string: String) -> Data? {
        var out = Data()
        var buffer: UInt32 = 0
        var bits = 0
        for c in string.utf8 {
            guard let v = alphabet.firstIndex(of: c) else { return nil }
            buffer = (buffer << 5) | UInt32(v)
            bits += 5
            if bits >= 8 {
                out.append(UInt8((buffer >> UInt32(bits - 8)) & 0xff))
                bits -= 8
            }
        }
        // Leftover bits must be zero padding, so each value has one spelling.
        guard bits < 5, buffer & ((1 << UInt32(bits)) - 1) == 0 else { return nil }
        return out
    }
}
