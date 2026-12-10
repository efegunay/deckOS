import XCTest
@testable import DeckCore
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// The host's self-signed certificate (security.md 4.1): well-formed DER, signed by the host
/// key, and its SPKI gives the fingerprint the QR carries.
final class HostCertificateTests: XCTestCase {
    /// Minimal DER reader: returns (tag, value, total length) of the element at `offset`.
    private func element(_ d: Data, at offset: Int) -> (tag: UInt8, value: Data, end: Int)? {
        let b = Array(d)
        guard offset + 2 <= b.count else { return nil }
        let tag = b[offset]
        var len = Int(b[offset + 1])
        var p = offset + 2
        if len & 0x80 != 0 {
            let n = len & 0x7f
            guard n <= 4, p + n <= b.count else { return nil }
            len = b[p..<(p + n)].reduce(0) { $0 << 8 | Int($1) }
            p += n
        }
        guard p + len <= b.count else { return nil }
        return (tag, Data(b[p..<(p + len)]), p + len)
    }

    private func children(_ d: Data) -> [(tag: UInt8, value: Data, raw: Data)] {
        var out: [(UInt8, Data, Data)] = []
        var i = 0
        while i < d.count, let e = element(d, at: i) {
            out.append((e.tag, e.value, Data(Array(d)[i..<e.end])))
            i = e.end
        }
        return out
    }

    func testCertificateIsSignedAndCarriesTheKey() throws {
        let key = P256.Signing.PrivateKey()
        let hostID = DeckCrypto.newHostID()
        let notBefore = Date(timeIntervalSince1970: 1_765_000_000)
        let der = try HostCertificate.make(hostID: hostID, publicKey: key.publicKey.x963Representation,
                                           serial: Data([0x80] + (1...15).map { UInt8($0) }), notBefore: notBefore) {
            try key.signature(for: $0).derRepresentation
        }
        let cert = try XCTUnwrap(element(der, at: 0))
        XCTAssertEqual(cert.tag, 0x30)
        XCTAssertEqual(cert.end, der.count, "no trailing bytes")
        let parts = children(cert.value)
        XCTAssertEqual(parts.count, 3)
        let tbs = parts[0]
        XCTAssertEqual(parts[1].raw, HostCertificate.ecdsaWithSHA256)
        XCTAssertEqual(parts[2].tag, 0x03)
        XCTAssertEqual(parts[2].value.first, 0, "no unused bits")
        let sig = try P256.Signing.ECDSASignature(derRepresentation: parts[2].value.dropFirst())
        XCTAssertTrue(key.publicKey.isValidSignature(sig, for: tbs.raw))

        let fields = children(tbs.value)
        XCTAssertEqual(fields.count, 8)
        XCTAssertEqual(fields[0].raw, Data([0xa0, 0x03, 0x02, 0x01, 0x02]), "v3")
        XCTAssertEqual(fields[1].value.first, 0, "serial with high bit set gets a leading zero")
        XCTAssertEqual(fields[3].raw, fields[5].raw, "self-signed: issuer == subject")
        XCTAssertTrue(String(decoding: fields[3].raw, as: UTF8.self).contains("deckOS \(hostID)"))
        XCTAssertEqual(fields[6].raw, key.publicKey.derRepresentation)
        XCTAssertEqual(DeckCrypto.fingerprint(spki: fields[6].raw),
                       DeckCrypto.fingerprint(p256X963: key.publicKey.x963Representation))
        // Validity: UTCTime 10 years apart.
        let validity = children(fields[4].value)
        XCTAssertEqual(validity.map(\.tag), [0x17, 0x17])
        XCTAssertEqual(String(decoding: validity[0].value, as: UTF8.self), "251206054640Z")
        XCTAssertEqual(String(decoding: validity[1].value, as: UTF8.self), "351206054640Z")
    }

    func testRejectsBadInputs() {
        XCTAssertThrowsError(try HostCertificate.make(hostID: "h", publicKey: Data([4, 1]), serial: Data([1]),
                                                      notBefore: Date()) { $0 })
        let key = P256.Signing.PrivateKey().publicKey.x963Representation
        XCTAssertThrowsError(try HostCertificate.make(hostID: "h", publicKey: key, serial: Data(),
                                                      notBefore: Date()) { $0 })
    }

    func testDERTimeSwitchesToGeneralizedTimeIn2050() {
        XCTAssertEqual(DER.time(Date(timeIntervalSince1970: 2_524_608_000)).first, 0x18) // 2050-01-01
        XCTAssertEqual(DER.time(Date(timeIntervalSince1970: 2_524_607_999)).first, 0x17)
    }
}
