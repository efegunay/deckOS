import XCTest
@testable import DeckCore

/// OBS Studio keys over obs-websocket 5 (security.md 5.12, config.md "OBS Studio").
final class OBSTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)

    func testAuthResponseMatchesProtocolExample() {
        // The example in obs-websocket's protocol.md ("Creating an authentication string").
        XCTAssertEqual(OBSProtocol.authResponse(password: "supersecretpassword",
                                                salt: "lM1GncleQOaCu9lT1yeUZhFYnqhsLLP1G5lAGo3ixaI=",
                                                challenge: "+IxH4CnCiqpX1rM9scsNynZzbOe4KhDeYcTNS3PDaeY="),
                       "1Ct943GAT+6YQUUX47Ia/ncufilbe6+oD6lY+5kaCu4=")
    }

    func testConfigDecodesAndRoundTrips() throws {
        let json = """
        {"schemaVersion":1,"settings":{"obsPort":4460},"pages":[{"pageID":"p","title":"P","controls":[
          {"controlID":"a","kind":"key","col":0,"row":0,"action":{"type":"obs.scene","scene":"Kamera"}},
          {"controlID":"b","kind":"key","col":1,"row":0,"action":{"type":"obs.record"}},
          {"controlID":"c","kind":"key","col":2,"row":0,"action":{"type":"obs.recordPause"}},
          {"controlID":"d","kind":"key","col":3,"row":0,"action":{"type":"obs.stream"}},
          {"controlID":"e","kind":"key","col":4,"row":0,"action":{"type":"obs.virtualCam"}},
          {"controlID":"f","kind":"key","col":0,"row":1,"action":{"type":"obs.input.mute","input":"Mic/Aux"}}]}]}
        """
        let config = try HostConfig.decode(Data(json.utf8))
        XCTAssertNoThrow(try config.validate(grid: grid))
        XCTAssertEqual(config.obsActions, [.scene("Kamera"), .record, .recordPause, .stream, .virtualCam,
                                           .inputMute("Mic/Aux")])
        XCTAssertEqual(config.settings.effectiveOBSPort, 4460)
        XCTAssertEqual(try HostConfig.decode(config.encoded()), config)
        // The OBS port only says where on 127.0.0.1 to look: an import keeps it (security.md 5.12).
        XCTAssertEqual(config.preparedForImport().settings.obsPort, 4460)
    }

    func testBadNamesAndPortsAreRefused() throws {
        func config(_ action: String) throws -> HostConfig {
            try HostConfig.decode(Data("""
            {"schemaVersion":1,"pages":[{"pageID":"p","title":"P","controls":[
              {"controlID":"a","kind":"key","col":0,"row":0,"action":\(action)}]}]}
            """.utf8))
        }
        for bad in [#"{"type":"obs.scene","scene":""}"#, #"{"type":"obs.scene","scene":"a\nb"}"#,
                    #"{"type":"obs.input.mute","input":"\#(String(repeating: "x", count: 257))"}"#] {
            XCTAssertThrowsError(try config(bad).validate(grid: grid), bad) {
                XCTAssertEqual($0 as? ConfigError, .invalidAction(controlID: "a"))
            }
        }
        XCTAssertThrowsError(try config(#"{"type":"obs.scene"}"#), "scene is required")
        for port in [80, 70000] {
            let s = try JSONDecoder().decode(HostSettings.self, from: Data(#"{"obsPort":\#(port)}"#.utf8))
            XCTAssertNil(s.obsPort)
            XCTAssertEqual(s.effectiveOBSPort, 4455)
        }
    }

    func testOnlyAllowedRequestsAreBuilt() throws {
        XCTAssertNil(OBSProtocol.request("CallVendorRequest", id: "1"))
        XCTAssertNil(OBSProtocol.request("SetInputSettings", id: "1"))
        let data = try XCTUnwrap(OBSProtocol.request("SetCurrentProgramScene", id: "x",
                                                     data: ["sceneName": "Kamera \"1\""]))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["op"] as? Int, 6)
        let d = try XCTUnwrap(object["d"] as? [String: Any])
        XCTAssertEqual(d["requestType"] as? String, "SetCurrentProgramScene")
        XCTAssertEqual((d["requestData"] as? [String: String])?["sceneName"], "Kamera \"1\"")
        for action in [OBSAction.scene("a"), .record, .recordPause, .stream, .virtualCam, .inputMute("m")] {
            XCTAssertTrue(OBSProtocol.allowedRequests.contains(OBSProtocol.request(for: action).type))
        }
        for r in OBSProtocol.statusRequests(for: [.scene("a"), .scene("b"), .record, .recordPause,
                                                  .inputMute("m")]) {
            XCTAssertTrue(OBSProtocol.allowedRequests.contains(r.type))
        }
        XCTAssertEqual(OBSProtocol.statusRequests(for: [.scene("a"), .scene("b"), .record, .recordPause]).count, 2)
    }

    func testIdentify() throws {
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: OBSProtocol.identify(authentication: "x"))
                                   as? [String: Any])
        XCTAssertEqual(object["op"] as? Int, 1)
        let d = try XCTUnwrap(object["d"] as? [String: Any])
        XCTAssertEqual(d["rpcVersion"] as? Int, 1)
        XCTAssertEqual(d["authentication"] as? String, "x")
        XCTAssertEqual(d["eventSubscriptions"] as? Int, 77)
        let open = try XCTUnwrap(JSONSerialization.jsonObject(with: OBSProtocol.identify(authentication: nil))
                                 as? [String: Any])
        XCTAssertNil((open["d"] as? [String: Any])?["authentication"])
    }

    func testParsesMessages() {
        func parse(_ s: String) -> OBSMessage? { OBSMessage.parse(Data(s.utf8)) }
        XCTAssertEqual(parse(#"{"op":0,"d":{"obsWebSocketVersion":"5.5.0","rpcVersion":1,"authentication":{"challenge":"c","salt":"s"}}}"#),
                       .hello(rpcVersion: 1, challenge: "c", salt: "s"))
        XCTAssertEqual(parse(#"{"op":0,"d":{"rpcVersion":1}}"#), .hello(rpcVersion: 1, challenge: nil, salt: nil))
        XCTAssertEqual(parse(#"{"op":2,"d":{"negotiatedRpcVersion":1}}"#), .identified)
        XCTAssertEqual(parse(#"{"op":5,"d":{"eventType":"CurrentProgramSceneChanged","eventIntent":4,"eventData":{"sceneName":"Kamera","sceneUuid":"u"}}}"#),
                       .event(.programScene("Kamera")))
        XCTAssertEqual(parse(#"{"op":5,"d":{"eventType":"RecordStateChanged","eventData":{"outputActive":true,"outputState":"OBS_WEBSOCKET_OUTPUT_PAUSED"}}}"#),
                       .event(.record(active: true, paused: true)))
        XCTAssertEqual(parse(#"{"op":5,"d":{"eventType":"InputMuteStateChanged","eventData":{"inputName":"Mic","inputMuted":true}}}"#),
                       .event(.inputMute(name: "Mic", muted: true)))
        XCTAssertEqual(parse(#"{"op":5,"d":{"eventType":"SceneItemCreated","eventData":{}}}"#), .other)
        XCTAssertEqual(parse(#"{"op":5,"d":{"eventType":"StreamStateChanged","eventData":{"outputActive":"yes"}}}"#),
                       .other, "wrong type is dropped")
        XCTAssertEqual(parse(#"{"op":7,"d":{"requestType":"GetRecordStatus","requestId":"1","requestStatus":{"result":true,"code":100},"responseData":{"outputActive":true,"outputPaused":false,"outputPath":"/x"}}}"#),
                       .response(type: "GetRecordStatus", id: "1", ok: true,
                                 data: OBSResponseData(outputActive: true, outputPaused: false)))
        XCTAssertEqual(parse(#"{"op":9,"d":{}}"#), .other)
        XCTAssertNil(parse("not json"))
        XCTAssertNil(parse(#"{"op":7,"d":{"requestType":"x"}}"#))
        XCTAssertNil(OBSMessage.parse(Data(count: OBSProtocol.maxMessageBytes + 1)))
    }

    func testStateFollowsEventsAndResponses() {
        var s = OBSState()
        s.connection = .connected
        s.mutedInputs["Mic"] = false
        s.apply(.programScene("Kamera"))
        s.apply(.record(active: true, paused: nil))
        s.apply(.inputMute(name: "Mic", muted: true))
        s.apply(.inputMute(name: "Other", muted: true))
        XCTAssertNil(s.mutedInputs["Other"], "only inputs the config names are kept")
        XCTAssertEqual(s.display(for: .scene("Kamera")).active, true)
        XCTAssertEqual(s.display(for: .scene("Kamera")).badge, "Canlı")
        XCTAssertEqual(s.display(for: .scene("Oyun")).active, false)
        XCTAssertEqual(s.display(for: .record).badge, "Kayıtta")
        XCTAssertEqual(s.display(for: .recordPause).available, true)
        XCTAssertEqual(s.display(for: .inputMute("Mic")).active, true)
        s.apply(.record(active: true, paused: true))
        XCTAssertEqual(s.display(for: .record).badge, "Duraklatıldı")
        s.apply(.record(active: false, paused: nil))
        XCTAssertFalse(s.recordPaused)
        XCTAssertEqual(s.display(for: .recordPause).available, false, "nothing to pause")
        s.apply(response: "GetStreamStatus", data: OBSResponseData(outputActive: true))
        XCTAssertEqual(s.display(for: .stream).badge, "Yayında")
        s.apply(response: "GetInputMute", data: OBSResponseData(inputMuted: false), input: "Mic")
        XCTAssertEqual(s.display(for: .inputMute("Mic")).active, false)

        s.connection = .closed
        XCTAssertEqual(s.display(for: .record).available, false)
        XCTAssertEqual(s.display(for: .record).badge, "OBS kapalı")
        s.connection = .badPassword
        XCTAssertEqual(s.display(for: .stream).badge, "Parola")
    }

    func testHostCoreShowsActiveAndBadge() throws {
        let config = HostConfig(pages: [PageConfig(pageID: "p", title: "P", controls: [
            ControlConfig(controlID: "rec", kind: .key, col: 0, row: 0, title: "Kayıt", action: .obs(.record)),
            ControlConfig(controlID: "cam", kind: .key, col: 1, row: 0, title: "Kamera",
                          action: .obs(.scene("Kamera"))),
        ])])
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config, grid: grid,
                            app: AppInfo(name: "DeckHost", version: "0", build: "0"),
                            supportedActions: HostCore.obsActions)
        var states = core.controlStates()
        XCTAssertEqual(states["rec"]?.enabled, false)
        XCTAssertEqual(states["rec"]?.badge, "OBS kapalı")
        XCTAssertNil(states["rec"]?.active)
        var obs = OBSState()
        obs.connection = .connected
        obs.apply(.record(active: true, paused: false))
        obs.apply(.programScene("Oyun"))
        core.obs = obs
        states = core.controlStates()
        XCTAssertEqual(states["rec"]?.enabled, true)
        XCTAssertEqual(states["rec"]?.active, true)
        XCTAssertEqual(states["rec"]?.badge, "Kayıtta")
        XCTAssertNil(states["cam"]?.active)
        XCTAssertEqual(states["cam"]?.enabled, true)
    }

    func testActivePatchCoding() throws {
        let patch = ControlStatePatch(diff: ControlState(title: "A"), ControlState(title: "A", active: true))
        XCTAssertEqual(patch.active, .set(true))
        let data = try JSONEncoder().encode(patch)
        XCTAssertEqual(String(data: data, encoding: .utf8), #"{"active":true}"#)
        XCTAssertEqual(try JSONDecoder().decode(ControlStatePatch.self, from: data), patch)
        let off = ControlStatePatch(diff: ControlState(active: true), ControlState())
        XCTAssertEqual(try String(data: JSONEncoder().encode(off), encoding: .utf8), #"{"active":null}"#)
        // An older remote decodes the state without the field.
        XCTAssertEqual(ControlState(title: "A").applying(patch).active, true)
    }

    func testKeySymbols() {
        for action in [Action.obs(.scene("a")), .obs(.record), .obs(.recordPause), .obs(.stream),
                       .obs(.virtualCam), .obs(.inputMute("m"))] {
            let symbol = KeySymbols.symbol(for: action)
            XCTAssertNotNil(symbol)
            XCTAssertTrue(KeySymbols.all.contains(symbol!))
        }
        XCTAssertNotEqual(KeySymbols.symbol(for: .obs(.inputMute("m")), muted: true),
                          KeySymbols.symbol(for: .obs(.inputMute("m"))))
    }
}
