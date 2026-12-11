import XCTest
@testable import DeckCore

/// Values pushed by local scripts to the `push` tile (security.md 5.11, protocol.md 7.6).
final class PushTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)
    let token = PushEndpoint.encodeToken(Data(repeating: 7, count: PushEndpoint.tokenBytes))

    func request(path: String = "/v1/push/build", host: String = "127.0.0.1:4318",
                 auth: String? = nil, contentType: String = "application/json",
                 method: String = "POST", body: String = "{}") -> LocalHTTPRequest {
        var headers = ["host": host, "content-type": contentType, "content-length": "\(body.utf8.count)"]
        headers["authorization"] = auth
        return LocalHTTPRequest(method: method, path: path, headers: headers, body: Data(body.utf8))
    }

    func check(_ r: LocalHTTPRequest, names: Set<String> = ["build"]) -> Int? {
        PushEndpoint.check(r, port: 4318, token: token, configured: names)
    }

    // MARK: Endpoint checks

    func testAcceptsTokenAndConfiguredName() {
        XCTAssertNil(check(request(auth: "Bearer \(token)")))
    }

    func testHostMethodAndTypeComeFirst() {
        XCTAssertEqual(check(request(host: "evil.example:4318", auth: "Bearer \(token)")), 421,
                       "DNS rebinding (security.md 5.3)")
        XCTAssertEqual(check(request(auth: "Bearer \(token)", method: "OPTIONS")), 405)
        XCTAssertEqual(check(request(auth: "Bearer \(token)", contentType: "text/plain")), 415)
    }

    func testTokenIsCheckedBeforeTheName() {
        // Without the token nobody learns which names exist (security.md 5.11).
        XCTAssertEqual(check(request(path: "/v1/push/unknown")), 401)
        XCTAssertEqual(check(request(path: "/v1/push/unknown", auth: "Bearer wrong")), 401)
        XCTAssertEqual(check(request(auth: "bearer \(token)")), 401)
        XCTAssertEqual(PushEndpoint.check(request(auth: "Bearer \(token)"), port: 4318, token: nil,
                                          configured: ["build"]), 401, "no token file: every push refused")
        XCTAssertEqual(check(request(path: "/v1/push/unknown", auth: "Bearer \(token)")), 404)
        XCTAssertEqual(check(request(path: "/v1/push/Build", auth: "Bearer \(token)"), names: ["Build"]), 404,
                       "invalid names never match, even if configured")
        XCTAssertEqual(check(request(path: "/v1/push/build?x=1", auth: "Bearer \(token)")), 404)
        XCTAssertEqual(check(request(path: "/v1/other", auth: "Bearer \(token)")), 404)
    }

    func testBodyLimit() {
        let big = "{\"text\":\"" + String(repeating: "a", count: PushEndpoint.maxBodyBytes) + "\"}"
        XCTAssertEqual(check(request(auth: "Bearer \(token)", body: big)), 413)
    }

    func testNames() {
        XCTAssertTrue(PushEndpoint.isValidName("build-2"))
        XCTAssertTrue(PushEndpoint.isValidName(String(repeating: "a", count: 32)))
        for bad in ["", String(repeating: "a", count: 33), "Build", "a_b", "a/b", "a.b", "ç", "a b"] {
            XCTAssertFalse(PushEndpoint.isValidName(bad), bad)
        }
    }

    func testTokenFile() {
        XCTAssertFalse(token.contains("="))
        XCTAssertFalse(token.contains("+"))
        XCTAssertFalse(token.contains("/"))
        let file = PushEndpoint.authFileContents(token: token)
        XCTAssertEqual(file, "Authorization: Bearer \(token)\n")
        XCTAssertEqual(PushEndpoint.token(fromAuthFile: file), token)
        XCTAssertNil(PushEndpoint.token(fromAuthFile: "Authorization: Bearer short"))
        XCTAssertNil(PushEndpoint.token(fromAuthFile: "X: Bearer \(token)"))
        XCTAssertNil(PushEndpoint.token(fromAuthFile: "Authorization: Bearer \(token)\"; rm -rf ~"))
    }

    // MARK: Body

    func testParsesTypedFields() throws {
        let body = #"{"text":"Geçti","detail":"main · 2 dk","value":0.5,"tint":"green","ttl":60,"extra":[1]}"#
        let v = try XCTUnwrap(PushValue.parse(Data(body.utf8), now: 1000))
        XCTAssertEqual(v, PushValue(text: "Geçti", detail: "main · 2 dk", value: 0.5, tint: .green, expiresAt: 1060))
    }

    func testDropsWrongTypesAndOutOfRange() throws {
        let body = #"{"text":5,"detail":true,"value":1.5,"tint":"red","ttl":0}"#
        let v = try XCTUnwrap(PushValue.parse(Data(body.utf8), now: 0))
        XCTAssertEqual(v, PushValue())
        XCTAssertTrue(v.isEmpty)
        XCTAssertEqual(try XCTUnwrap(PushValue.parse(Data(#"{"value":true}"#.utf8), now: 0)).value, nil,
                       "a JSON boolean is not the number 1")
        XCTAssertEqual(try XCTUnwrap(PushValue.parse(Data(#"{"value":1}"#.utf8), now: 0)).value, 1)
        XCTAssertNil(try XCTUnwrap(PushValue.parse(Data(#"{"ttl":86401}"#.utf8), now: 0)).expiresAt)
    }

    func testRefusesNonObjects() {
        XCTAssertNil(PushValue.parse(Data("[]".utf8), now: 0))
        XCTAssertNil(PushValue.parse(Data("not json".utf8), now: 0))
        XCTAssertNil(PushValue.parse(Data("".utf8), now: 0))
    }

    func testCleansText() throws {
        let body = "{\"text\":\"a\\u0000b\\nc\\u202Ed\",\"detail\":\"" + String(repeating: "x", count: 60) + "\"}"
        let v = try XCTUnwrap(PushValue.parse(Data(body.utf8), now: 0))
        XCTAssertEqual(v.text, "abcd")
        XCTAssertEqual(v.detail?.count, PushValue.maxText)
        XCTAssertNil(try XCTUnwrap(PushValue.parse(Data(#"{"text":"  \n "}"#.utf8), now: 0)).text)
    }

    // MARK: Store

    func testStoreRateLimitAndClear() {
        var store = PushStore()
        for _ in 0..<PushStore.maxPerSecond {
            XCTAssertEqual(store.apply(PushValue(text: "x"), name: "a", now: 10.2), 200)
        }
        XCTAssertEqual(store.apply(PushValue(text: "y"), name: "a", now: 10.9), 429)
        XCTAssertEqual(store.value("a")?.text, "x")
        XCTAssertEqual(store.apply(PushValue(text: "y"), name: "b", now: 10.9), 200, "limit is per name")
        XCTAssertEqual(store.apply(PushValue(), name: "a", now: 11.0), 200)
        XCTAssertNil(store.value("a"), "an empty value clears")
    }

    func testStorePrunesExpiredAndUnconfigured() {
        var store = PushStore()
        _ = store.apply(PushValue(text: "x", expiresAt: 100), name: "a", now: 0)
        _ = store.apply(PushValue(text: "y"), name: "b", now: 0)
        _ = store.apply(PushValue(text: "z", expiresAt: 500), name: "c", now: 0)
        XCTAssertEqual(store.nextExpiry, 100)
        XCTAssertFalse(store.prune(now: 50, keep: ["a", "b", "c"]))
        XCTAssertTrue(store.prune(now: 100, keep: ["a", "b"]))
        XCTAssertNil(store.value("a"))
        XCTAssertNil(store.value("c"), "names no tile shows are dropped")
        XCTAssertEqual(store.value("b")?.text, "y")
        XCTAssertNil(store.nextExpiry)
    }

    // MARK: Config and tile

    func config(vpn: String = "", push: String = #""push":"build","#) -> String {
        """
        {"schemaVersion":1,"pages":[{"pageID":"p","title":"P","controls":[
          {"controlID":"t","kind":"key","col":0,"row":0,"title":"Derleme","show":"push",\(push)\(vpn)"enabled":true}]}]}
        """
    }

    func testConfigNeedsShowPushAndValidName() throws {
        let ok = try HostConfig.decode(Data(config(vpn: #""vpn":"hide","#).utf8))
        XCTAssertNoThrow(try ok.validate(grid: grid))
        XCTAssertEqual(ok.pushNames, ["build"])
        XCTAssertEqual(ok.pages[0].controls[0].vpn, .hide)
        XCTAssertEqual(try HostConfig.decode(ok.encoded()), ok)

        for bad in [config(push: ""), config(push: #""push":"Bad Name","#)] {
            let c = try HostConfig.decode(Data(bad.utf8))
            XCTAssertThrowsError(try c.validate(grid: grid)) {
                XCTAssertEqual($0 as? ConfigError, .invalidPush(controlID: "t"))
            }
        }
        let notPush = config(vpn: #""vpn":"hide","#).replacingOccurrences(of: #""show":"push""#, with: #""show":"weather""#)
        XCTAssertThrowsError(try HostConfig.decode(Data(notPush.utf8)).validate(grid: grid)) {
            XCTAssertEqual($0 as? ConfigError, .invalidPush(controlID: "t"))
        }
        XCTAssertThrowsError(try HostConfig.decode(Data(config(vpn: #""vpn":"show","#).utf8)),
                             "unknown vpn rule")
    }

    func testTileShowsValueAndHidesOverVPN() throws {
        let config = try HostConfig.decode(Data(self.config(vpn: #""vpn":"hide","#).utf8))
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config, grid: grid,
                            app: AppInfo(name: "DeckHost", version: "0", build: "0"))
        XCTAssertEqual(core.controlStates()["t"]?.subtitle, "Veri yok")
        _ = core.dashboard.pushed.apply(PushValue(text: "Geçti", detail: "main", value: 1, tint: .green),
                                        name: "build", now: 0)
        let s = try XCTUnwrap(core.controlStates()["t"])
        XCTAssertEqual(s.title, "Derleme")
        XCTAssertEqual(s.subtitle, "Geçti\nmain")
        XCTAssertEqual(s.value, 1)
        XCTAssertEqual(s.tint, .green)
        XCTAssertEqual(s.enabled, false, "display only")
        let hidden = try XCTUnwrap(core.controlStates(overVPN: true)["t"])
        XCTAssertEqual(hidden.title, "Derleme")
        XCTAssertEqual(hidden.subtitle, "Gizli")
        XCTAssertNil(hidden.value)
        XCTAssertNil(hidden.tint)
    }

    func testExpiredValueShowsNoData() {
        let v = PushValue(text: "x", expiresAt: 10)
        XCTAssertEqual(PushValue.state(v, title: "T", hidden: false, now: 9).subtitle, "x")
        XCTAssertEqual(PushValue.state(v, title: "T", hidden: false, now: 10).subtitle, "Veri yok")
        XCTAssertEqual(PushValue.state(PushValue(value: 0.42), title: "T", hidden: false, now: 0).subtitle, "%42")
    }
}
