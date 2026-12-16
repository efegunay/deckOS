import Foundation

// MARK: - Mixr local API wire format (protocol.md 9)

/// Constants of Mixr's local control API (protocol.md 9, security.md 8). DeckHost is the client.
public enum MixrAPI {
    public static let version = 1
    /// Longest line either side accepts, newline included.
    public static let maxLineBytes = 64 * 1024
    /// Reconnect interval while Mixr is not running (protocol.md 9.1).
    public static let retrySeconds: Double = 5
    /// Badge on Mixr controls while Mixr is not running (protocol.md 9.1).
    public static let offBadge = "Mixr off"
    /// Badge on app controls whose app is not playing audio (protocol.md 9.2).
    public static let notPlayingBadge = "Not playing"
    /// Badge on mute controls while muted.
    public static let mutedBadge = "Muted"
    /// Badge on a push-to-talk key while the microphone is open.
    public static let talkingBadge = "On"
    /// Push-to-talk lease DeckHost asks for, and how often it renews it while the key is held
    /// (protocol.md 9.2 `holdSeconds`). Mixr mutes again if renewals stop (security.md 8).
    public static let talkLeaseSeconds = 3.0
    public static let talkRenewSeconds = 1.0
    /// Spectrum lease DeckHost asks for while an iPad shows FL Studio's spectrum, and how often it
    /// renews it (protocol.md 9.2 `spectrum.start`). Mixr stops the tap if renewals stop.
    public static let spectrumLeaseSeconds = 4.0
    public static let spectrumRenewSeconds = 2.0
    /// Bands in a `spectrum.frame`; any other count is dropped.
    public static let spectrumBands = 48
    /// Volume change per rotary detent when the action has no `step` (protocol.md 9.4).
    public static let defaultRotaryStep = 0.02

    /// Path relative to the user's home folder.
    public static let socketPathInHome = "Library/Application Support/Mixr/control.sock"
}

/// One app playing audio, as Mixr reports it.
public struct MixrApp: Codable, Equatable, Sendable {
    /// Mixr's app ID: the bundle ID when known, otherwise `pid:<n>`.
    public var appID: String
    public var name: String
    public var bundleID: String?
    /// 0...1, 1 is the app's own level.
    public var volume: Double
    public var muted: Bool
    public var outputUID: String?

    public init(appID: String, name: String, bundleID: String? = nil, volume: Double, muted: Bool,
                outputUID: String? = nil) {
        self.appID = appID
        self.name = name
        self.bundleID = bundleID
        self.volume = volume
        self.muted = muted
        self.outputUID = outputUID
    }
}

/// The system default output, as Mixr reports it.
public struct MixrOutput: Codable, Equatable, Sendable {
    public var name: String?
    /// nil when there is no output or it has no volume control.
    public var volume: Double?
    public var muted: Bool
    public var canSetVolume: Bool
    public var canMute: Bool

    public init(name: String? = nil, volume: Double? = nil, muted: Bool = false, canSetVolume: Bool = false,
                canMute: Bool = false) {
        self.name = name
        self.volume = volume
        self.muted = muted
        self.canSetVolume = canSetVolume
        self.canMute = canMute
    }
}

public struct MixrDevice: Codable, Equatable, Sendable {
    public var uid: String
    public var name: String

    public init(uid: String, name: String) {
        self.uid = uid
        self.name = name
    }
}

/// The Mac's default microphone, as Mixr reports it (protocol.md 9.2 `input.*`).
public struct MixrInput: Codable, Equatable, Sendable {
    public var name: String?
    public var muted: Bool
    /// The device has a settable input mute.
    public var canMute: Bool
    /// A push-to-talk hold keeps it open now.
    public var held: Bool

    public init(name: String? = nil, muted: Bool = false, canMute: Bool = false, held: Bool = false) {
        self.name = name
        self.muted = muted
        self.canMute = canMute
        self.held = held
    }
}

public enum MixrTopic: String, Codable, Sendable, CaseIterable {
    case apps, output, devices
    /// Only for a Mixr that answered `input.get`: an older Mixr refuses unknown topics, so it is
    /// left out of `allCases` (protocol.md 9.2, 9.3).
    case input

    /// The topics every Mixr with API version 1 knows.
    public static var allCases: [MixrTopic] { [.apps, .output, .devices] }
}

/// A request DeckHost sends to Mixr. Every value comes from the Mac's config or is a clamped
/// number from a fader/rotary; nothing from the network is passed as text (security.md K3).
public enum MixrRequest: Equatable, Sendable {
    case hello(client: String)
    case appsList
    case outputGet
    case devicesList
    case subscribe([MixrTopic])
    case appSetVolume(appID: String, volume: Double)
    case appSetMuted(appID: String, muted: Bool)
    case appSetOutput(appID: String, outputUID: String?)
    case outputSetVolume(Double)
    case outputSetMuted(Bool)
    case inputGet
    /// `holdSeconds` only with `muted == false`: a push-to-talk lease (protocol.md 9.2).
    /// `holdID` names the press: renewals repeat it, each new press sends a larger one, so a
    /// press Mixr already ended never reopens the microphone (protocol.md 9.2, security.md 8).
    case inputSetMuted(muted: Bool, holdSeconds: Double?, holdID: Int? = nil)
    /// Starts or renews the spectrum lease on one app (`appID` from the host, never the network).
    case spectrumStart(appID: String, leaseSeconds: Double)
    case spectrumStop

    public var type: String {
        switch self {
        case .hello: return "hello"
        case .appsList: return "apps.list"
        case .outputGet: return "output.get"
        case .devicesList: return "devices.list"
        case .subscribe: return "subscribe"
        case .appSetVolume: return "app.setVolume"
        case .appSetMuted: return "app.setMuted"
        case .appSetOutput: return "app.setOutput"
        case .outputSetVolume: return "output.setVolume"
        case .outputSetMuted: return "output.setMuted"
        case .inputGet: return "input.get"
        case .inputSetMuted: return "input.setMuted"
        case .spectrumStart: return "spectrum.start"
        case .spectrumStop: return "spectrum.stop"
        }
    }

    private struct Line<Body: Encodable>: Encodable {
        var type: String
        var id: Int
        var body: Body
    }
    private struct Empty: Encodable {}
    private struct Range: Encodable { var min: Int; var max: Int }
    private struct Hello: Encodable { var api: Range; var client: String }
    private struct Topics: Encodable { var topics: [MixrTopic] }
    private struct AppVolume: Encodable { var appID: String; var volume: Double }
    private struct AppMuted: Encodable { var appID: String; var muted: Bool }
    private struct AppOutput: Encodable {
        var appID: String
        var outputUID: String?
        private enum CodingKeys: String, CodingKey { case appID, outputUID }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(appID, forKey: .appID)
            try c.encode(outputUID, forKey: .outputUID)     // `null` = system output
        }
    }
    private struct Volume: Encodable { var volume: Double }
    private struct Muted: Encodable { var muted: Bool }
    private struct InputMuted: Encodable { var muted: Bool; var holdSeconds: Double?; var holdID: Int? }
    private struct Spectrum: Encodable { var appID: String; var leaseSeconds: Double }

    /// One JSON object and a newline (protocol.md 9.1 framing).
    public func line(id: Int) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        func encode<B: Encodable>(_ body: B) -> Data {
            (try? encoder.encode(Line(type: type, id: id, body: body))) ?? Data()
        }
        var data: Data
        switch self {
        case .hello(let client):
            data = encode(Hello(api: Range(min: MixrAPI.version, max: MixrAPI.version), client: client))
        case .appsList, .outputGet, .devicesList, .inputGet, .spectrumStop: data = encode(Empty())
        case .spectrumStart(let appID, let seconds):
            data = encode(Spectrum(appID: appID, leaseSeconds: min(max(seconds, 0.5), 10)))
        case .subscribe(let topics): data = encode(Topics(topics: topics))
        case .appSetVolume(let appID, let volume):
            data = encode(AppVolume(appID: appID, volume: Self.clamped(volume)))
        case .appSetMuted(let appID, let muted): data = encode(AppMuted(appID: appID, muted: muted))
        case .appSetOutput(let appID, let uid): data = encode(AppOutput(appID: appID, outputUID: uid))
        case .outputSetVolume(let volume): data = encode(Volume(volume: Self.clamped(volume)))
        case .outputSetMuted(let muted): data = encode(Muted(muted: muted))
        case .inputSetMuted(let muted, let hold, let holdID):
            // A lease only opens the microphone and stays within Mixr's 0 < h <= 10.
            let lease = muted ? nil : hold.map {
                min(10, max(0.5, $0.isFinite ? $0 : MixrAPI.talkLeaseSeconds))
            }
            // A press id goes only with a lease and is never negative (protocol.md 9.2).
            let press = lease == nil ? nil : holdID.map { max(0, $0) }
            data = encode(InputMuted(muted: muted, holdSeconds: lease, holdID: press))
        }
        data.append(0x0A)
        return data
    }

    /// 0...1; the host never sends a non-finite value (protocol.md 6.2).
    static func clamped(_ value: Double) -> Double {
        guard value.isFinite else { return 1 }
        return min(1, max(0, value))
    }
}

/// A line Mixr sent, decoded.
public enum MixrMessage: Equatable, Sendable {
    case hello(re: Int?, api: Int)
    case apps(re: Int?, [MixrApp])
    case app(re: Int?, MixrApp)
    case output(re: Int?, MixrOutput)
    case devices(re: Int?, [MixrDevice])
    case input(re: Int?, MixrInput)
    case subscribed(re: Int?)
    case error(re: Int?, code: String)
    /// FL Studio's (or another app's) spectrum: `MixrAPI.spectrumBands` levels 0...255.
    case spectrumFrame(appID: String, levels: [Int])
    /// A well-formed line of a type this build does not use; ignored.
    case other(re: Int?)

    public var re: Int? {
        switch self {
        case .hello(let re, _), .apps(let re, _), .app(let re, _), .output(let re, _), .devices(let re, _),
             .input(let re, _), .subscribed(let re), .error(let re, _), .other(let re):
            return re
        case .spectrumFrame: return nil
        }
    }

    private struct Header: Decodable { var type: String; var re: Int? }
    private struct Envelope<B: Decodable>: Decodable { var body: B }
    private struct HelloBody: Decodable { var api: Int }
    private struct AppsBody: Decodable { var apps: [MixrApp] }
    private struct AppBody: Decodable { var app: MixrApp }
    private struct OutputBody: Decodable { var output: MixrOutput }
    private struct DevicesBody: Decodable { var devices: [MixrDevice] }
    private struct InputBody: Decodable { var input: MixrInput }
    private struct ErrorBody: Decodable { var code: String }
    private struct FrameBody: Decodable { var appID: String; var levels: [Int] }

    /// nil for a line that is not valid for its type (DeckHost then drops the connection).
    public static func decode(_ line: Data) -> MixrMessage? {
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: line) else { return nil }
        func body<B: Decodable>(_: B.Type) -> B? { (try? decoder.decode(Envelope<B>.self, from: line))?.body }
        let re = header.re
        switch header.type {
        case "hello": return body(HelloBody.self).map { .hello(re: re, api: $0.api) }
        case "apps.list", "apps.changed": return body(AppsBody.self).map { .apps(re: re, $0.apps) }
        case "app.setVolume", "app.setMuted", "app.setOutput":
            return body(AppBody.self).map { .app(re: re, $0.app) }
        case "output.get", "output.setVolume", "output.setMuted", "output.changed":
            return body(OutputBody.self).map { .output(re: re, $0.output) }
        case "devices.list", "devices.changed": return body(DevicesBody.self).map { .devices(re: re, $0.devices) }
        case "input.get", "input.setMuted", "input.changed":
            return body(InputBody.self).map { .input(re: re, $0.input) }
        case "subscribe": return .subscribed(re: re)
        case "error": return body(ErrorBody.self).map { .error(re: re, code: $0.code) }
        case "spectrum.frame":
            // Untrusted like every Mixr line: the count and the range are checked, else dropped.
            guard let b = body(FrameBody.self), b.levels.count == MixrAPI.spectrumBands,
                  b.levels.allSatisfy({ (0...255).contains($0) }) else { return .other(re: re) }
            return .spectrumFrame(appID: b.appID, levels: b.levels)
        default: return .other(re: re)
        }
    }
}

/// Splits Mixr's byte stream into lines. Returns nil once a line passes `MixrAPI.maxLineBytes`.
public struct MixrLineBuffer: Sendable {
    private var pending = Data()

    public init() {}

    public mutating func append(_ bytes: Data) -> [Data]? {
        pending.append(bytes)
        var lines: [Data] = []
        while let newline = pending.firstIndex(of: 0x0A) {
            let line = pending[pending.startIndex..<newline]
            if line.count >= MixrAPI.maxLineBytes { return nil }
            if !line.isEmpty { lines.append(Data(line)) }
            pending = Data(pending[pending.index(after: newline)...])
        }
        return pending.count >= MixrAPI.maxLineBytes ? nil : lines
    }
}

// MARK: - What DeckHost knows about Mixr

/// Mixr's state as last reported, kept by DeckHost in `HostCore.mixr`.
public struct MixrState: Equatable, Sendable {
    /// True after a successful `hello`; false while Mixr is not running.
    public var connected: Bool
    public var apps: [MixrApp]
    public var output: MixrOutput?
    public var devices: [MixrDevice]
    /// The default microphone; nil until Mixr answered `input.get` (older Mixr never does).
    public var input: MixrInput?

    public init(connected: Bool = false, apps: [MixrApp] = [], output: MixrOutput? = nil,
                devices: [MixrDevice] = [], input: MixrInput? = nil) {
        self.connected = connected
        self.apps = apps
        self.output = output
        self.devices = devices
        self.input = input
    }

    public func app(_ id: String) -> MixrApp? { apps.first { $0.appID == id } }

    /// Applies a message from Mixr (a reply or an event).
    public mutating func apply(_ message: MixrMessage) {
        switch message {
        case .apps(_, let list): apps = list
        case .app(_, let app):
            if let i = apps.firstIndex(where: { $0.appID == app.appID }) { apps[i] = app }
        case .output(_, let o): output = o
        case .devices(_, let list): devices = list
        case .input(_, let i): input = i
        case .hello, .subscribed, .error, .other, .spectrumFrame: break
        }
    }

    /// What a control bound to a Mixr action shows (protocol.md 9.3). nil for other actions.
    public func display(for action: Action) -> MixrDisplay? {
        let appID: String?
        switch action {
        case .mixrAppVolume(let id, _), .mixrAppMute(let id), .mixrAppOutput(let id, _): appID = id
        case .mixrOutputVolume, .mixrOutputMute: appID = nil
        case .mixrInputMute, .mixrInputTalk:
            guard connected else { return MixrDisplay(available: false, value: nil, badge: MixrAPI.offBadge) }
            // An older Mixr, or a microphone without a settable mute: disabled.
            guard let input, input.canMute else {
                return MixrDisplay(available: false, value: nil, badge: nil)
            }
            if case .mixrInputTalk = action {
                let talking = input.held && !input.muted
                return MixrDisplay(available: true, value: nil, badge: talking ? MixrAPI.talkingBadge : nil)
            }
            return MixrDisplay(available: true, value: nil, badge: input.muted ? MixrAPI.mutedBadge : nil)
        default: return nil
        }
        guard connected else { return MixrDisplay(available: false, value: nil, badge: MixrAPI.offBadge) }
        if let appID {
            guard let app = app(appID) else {
                return MixrDisplay(available: false, value: nil, badge: MixrAPI.notPlayingBadge)
            }
            switch action {
            case .mixrAppVolume: return MixrDisplay(available: true, value: app.volume,
                                                    badge: app.muted ? MixrAPI.mutedBadge : nil)
            case .mixrAppMute: return MixrDisplay(available: true, value: nil,
                                                  badge: app.muted ? MixrAPI.mutedBadge : nil)
            case .mixrAppOutput(_, let uid):
                // A chosen device that is not connected cannot be selected.
                let ok = uid.map { u in devices.contains { $0.uid == u } } ?? true
                return MixrDisplay(available: ok, value: nil, badge: nil)
            default: return nil
            }
        }
        guard let output else { return MixrDisplay(available: false, value: nil, badge: nil) }
        switch action {
        case .mixrOutputVolume:
            return MixrDisplay(available: output.canSetVolume, value: output.volume,
                               badge: output.muted ? MixrAPI.mutedBadge : nil)
        case .mixrOutputMute:
            return MixrDisplay(available: output.canMute, value: nil, badge: output.muted ? MixrAPI.mutedBadge : nil)
        default:
            return nil
        }
    }

    /// The request for one validated input on a Mixr control, or nil if there is nothing to
    /// do (e.g. a key `up`, Mixr off, app not playing). Keys act on `down`; faders set the
    /// value on `begin`, `change` and `end`; rotaries move the current value by `delta × step`.
    public func request(for action: Action, event: InputEvent) -> MixrRequest? {
        guard connected else { return nil }
        switch (action, event) {
        case (.mixrAppMute(let id), .key(.down)):
            return app(id).map { .appSetMuted(appID: id, muted: !$0.muted) }
        case (.mixrAppOutput(let id, let uid), .key(.down)):
            guard app(id) != nil else { return nil }
            return .appSetOutput(appID: id, outputUID: uid)
        case (.mixrAppVolume(let id, let step), _):
            guard let app = app(id),
                  let volume = Self.newValue(current: app.volume, step: step, event: event) else { return nil }
            return .appSetVolume(appID: id, volume: volume)
        case (.mixrOutputMute, .key(.down)):
            guard let output, output.canMute else { return nil }
            return .outputSetMuted(!output.muted)
        case (.mixrInputMute, .key(.down)):
            guard let input, input.canMute else { return nil }
            return .inputSetMuted(muted: !input.muted, holdSeconds: nil)
        case (.mixrOutputVolume(let step), _):
            guard let output, output.canSetVolume,
                  let volume = Self.newValue(current: output.volume ?? 0, step: step, event: event) else {
                return nil
            }
            return .outputSetVolume(volume)
        default:
            return nil
        }
    }

    /// Fader: the value itself. Rotary: current + delta × step. Key down: current + step (a key
    /// without a `step` does nothing). Results are clamped to 0...1.
    static func newValue(current: Double, step: Double?, event: InputEvent) -> Double? {
        let value: Double
        switch event {
        case .fader(_, let v): value = v
        case .rotary(let delta): value = current + Double(delta) * (step.map(abs) ?? MixrAPI.defaultRotaryStep)
        case .key(.down):
            guard let step else { return nil }
            value = current + step
        case .key: return nil
        }
        return MixrRequest.clamped(value)
    }
}

/// How a Mixr control looks right now.
public struct MixrDisplay: Equatable, Sendable {
    /// False: the control is disabled (Mixr off, app not playing, no volume control).
    public var available: Bool
    /// Fader and volume key value, 0...1.
    public var value: Double?
    public var badge: String?
}
