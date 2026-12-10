import Foundation

/// Builds the host's self-signed X.509 v3 certificate (security.md 4.1). Remotes never check
/// the chain or host name, only the SPKI fingerprint, so the certificate is minimal: subject =
/// issuer = `CN=deckOS <hostID>`, ECDSA-SHA256 over a P-256 key, serverAuth, not a CA.
///
/// Only DER encoding lives here; the signature comes from the caller (the host's Keychain key),
/// so no private key passes through DeckCore.
public enum HostCertificate {
    public static let validityYears = 10

    /// - Parameters:
    ///   - publicKey: X9.63 uncompressed P-256 key of the host.
    ///   - serial: positive serial number bytes (random, up to 20 bytes).
    ///   - sign: returns a DER `Ecdsa-Sig-Value` over the given TBSCertificate bytes with SHA-256.
    /// - Returns: the certificate in DER.
    public static func make(hostID: String, publicKey: Data, serial: Data, notBefore: Date,
                            sign: (Data) throws -> Data) throws -> Data {
        guard let spki = DeckCrypto.p256SPKI(x963: publicKey) else { throw CertificateError.badKey }
        guard !serial.isEmpty, serial.count <= 20 else { throw CertificateError.badSerial }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        guard let notAfter = calendar.date(byAdding: .year, value: validityYears, to: notBefore) else {
            throw CertificateError.badDate
        }
        let name = DER.sequence([DER.set([DER.sequence([
            DER.oid([2, 5, 4, 3]), DER.utf8String("deckOS \(hostID)"),
        ])])])
        let extensions = DER.explicit(3, DER.sequence([
            // basicConstraints, critical, CA:FALSE (empty SEQUENCE)
            DER.sequence([DER.oid([2, 5, 29, 19]), DER.boolean(true), DER.octetString(DER.sequence([]))]),
            // keyUsage, critical, digitalSignature
            DER.sequence([DER.oid([2, 5, 29, 15]), DER.boolean(true),
                          DER.octetString(DER.bitString(Data([0x80]), unusedBits: 7))]),
            // extKeyUsage serverAuth
            DER.sequence([DER.oid([2, 5, 29, 37]),
                          DER.octetString(DER.sequence([DER.oid([1, 3, 6, 1, 5, 5, 7, 3, 1])]))]),
        ]))
        let tbs = DER.sequence([
            DER.explicit(0, DER.integer(Data([2]))),     // v3
            DER.integer(serial),
            ecdsaWithSHA256,
            name,
            DER.sequence([DER.time(notBefore), DER.time(notAfter)]),
            name,
            spki,
            extensions,
        ])
        let signature = try sign(tbs)
        return DER.sequence([tbs, ecdsaWithSHA256, DER.bitString(signature, unusedBits: 0)])
    }

    public enum CertificateError: Error, Equatable, Sendable {
        case badKey, badSerial, badDate
    }

    /// AlgorithmIdentifier ecdsa-with-SHA256 (1.2.840.10045.4.3.2), no parameters.
    static let ecdsaWithSHA256 = DER.sequence([DER.oid([1, 2, 840, 10045, 4, 3, 2])])
}

/// The few DER encoders the certificate needs (X.690).
enum DER {
    static func tlv(_ tag: UInt8, _ value: Data) -> Data {
        var out = Data([tag])
        let n = value.count
        if n < 0x80 {
            out.append(UInt8(n))
        } else {
            var len: [UInt8] = []
            var m = n
            while m > 0 { len.insert(UInt8(m & 0xff), at: 0); m >>= 8 }
            out.append(0x80 | UInt8(len.count))
            out.append(contentsOf: len)
        }
        return out + value
    }

    static func sequence(_ items: [Data]) -> Data { tlv(0x30, items.reduce(Data(), +)) }
    static func set(_ items: [Data]) -> Data { tlv(0x31, items.reduce(Data(), +)) }
    static func explicit(_ n: UInt8, _ inner: Data) -> Data { tlv(0xa0 | n, inner) }
    static func boolean(_ b: Bool) -> Data { tlv(0x01, Data([b ? 0xff : 0x00])) }
    static func octetString(_ d: Data) -> Data { tlv(0x04, d) }
    static func utf8String(_ s: String) -> Data { tlv(0x0c, Data(s.utf8)) }

    static func bitString(_ d: Data, unusedBits: UInt8) -> Data { tlv(0x03, Data([unusedBits]) + d) }

    /// Unsigned big-endian magnitude as a positive INTEGER (minimal encoding).
    static func integer(_ magnitude: Data) -> Data {
        var bytes = Array(magnitude.drop(while: { $0 == 0 }))
        if bytes.isEmpty { bytes = [0] }
        if bytes[0] & 0x80 != 0 { bytes.insert(0, at: 0) }
        return tlv(0x02, Data(bytes))
    }

    static func oid(_ arcs: [UInt]) -> Data {
        var out = Data([UInt8(arcs[0] * 40 + arcs[1])])
        for arc in arcs.dropFirst(2) {
            var chunk: [UInt8] = [UInt8(arc & 0x7f)]
            var v = arc >> 7
            while v > 0 { chunk.insert(UInt8(v & 0x7f) | 0x80, at: 0); v >>= 7 }
            out.append(contentsOf: chunk)
        }
        return tlv(0x06, out)
    }

    /// UTCTime before 2050, GeneralizedTime from 2050 (RFC 5280 4.1.2.5).
    static func time(_ date: Date) -> Data {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy"
        let year = Int(f.string(from: date)) ?? 0
        if year < 2050 {
            f.dateFormat = "yyMMddHHmmss'Z'"
            return tlv(0x17, Data(f.string(from: date).utf8))
        }
        f.dateFormat = "yyyyMMddHHmmss'Z'"
        return tlv(0x18, Data(f.string(from: date).utf8))
    }
}
