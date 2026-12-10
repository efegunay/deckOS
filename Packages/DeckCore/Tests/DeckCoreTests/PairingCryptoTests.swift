import XCTest
@testable import DeckCore
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// Test vectors and rules for security.md 4 (pairing, auth, fingerprints). The expected values
/// were computed independently (Python hmac/hashlib) from the definitions in security.md.
final class PairingCryptoTests: XCTestCase {
    let hostID = String(repeating: "a", count: 26)
    let pk = Data([4] + (1...64).map { UInt8($0) })
    let cb = Data((0x20..<0x40).map { UInt8($0) })
    let nonce = Data((0x40..<0x60).map { UInt8($0) })

    private func sha256hex(_ d: Data) -> String {
        SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined()
    }

    // security.md 4.2 step 5: enc(x) = 4-byte big-endian length + bytes.
    func testEncVector() {
        XCTAssertEqual(Transcript.enc("ab"), Data([0, 0, 0, 2, 0x61, 0x62]))
        XCTAssertEqual(Transcript.enc(Data()), Data([0, 0, 0, 0]))
    }

    func testTranscriptVectors() {
        let tPair = Transcript.pair(hostID: hostID, publicKey: pk, channelBinding: cb)
        XCTAssertEqual(tPair.count, 153)
        XCTAssertEqual(sha256hex(tPair), "83aa04cdd182632dc795a0dc1f74ae91b3f3dfdcb929bec95116bc98c35f274e")
        let tAuth = Transcript.auth(hostID: hostID, nonce: nonce, channelBinding: cb)
        XCTAssertEqual(tAuth.count, 120)
        XCTAssertEqual(sha256hex(tAuth), "51f92c84b2442980d3d8c07833920545ae4d3a30e1d2eb20d2e702acfc4a8b48")
    }

    func testProofSASAndDeviceIDVectors() {
        let tPair = Transcript.pair(hostID: hostID, publicKey: pk, channelBinding: cb)
        let secret = Data(repeating: 0x11, count: 32)
        let proof = DeckCrypto.pairingProof(secret: secret, transcript: tPair)
        XCTAssertEqual(Base64URL.encode(proof), "P7nNOnQN8r_nA3bF_dOr2YSdx-OpeBOWFcKz5MJ_ih8")
        XCTAssertTrue(DeckCrypto.isValidPairingProof(proof, secret: secret, transcript: tPair))
        var bad = proof
        bad[0] ^= 1
        XCTAssertFalse(DeckCrypto.isValidPairingProof(bad, secret: secret, transcript: tPair))
        XCTAssertEqual(DeckCrypto.sasCode(channelBinding: cb), "224849")
        XCTAssertEqual(DeckCrypto.deviceID(publicKey: pk), "DtOmq5V_9vWaljCkc9MafQT8tGVIuJAWGWmAx-llhPY")
    }

    func testSASIsSixDigitsWithLeadingZeros() {
        for _ in 0..<50 {
            let code = DeckCrypto.sasCode(channelBinding: DeckCrypto.randomBytes(32))
            XCTAssertEqual(code.count, 6)
            XCTAssertTrue(code.allSatisfy(\.isNumber))
        }
    }

    func testSignatureRoundTripAndRejection() throws {
        let signer = SoftwareDeviceSigner()
        let msg = Data("hello".utf8)
        let sig = try signer.sign(msg)
        XCTAssertEqual(sig.count, 64)
        XCTAssertTrue(DeckCrypto.verify(signature: sig, of: msg, publicKey: signer.publicKey))
        XCTAssertFalse(DeckCrypto.verify(signature: sig, of: Data("hellp".utf8), publicKey: signer.publicKey))
        XCTAssertFalse(DeckCrypto.verify(signature: sig, of: msg, publicKey: SoftwareDeviceSigner().publicKey))
        XCTAssertFalse(DeckCrypto.verify(signature: sig.prefix(63), of: msg, publicKey: signer.publicKey))
        // Not a point on the curve.
        XCTAssertFalse(DeckCrypto.verify(signature: sig, of: msg, publicKey: pk))
    }

    // protocol.md 4: fingerprint = SHA-256 of the SPKI; our prefix must match the real DER.
    func testSPKIMatchesCryptoKitDER() throws {
        let key = P256.Signing.PrivateKey().publicKey
        XCTAssertEqual(DeckCrypto.p256SPKI(x963: key.x963Representation), key.derRepresentation)
        XCTAssertEqual(DeckCrypto.fingerprint(p256X963: key.x963Representation),
                       Base64URL.encode(Data(SHA256.hash(data: key.derRepresentation))))
        XCTAssertNil(DeckCrypto.p256SPKI(x963: pk))
    }

    func testBase64URLIsStrict() {
        let d = Data([0xfb, 0xff, 0xbf])
        XCTAssertEqual(Base64URL.encode(d), "-_-_")
        XCTAssertEqual(Base64URL.decode("-_-_"), d)
        XCTAssertEqual(Base64URL.decode("YQ"), Data("a".utf8))
        XCTAssertNil(Base64URL.decode("YQ=="))   // padding
        XCTAssertNil(Base64URL.decode("+/+/"))   // non-URL alphabet
        XCTAssertNil(Base64URL.decode("YR"))     // non-canonical trailing bits
        XCTAssertNil(Base64URL.decode("Y"))
        XCTAssertEqual(Base64URL.decode(""), Data())
    }

    func testBase32AndHostID() {
        XCTAssertEqual(Base32.encode(Data(0..<16)), "aaaqeayeaudaocajbifqydiob4")
        XCTAssertEqual(Base32.decode("aaaqeayeaudaocajbifqydiob4"), Data(0..<16))
        XCTAssertNil(Base32.decode("aaaqeayeaudaocajbifqydiob5"))  // non-zero padding bits
        XCTAssertNil(Base32.decode("AAAQEAYEAUDAOCAJBIFQYDIOB4"))  // uppercase
        let id = DeckCrypto.newHostID()
        XCTAssertTrue(DeckCrypto.isValidHostID(id))
        XCTAssertNotEqual(id, DeckCrypto.newHostID())
        XCTAssertFalse(DeckCrypto.isValidHostID("abc"))
    }

    func testConstantTimeEquals() {
        XCTAssertTrue(DeckCrypto.constantTimeEquals(Data([1, 2]), Data([1, 2])))
        XCTAssertFalse(DeckCrypto.constantTimeEquals(Data([1, 2]), Data([1, 3])))
        XCTAssertFalse(DeckCrypto.constantTimeEquals(Data([1]), Data([1, 2])))
    }

    // MARK: QR invite (security.md 4.2 step 2)

    func makeInvite() -> PairingInvite {
        PairingInvite(hostID: DeckCrypto.newHostID(), fingerprint: Base64URL.encode(Data(repeating: 7, count: 32)),
                      secret: DeckCrypto.randomBytes(32), expires: 1_900_000_000, hostName: "Efe's Mac\n")
    }

    func testInviteRoundTrip() throws {
        let invite = makeInvite()
        XCTAssertEqual(invite.hostName, "Efe's Mac")
        let parsed = try PairingInvite.parse(invite.uri)
        XCTAssertEqual(parsed, invite)
        XCTAssertTrue(invite.uri.hasPrefix("deckos://pair?v=1&hid="))
        // Unknown parameters (a future `a=`) are ignored.
        XCTAssertEqual(try PairingInvite.parse(invite.uri + "&a=mac.example.ts.net"), invite)
    }

    func testInviteRejectsBadFields() {
        let good = makeInvite().uri
        func assertBad(_ uri: String, _ expected: PairingInvite.ParseError, line: UInt = #line) {
            XCTAssertThrowsError(try PairingInvite.parse(uri), line: line) {
                XCTAssertEqual($0 as? PairingInvite.ParseError, expected, line: line)
            }
        }
        assertBad("https://example.com/pair", .notAnInvite)
        assertBad(good.replacingOccurrences(of: "v=1", with: "v=2"), .unsupportedVersion)
        assertBad(good.replacingOccurrences(of: "hid=", with: "hid=x"), .badField("hid"))
        assertBad(good.replacingOccurrences(of: "fp=", with: "fp=AA"), .badField("fp"))
        assertBad(good.replacingOccurrences(of: "s=", with: "s=AA"), .badField("s"))
        assertBad(good.replacingOccurrences(of: "exp=", with: "exp=-"), .badField("exp"))
    }
}
