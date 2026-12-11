import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// MARK: - OBS Studio over obs-websocket 5 (security.md 5.12, config.md "OBS Studio")

/// What an `obs.*` key does. Scene and input names come from the Mac's config (K2, K3).
public enum OBSAction: Equatable, Sendable {
    case scene(String)
    case record
    case recordPause
    case stream
    case virtualCam
    case inputMute(String)
}

/// obs-websocket protocol pieces DeckHost needs. The protocol is documented at
/// github.com/obsproject/obs-websocket (docs/generated/protocol.md, RPC version 1).
public enum OBSProtocol {
    public static let defaultPort = 4455
    /// RPC version DeckHost speaks.
    public static let rpcVersion = 1
    /// General (1), Scenes (4), Inputs (8), Outputs (64).
    public static let eventSubscriptions = 1 | 4 | 8 | 64
    /// A message from OBS larger than this closes the connection (security.md 5.12).
    public static let maxMessageBytes = 1024 * 1024

    public static let offBadge = "OBS kapalı"
    public static let passwordBadge = "Parola"

    /// `authentication` of `Identify`: base64(sha256(base64(sha256(password + salt)) + challenge)).
    public static func authResponse(password: String, salt: String, challenge: String) -> String {
        let secret = Data(SHA256.hash(data: Data((password + salt).utf8))).base64EncodedString()
        return Data(SHA256.hash(data: Data((secret + challenge).utf8))).base64EncodedString()
    }

    /// Scene and input names in config: 1...256 bytes, no control characters (security.md 5.12).
    public static func isValidName(_ name: String) -> Bool {
        (1...256).contains(name.utf8.count)
            && !name.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }

    /// Requests DeckHost may send; nothing else is ever built (security.md 5.12).
    public static let allowedRequests: Set<String> = [
        "SetCurrentProgramScene", "ToggleRecord", "ToggleRecordPause", "ToggleStream", "ToggleVirtualCam",
        "ToggleInputMute", "GetCurrentProgramScene", "GetRecordStatus", "GetStreamStatus",
        "GetVirtualCamStatus", "GetInputMute",
    ]

    /// `Identify` (op 1).
    public static func identify(authentication: String?) -> Data {
        var d: [String: Any] = ["rpcVersion": rpcVersion, "eventSubscriptions": eventSubscriptions]
        if let authentication { d["authentication"] = authentication }
        return json(["op": 1, "d": d])
    }

    /// `Request` (op 6). Nil for a request type outside `allowedRequests`.
    public static func request(_ type: String, id: String, data: [String: String] = [:]) -> Data? {
        guard allowedRequests.contains(type) else { return nil }
        var d: [String: Any] = ["requestType": type, "requestId": id]
        if !data.isEmpty { d["requestData"] = data }
        return json(["op": 6, "d": d])
    }

    /// The request a key press sends.
    public static func request(for action: OBSAction) -> (type: String, data: [String: String]) {
        switch action {
        case .scene(let name): return ("SetCurrentProgramScene", ["sceneName": name])
        case .record: return ("ToggleRecord", [:])
        case .recordPause: return ("ToggleRecordPause", [:])
        case .stream: return ("ToggleStream", [:])
        case .virtualCam: return ("ToggleVirtualCam", [:])
        case .inputMute(let name): return ("ToggleInputMute", ["inputName": name])
        }
    }

    /// Requests that read the state the config's keys show, sent after `Identified`.
    public static func statusRequests(for actions: [OBSAction]) -> [(type: String, data: [String: String])] {
        var out: [(String, [String: String])] = []
        var seen = Set<String>()
        func add(_ type: String, _ data: [String: String] = [:]) {
            let key = type + "|" + data.values.sorted().joined(separator: "|")
            if seen.insert(key).inserted { out.append((type, data)) }
        }
        for action in actions {
            switch action {
            case .scene: add("GetCurrentProgramScene")
            case .record, .recordPause: add("GetRecordStatus")
            case .stream: add("GetStreamStatus")
            case .virtualCam: add("GetVirtualCamStatus")
            case .inputMute(let name): add("GetInputMute", ["inputName": name])
            }
        }
        return out
    }

    private static func json(_ object: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
    }
}

/// One message from OBS, read with typed fields only (security.md 5.12). Unknown ops and events
/// become `.other`.
public enum OBSMessage: Equatable, Sendable {
    /// op 0. `challenge`/`salt` are nil when OBS has authentication off.
    case hello(rpcVersion: Int, challenge: String?, salt: String?)
    /// op 2.
    case identified
    /// op 5, only the events DeckHost follows.
    case event(OBSEvent)
    /// op 7. `data` holds only the fields DeckHost reads.
    case response(type: String, id: String, ok: Bool, data: OBSResponseData)
    case other

    public static func parse(_ data: Data) -> OBSMessage? {
        guard data.count <= OBSProtocol.maxMessageBytes,
              let root = try? JSONDecoder().decode(Envelope.self, from: data) else { return nil }
        switch root.op {
        case 0:
            guard let rpc = root.d.rpcVersion else { return nil }
            return .hello(rpcVersion: rpc, challenge: root.d.authentication?.challenge,
                          salt: root.d.authentication?.salt)
        case 2:
            return .identified
        case 5:
            guard let type = root.d.eventType else { return nil }
            return OBSEvent.make(type: type, data: root.d.eventData ?? Fields()).map(OBSMessage.event) ?? .other
        case 7:
            guard let type = root.d.requestType, let id = root.d.requestId,
                  let ok = root.d.requestStatus?.result else { return nil }
            return .response(type: type, id: id, ok: ok, data: OBSResponseData(root.d.responseData ?? Fields()))
        default:
            return .other
        }
    }

    struct Envelope: Decodable {
        var op: Int
        var d: Body
    }

    struct Body: Decodable {
        var rpcVersion: Int?
        var authentication: Auth?
        var eventType: String?
        var eventData: Fields?
        var requestType: String?
        var requestId: String?
        var requestStatus: Status?
        var responseData: Fields?
    }

    struct Auth: Decodable {
        var challenge: String?
        var salt: String?
    }

    struct Status: Decodable {
        var result: Bool?
    }

    /// The few event/response fields DeckHost reads; anything else in `eventData` is skipped.
    struct Fields: Decodable {
        var sceneName: String?
        var currentProgramSceneName: String?
        var inputName: String?
        var inputMuted: Bool?
        var outputActive: Bool?
        var outputPaused: Bool?
        var outputState: String?

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            // A field of the wrong type is dropped, not an error.
            sceneName = try? c.decodeIfPresent(String.self, forKey: .sceneName)
            currentProgramSceneName = try? c.decodeIfPresent(String.self, forKey: .currentProgramSceneName)
            inputName = try? c.decodeIfPresent(String.self, forKey: .inputName)
            inputMuted = try? c.decodeIfPresent(Bool.self, forKey: .inputMuted)
            outputActive = try? c.decodeIfPresent(Bool.self, forKey: .outputActive)
            outputPaused = try? c.decodeIfPresent(Bool.self, forKey: .outputPaused)
            outputState = try? c.decodeIfPresent(String.self, forKey: .outputState)
        }

        enum CodingKeys: String, CodingKey {
            case sceneName, currentProgramSceneName, inputName, inputMuted, outputActive, outputPaused,
                 outputState
        }
    }
}

/// Fields of a request response DeckHost reads.
public struct OBSResponseData: Equatable, Sendable {
    public var currentProgramSceneName: String?
    public var inputMuted: Bool?
    public var outputActive: Bool?
    public var outputPaused: Bool?

    init(_ f: OBSMessage.Fields) {
        currentProgramSceneName = f.currentProgramSceneName
        inputMuted = f.inputMuted
        outputActive = f.outputActive
        outputPaused = f.outputPaused
    }

    public init(currentProgramSceneName: String? = nil, inputMuted: Bool? = nil, outputActive: Bool? = nil,
                outputPaused: Bool? = nil) {
        self.currentProgramSceneName = currentProgramSceneName
        self.inputMuted = inputMuted
        self.outputActive = outputActive
        self.outputPaused = outputPaused
    }
}

/// Events that change what keys show.
public enum OBSEvent: Equatable, Sendable {
    case programScene(String)
    /// `paused` is nil when the event does not say.
    case record(active: Bool, paused: Bool?)
    case stream(active: Bool)
    case virtualCam(active: Bool)
    case inputMute(name: String, muted: Bool)

    static func make(type: String, data f: OBSMessage.Fields) -> OBSEvent? {
        switch type {
        case "CurrentProgramSceneChanged": return f.sceneName.map(OBSEvent.programScene)
        case "RecordStateChanged":
            guard let active = f.outputActive else { return nil }
            switch f.outputState {
            case "OBS_WEBSOCKET_OUTPUT_PAUSED": return .record(active: active, paused: true)
            case "OBS_WEBSOCKET_OUTPUT_RESUMED", "OBS_WEBSOCKET_OUTPUT_STARTED",
                 "OBS_WEBSOCKET_OUTPUT_STOPPED": return .record(active: active, paused: false)
            default: return .record(active: active, paused: nil)
            }
        case "StreamStateChanged": return f.outputActive.map { .stream(active: $0) }
        case "VirtualcamStateChanged": return f.outputActive.map { .virtualCam(active: $0) }
        case "InputMuteStateChanged":
            guard let name = f.inputName, let muted = f.inputMuted else { return nil }
            return .inputMute(name: name, muted: muted)
        default: return nil
        }
    }
}

/// What DeckHost knows about OBS; `obs.*` keys follow it (protocol.md 7.6 `active`).
public struct OBSState: Equatable, Sendable {
    public enum Connection: Equatable, Sendable {
        /// OBS not running, or no `obs.*` key in config.
        case closed
        /// OBS refused the password, or one is needed and none is stored.
        case badPassword
        case connected
    }

    public var connection: Connection = .closed
    public var programScene: String?
    public var recording = false
    public var recordPaused = false
    public var streaming = false
    public var virtualCam = false
    /// Mute state by input name, only for inputs the config names.
    public var mutedInputs: [String: Bool] = [:]

    public init() {}

    public mutating func apply(_ event: OBSEvent) {
        switch event {
        case .programScene(let name): programScene = name
        case .record(let active, let paused):
            recording = active
            if let paused { recordPaused = paused }
            if !active { recordPaused = false }
        case .stream(let active): streaming = active
        case .virtualCam(let active): virtualCam = active
        case .inputMute(let name, let muted):
            // Only names DeckHost asked about are kept, so OBS cannot fill memory.
            if mutedInputs[name] != nil { mutedInputs[name] = muted }
        }
    }

    /// A status response after `Identified`. `input` is the name a `GetInputMute` asked for.
    public mutating func apply(response type: String, data: OBSResponseData, input: String? = nil) {
        switch type {
        case "GetCurrentProgramScene": programScene = data.currentProgramSceneName ?? programScene
        case "GetRecordStatus":
            recording = data.outputActive ?? recording
            recordPaused = recording && (data.outputPaused ?? false)
        case "GetStreamStatus": streaming = data.outputActive ?? streaming
        case "GetVirtualCamStatus": virtualCam = data.outputActive ?? virtualCam
        case "GetInputMute":
            if let input, let muted = data.inputMuted { mutedInputs[input] = muted }
        default: break
        }
    }

    /// Clears everything OBS told us, keeping `connection`.
    public mutating func reset() {
        let c = connection
        self = OBSState()
        connection = c
    }

    /// What an `obs.*` key shows: usable, highlighted, badge (config.md "OBS Studio").
    public func display(for action: OBSAction) -> (available: Bool, active: Bool, badge: String?) {
        switch connection {
        case .closed: return (false, false, OBSProtocol.offBadge)
        case .badPassword: return (false, false, OBSProtocol.passwordBadge)
        case .connected: break
        }
        switch action {
        case .scene(let name):
            let on = programScene == name
            return (true, on, on ? "Canlı" : nil)
        case .record: return (true, recording, recording ? (recordPaused ? "Duraklatıldı" : "Kayıtta") : nil)
        case .recordPause: return (recording, recordPaused, recordPaused ? "Duraklatıldı" : nil)
        case .stream: return (true, streaming, streaming ? "Yayında" : nil)
        case .virtualCam: return (true, virtualCam, virtualCam ? "Açık" : nil)
        case .inputMute(let name):
            let muted = mutedInputs[name] == true
            return (true, muted, muted ? "Sessiz" : nil)
        }
    }
}
