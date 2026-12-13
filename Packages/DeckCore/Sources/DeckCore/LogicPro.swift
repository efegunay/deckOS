import Foundation

// Logic Pro Mixer (config.md "Logic Pro Mixer", security.md 5.13): the dynamic page "logic" with Stereo Out
// and eight channel strips at a time (protocol.md 7.5). Logic has no script API, so deckOS is a Mackie Control
// (MCU) surface to it, on DeckHost's own "deckOS Logic" MIDI source and destination: Logic's control surface
// setup owns that pair and the "deckOS" port of FL Studio and Ableton Live stays as it is. What MCU does not
// carry (colours, full names, tempo, a Stereo Out meter) the page does not show.

/// The transport bar's keys: each press is a Mackie Control button, pressed and released.
public enum LogicTransport: Int, CaseIterable, Sendable {
    case start, rewind, forward, play, stop, record, cycle, click

    /// The MCU button. "Start" is Stop: pressed while Logic is stopped it goes to the project start.
    var note: UInt8 {
        switch self {
        case .start, .stop: return 0x5D
        case .rewind: return 0x5B
        case .forward: return 0x5C
        case .play: return 0x5E
        case .record: return 0x5F
        case .cycle: return 0x56
        case .click: return 0x59
        }
    }

    /// What VoiceOver and the "More" menu say.
    public var title: String {
        switch self {
        case .start: return "Go to Start"
        case .rewind: return "Rewind"
        case .forward: return "Forward"
        case .play: return "Play"
        case .stop: return "Stop"
        case .record: return "Record"
        case .cycle: return "Cycle"
        case .click: return "Metronome"
        }
    }
}

public enum LogicPro {
    public static let bundleID = "com.apple.logic10"
    /// Logic Pro 12 (`logic10`) and the newer Logic Pro app (Creator Studio, `mobilelogic`): either
    /// one in front opens the page.
    public static let bundleIDs = [bundleID, "com.apple.mobilelogic"]
    public static let appName = "Logic Pro"
    public static let pageTitle = "Logic Pro"
    /// The MIDI source and destination Logic's Mackie Control is set to.
    public static let portName = "deckOS Logic"
    /// Channel strips shown together, next to Stereo Out: the eight of a Mackie Control.
    public static let perGroup = 8
    /// Banks of eight the page offers keys for; Logic itself has more.
    public static let groups = 8
    /// Stereo Out is the master fader, strip 8.
    public static let master = 8
    /// Logic's 0 dB on the 0...1 fader (`MackieControl.curve`).
    public static let unity = 0.75
}

// MARK: - Mackie Control

/// The parts of the Mackie Control protocol deckOS speaks: buttons are notes on channel 1 (127 pressed, 0
/// released; from Logic 127 lit, 1 blinking, 0 off), faders are pitch bend on channels 1-9, V-Pots are relative
/// controllers, meters channel pressure, the display and the handshake SysEx with the MCU header.
public enum MackieControl {
    static let header: [UInt8] = [0x00, 0x00, 0x66, 0x14]
    static let recNote: UInt8 = 0x00
    static let soloNote: UInt8 = 0x08
    static let muteNote: UInt8 = 0x10
    static let selectNote: UInt8 = 0x18
    static let assignPanNote: UInt8 = 0x2A
    static let bankLeftNote: UInt8 = 0x2E
    static let bankRightNote: UInt8 = 0x2F
    static let touchNote: UInt8 = 0x68
    static let vPotCC: UInt8 = 0x10
    static let ringCC = 0x30
    /// The ten digits of the time display, rightmost first.
    static let timeCC = 0x40
    static let timeDigits = 10
    /// The display: two rows of 56 characters, seven per strip.
    static let lcdCommand: UInt8 = 0x12
    static let lcdSize = 112
    static let stripChars = 7
    /// What deckOS answers to Logic's device query: 7 serial bytes, 4 challenge bytes.
    static let serial: [UInt8] = Array("DECKOS1".utf8)
    static let challenge: [UInt8] = [0x01, 0x02, 0x03, 0x04]
    /// Largest SysEx accepted from Logic: a full display update and its header.
    static let maxSysEx = 4 + 2 + lcdSize

    static func note(_ flag: FLStudioSwitch, _ strip: Int) -> UInt8 {
        let first: UInt8
        switch flag {
        case .mute: first = muteNote
        case .solo: first = soloNote
        case .arm: first = recNote
        }
        return first + UInt8(strip)
    }

    /// One button press: pressed, then released.
    static func press(_ note: UInt8) -> [OutputMessage] { [.mcu([0x90, note, 0x7F]), .mcu([0x90, note, 0x00])] }

    static func sysEx(_ body: [UInt8]) -> OutputMessage { .mcu([0xF0] + header + body + [0xF7]) }

    /// Fader position of a strip (0-8), 14 bits.
    static func fader(_ strip: Int, _ value: Int) -> OutputMessage {
        let v = min(max(value, 0), 0x3FFF)
        return .mcu([0xE0 | UInt8(strip), UInt8(v & 0x7F), UInt8(v >> 7)])
    }

    static func touch(_ strip: Int, _ on: Bool) -> OutputMessage {
        .mcu([0x90, touchNote + UInt8(strip), on ? 0x7F : 0x00])
    }

    /// V-Pot turns: at most 15 steps a message, bit 6 counter-clockwise.
    static func turn(_ strip: Int, by steps: Int) -> [OutputMessage] {
        var left = steps, messages: [OutputMessage] = []
        while left != 0 {
            let n = min(abs(left), 15)
            messages.append(.mcu([0xB0, vPotCC + UInt8(strip), UInt8(n) | (left < 0 ? 0x40 : 0)]))
            left -= left < 0 ? -n : n
        }
        return messages
    }

    /// Fader position (0...1) and dB on Logic's fader: +6 dB at the top, 0 dB at three quarters. Points between
    /// are joined by straight lines; position 0 is -∞. Taken from Logic's fader scale, to be measured on Logic.
    static let curve: [(position: Double, db: Double)] = [
        (0.0, -96), (0.068, -40), (0.246, -24), (0.46, -12), (0.596, -6), (0.75, 0), (1.0, 6),
    ]

    static func decibels(_ position: Double) -> Double? {
        guard position > 0 else { return nil }
        let p = min(position, 1)
        for (a, b) in zip(curve, curve.dropFirst()) where p <= b.position {
            return a.db + (b.db - a.db) * (p - a.position) / (b.position - a.position)
        }
        return curve.last!.db
    }

    /// `-3.2`, `0.0`, `+1.5`, `-∞`.
    static func dbText(_ db: Double?) -> String {
        guard let db else { return "-\u{221E}" }
        let tenths = Int((db * 10).rounded())
        if tenths == 0 { return "0.0" }
        return String(format: tenths > 0 ? "+%.1f" : "%.1f", Double(tenths) / 10)
    }

    /// dB of each meter step (1-12) as a Mackie Control shows it; 0 is below -60.
    static let meterDB: [Double] = [-60, -50, -40, -30, -20, -14, -10, -8, -6, -4, -2, 0]
}

// MARK: - What Logic sends

/// What Logic sends to its Mackie Control. Any app on the Mac can write to the "deckOS Logic" destination, so
/// this is untrusted (security.md 5.13): it only changes what the page shows, and the only answers are the
/// fixed handshake replies, never an action.
public struct LogicFeedback: Equatable, Sendable {
    public enum Event: Equatable, Sendable {
        /// Logic looks for a surface: deckOS answers with its serial and a challenge.
        case deviceQuery
        /// Logic answered the challenge: deckOS confirms.
        case hostReply
        case versionRequest
        /// Logic let the surface go (it quits, or its setup changed).
        case offline
        /// Characters for the display from `offset` (0-111).
        case lcd(offset: Int, text: [UInt8])
        /// A strip's fader (0-7, 8 Stereo Out), 0-16383.
        case fader(strip: Int, value: Int)
        /// A button's light: 0 off, 1 blinking, 2 on.
        case light(note: Int, state: Int)
        /// A V-Pot's LED ring, as MCU sends it.
        case ring(strip: Int, value: Int)
        /// A strip's meter step, 0-12.
        case meter(strip: Int, level: Int)
        /// One digit of the time display (0 rightmost), as MCU sends it.
        case time(digit: Int, value: Int)
    }

    private var sysEx: [UInt8]?

    public init() {}

    /// MIDI 1.0 messages in Universal MIDI Packet words, as CoreMIDI delivers them.
    public mutating func receive(_ words: [UInt32]) -> [Event] {
        var events: [Event] = []
        var i = 0
        while i < words.count {
            switch words[i] >> 28 {
            case 0x2:
                if let e = Self.voice(words[i]) { events.append(e) }
                i += 1
            case 0x3:
                guard i + 1 < words.count else { return events }
                if let e = sysEx7(words[i], words[i + 1]) { events.append(e) }
                i += 2
            case 0x0, 0x1, 0x6, 0x7: i += 1
            case 0x4, 0x8, 0x9, 0xA: i += 2
            case 0xB, 0xC: i += 3
            default: i += 4
            }
        }
        return events
    }

    static func voice(_ word: UInt32) -> Event? {
        guard word >> 24 & 0xF == 0 else { return nil }  // group 0
        let status = Int(word >> 16 & 0xFF), a = Int(word >> 8 & 0x7F), b = Int(word & 0x7F)
        let channel = status & 0x0F
        switch status & 0xF0 {
        case 0xE0:
            guard channel <= LogicPro.master else { return nil }
            return .fader(strip: channel, value: b << 7 | a)
        case 0x90 where channel == 0:
            return .light(note: a, state: b == 0 ? 0 : b == 1 ? 1 : 2)
        case 0x80 where channel == 0:
            return .light(note: a, state: 0)
        case 0xB0 where channel == 0:
            if (MackieControl.ringCC..<MackieControl.ringCC + LogicPro.perGroup).contains(a) {
                return .ring(strip: a - MackieControl.ringCC, value: b)
            }
            if (MackieControl.timeCC..<MackieControl.timeCC + MackieControl.timeDigits).contains(a) {
                return .time(digit: a - MackieControl.timeCC, value: b)
            }
            return nil
        case 0xD0 where channel == 0:
            // Upper four bits the strip, lower the step; 14 and 15 set and clear the overload light.
            let strip = a >> 4, level = a & 0x0F
            guard strip < LogicPro.perGroup, level <= 12 else { return nil }
            return .meter(strip: strip, level: level)
        default:
            return nil
        }
    }

    private mutating func sysEx7(_ a: UInt32, _ b: UInt32) -> Event? {
        let status = a >> 20 & 0xF, count = min(Int(a >> 16 & 0xF), 6)
        let all = [a >> 8, a, b >> 24, b >> 16, b >> 8, b].map { UInt8($0 & 0x7F) }
        if status <= 1 { sysEx = [] }
        guard status <= 3, var data = sysEx else { return nil }
        data += all.prefix(count)
        guard data.count <= MackieControl.maxSysEx else {
            sysEx = nil
            return nil
        }
        sysEx = status == 0 || status == 3 ? nil : data
        return sysEx == nil ? Self.message(data) : nil
    }

    static func message(_ data: [UInt8]) -> Event? {
        guard data.count >= 5, Array(data.prefix(4)) == MackieControl.header else { return nil }
        let body = Array(data.dropFirst(5))
        switch data[4] {
        case 0x00: return .deviceQuery
        case 0x02: return .hostReply
        case 0x0F: return .offline
        case 0x13: return .versionRequest
        case MackieControl.lcdCommand:
            guard let offset = body.first, Int(offset) < MackieControl.lcdSize else { return nil }
            let text = Array(body.dropFirst().prefix(MackieControl.lcdSize - Int(offset)))
            return .lcd(offset: Int(offset), text: text)
        default:
            return nil
        }
    }

    /// Display characters that are printable ASCII; anything else is a space.
    static func printable(_ bytes: ArraySlice<UInt8>) -> String {
        String(decoding: bytes.map { (0x20...0x7E).contains($0) ? $0 : 0x20 }, as: UTF8.self)
            .trimmingCharacters(in: .whitespaces)
    }

    /// One digit of the time display: letters below 0x20, ASCII above; bit 6 is the dot after it.
    static func digit(_ value: Int) -> (Character, dot: Bool) {
        let code = value & 0x3F
        let scalar = UnicodeScalar(UInt8(code < 0x20 ? code + 0x40 : code))
        let c = Character(scalar)
        return ((c.isLetter || c.isNumber || c == " " || c == "-") ? c : " ", value & 0x40 != 0)
    }
}

// MARK: - State

/// Logic's mixer as deckOS knows it: what Logic sent to its Mackie Control, or what was sent from here.
public struct LogicState: Equatable, Sendable {
    /// When a strip was last moved from here: an echo already on its way must not move it back.
    static let settle: Double = 0.3
    /// A Mackie Control meter falls one step in this time unless Logic sends it again.
    static let meterFall: Double = 0.3
    /// How long a strip's highest step stays as its peak value.
    static let peakHold: Double = 2
    /// A touch without a move this long is released: the drag ended without its `end` (a lost connection).
    static let touchTimeout: Double = 3
    /// The surface is set up again at most this often.
    static let setupInterval: Double = 5

    struct Meter: Equatable, Sendable {
        var level: Int
        var at: Double
    }

    /// Logic answered the handshake or sent anything since it last went away.
    public internal(set) var connected = false
    /// Connected, and the surface's setup (pan, first bank) is still to be sent.
    var needsSetup = false
    var faders: [Int: Int] = [:]
    /// Lit button lights by note: 1 blinking, 2 on.
    var lights: [Int: Int] = [:]
    var lcd = [UInt8](repeating: 0x20, count: MackieControl.lcdSize)
    /// Logic wrote the upper row (the names) since the bank was last changed.
    var lcdHeard = false
    var rings: [Int: Int] = [:]
    var meters: [Int: Meter] = [:]
    var peaks: [Int: Meter] = [:]
    var time: [Int: Int] = [:]
    /// The bank Logic shows; Logic does not report it, deckOS counts its own presses from a known start.
    var bank = 0
    /// Banks known to hold strips: the shown one, and the next while every strip of the shown one is used.
    var groupsSeen = 1
    var moved: [Int: Double] = [:]
    /// When a pan knob was last turned from here.
    var panMoved: [Int: Double] = [:]
    /// Faders touched from here, with their last move: released at `end`, or after a quiet while.
    var touched: [Int: Double] = [:]
    /// The connections dragging each touched fader: one that closes lets go only of what no other holds.
    var touchOwners: [Int: Set<Int>] = [:]
    /// Pan last sent from here, -64...63, while it settles.
    var sentPan: [Int: Int] = [:]
    /// The time meters were last worked out for.
    var clock: Double = 0

    /// A fader is still touched from here: DeckHost keeps checking until it is released.
    public var hasTouches: Bool { !touched.isEmpty }

    func isLit(_ note: UInt8) -> Bool { lights[Int(note)] != nil }

    func isOn(_ flag: FLStudioSwitch, _ strip: Int) -> Bool { isLit(MackieControl.note(flag, strip)) }

    /// The strip's name: the upper display row, seven characters a strip.
    func name(_ strip: Int) -> String {
        guard strip < LogicPro.perGroup else { return "Stereo Out" }
        let start = strip * MackieControl.stripChars
        return LogicFeedback.printable(lcd[start..<start + MackieControl.stripChars])
    }

    /// The lower display row under the strip: the V-Pot's value (pan).
    func lowerText(_ strip: Int) -> String {
        let start = MackieControl.lcdSize / 2 + strip * MackieControl.stripChars
        return LogicFeedback.printable(lcd[start..<start + MackieControl.stripChars])
    }

    /// A strip the shown bank does not fill: Logic leaves its name empty.
    func isEmpty(_ strip: Int) -> Bool { connected && lcdHeard && name(strip).isEmpty }

    var fullBank: Bool { (0..<LogicPro.perGroup).allSatisfy { !isEmpty($0) } }

    func position(_ strip: Int) -> Double {
        faders[strip].map { Double($0) / 16383 } ?? LogicPro.unity
    }

    func db(_ strip: Int) -> String { MackieControl.dbText(MackieControl.decibels(position(strip))) }

    /// Pan -64...63: the display's number when it shows one, else the LED ring.
    func pan(_ strip: Int, now: Double) -> Int {
        if let sent = sentPan[strip], let at = panMoved[strip], now - at < Self.settle { return sent }
        let text = lowerText(strip)
        if let n = Int(text.filter { $0 != " " }), (-64...64).contains(n) { return min(n, 63) }
        guard let ring = rings[strip], ring & 0x0F > 0 else { return 0 }
        // Positions 1-11, 6 the middle.
        return min(63, max(-64, Int((Double((ring & 0x0F) - 6) * 64 / 5).rounded())))
    }

    static func panText(_ pan: Int) -> String { pan == 0 ? "C" : pan < 0 ? "L\(-pan)" : "R\(pan)" }

    /// The meter step now: Logic's last one, falling like the hardware's.
    func step(_ strip: Int) -> Int {
        guard let m = meters[strip] else { return 0 }
        // Kept in the table whatever the times say (security.md 5.13: input never crashes the host).
        return min(12, max(0, m.level - Int(max(0, clock - m.at) / Self.meterFall)))
    }

    /// Both sides of the meter on the 0...1 scale of the other mixers (-60...+6 dB); MCU has one per strip.
    func levels(_ strip: Int) -> [Double]? {
        guard connected, strip < LogicPro.perGroup else { return nil }
        let s = step(strip)
        let v = s == 0 ? 0 : ((MackieControl.meterDB[s - 1] + 60) / 66 * 1000).rounded() / 1000
        return [v, v]
    }

    /// The highest step of the last seconds, in dB.
    func peak(_ strip: Int) -> String? {
        guard connected, let p = peaks[strip], clock - p.at < Self.peakHold, (1...12).contains(p.level) else {
            return nil
        }
        return MackieControl.dbText(MackieControl.meterDB[p.level - 1])
    }

    /// The strip Logic selected in the shown bank, if any.
    var selected: Int? {
        (0..<LogicPro.perGroup).first { isLit(MackieControl.selectNote + UInt8($0)) }
    }

    /// The time display, its groups joined by dots: `25.3.1.1` in bars and beats, `0.1.2.3` in SMPTE.
    var positionText: String {
        guard !time.isEmpty else { return "" }
        var text = ""
        for d in stride(from: MackieControl.timeDigits - 1, through: 0, by: -1) {
            let (c, dot) = LogicFeedback.digit(time[d] ?? 0x20)
            text.append(c)
            if dot && d > 0 { text.append(".") }
        }
        return text.split(separator: ".").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: ".")
    }
}

extension HostConfig {
    /// The Logic Pro Mixer page: DeckHost opens the "deckOS Logic" port pair.
    public var hasLogicPage: Bool { pages.contains { $0.dynamic == .logic } }
}

extension HostCore {
    /// Applies what Logic sent. `changed`: the page now shows something else; `replies`: handshake answers and,
    /// once Logic is connected, the setup of the surface (pan on the V-Pots, the first bank).
    public func receiveLogic(_ words: [UInt32], now: Double) -> (changed: Bool, replies: [OutputMessage]) {
        let before = logic
        let beforeAX = logicAX
        var replies: [OutputMessage] = []
        logic.clock = max(logic.clock, now)
        for event in logicFeedback.receive(words) {
            if case .offline = event {
                // Nothing stays but the time: a meter later in the same batch is measured from it.
                let clock = logic.clock
                logic = LogicState()
                logic.clock = clock
                logicAX = nil
                logicAXMoves = [:]
                continue
            }
            if !logic.connected {
                logic.connected = true
                logic.needsSetup = true
            }
            switch event {
            case .deviceQuery:
                replies.append(MackieControl.sysEx([0x01] + MackieControl.serial + MackieControl.challenge))
            case .hostReply:
                replies.append(MackieControl.sysEx([0x03] + MackieControl.serial))
            case .versionRequest:
                replies.append(MackieControl.sysEx([0x14] + Array("V1.02".utf8)))
            case .offline:
                break
            case .lcd(let offset, let text):
                logic.lcd.replaceSubrange(offset..<offset + text.count, with: text)
                // Names are the upper row: a strip is empty only once that row came.
                if offset < MackieControl.lcdSize / 2 { logic.lcdHeard = true }
                if logic.fullBank { logic.groupsSeen = min(LogicPro.groups, max(logic.groupsSeen, logic.bank + 2)) }
            case .fader(let strip, let value):
                guard logic.moved[strip].map({ now - $0 >= LogicState.settle }) ?? true else { break }
                logic.faders[strip] = value
            case .light(let note, let state):
                logic.lights[note] = state == 0 ? nil : state
            case .ring(let strip, let value):
                logic.rings[strip] = value
            case .meter(let strip, let level):
                logic.meters[strip] = LogicState.Meter(level: level, at: now)
                if level >= logic.peaks[strip].map({ now - $0.at < LogicState.peakHold ? $0.level : 0 }) ?? 0 {
                    logic.peaks[strip] = LogicState.Meter(level: level, at: now)
                }
            case .time(let digit, let value):
                logic.time[digit] = value
            }
            // After the handshake (or the first message of a Logic already set up), never in the middle of it.
            switch event {
            case .deviceQuery, .versionRequest, .offline: break
            default:
                if logic.needsSetup { replies += logicSetup(now: now) }
            }
        }
        return (before != logic || beforeAX != logicAX, replies)
    }

    /// Pan on the V-Pots, and bank 1: Logic stops at its first bank, so presses to the left find it. At most once
    /// in `setupInterval`, however often a local app writes "offline" to the port (security.md 5.13).
    func logicSetup(now: Double) -> [OutputMessage] {
        logic.needsSetup = false
        if let last = lastLogicSetup, now - last < LogicState.setupInterval { return [] }
        lastLogicSetup = now
        logic.bank = 0
        logic.groupsSeen = 1
        return MackieControl.press(MackieControl.assignPanNote)
            + (0..<LogicPro.groups).flatMap { _ in MackieControl.press(MackieControl.bankLeftNote) }
    }

    /// Meters fall between Logic's messages, and touches left by a drag that never ended are released. DeckHost
    /// calls this a few times a second while Logic is connected. `changed`: the page now shows something else.
    public func advanceLogic(now: Double) -> (changed: Bool, messages: [OutputMessage]) {
        let stale = logic.touched.filter { now - $0.value >= LogicState.touchTimeout }.keys.sorted()
        let before = logic.connected ? logicStates(view: DynamicView(showingLogic: true)) : [:]
        for strip in stale {
            logic.touched[strip] = nil
            logic.touchOwners[strip] = nil
        }
        let messages = stale.map { MackieControl.touch($0, false) }
        guard logic.connected, now > logic.clock else { return (false, messages) }
        logic.clock = now
        return (logicStates(view: DynamicView(showingLogic: true)) != before, messages)
    }

    /// Faders still touched from here, released: before the bank changes under them, and before DeckHost closes
    /// the "deckOS Logic" port (security.md K7).
    public func releaseLogicTouches() -> [OutputMessage] {
        defer {
            logic.touched = [:]
            logic.touchOwners = [:]
        }
        return logic.touched.keys.sorted().map { MackieControl.touch($0, false) }
    }

    /// A connection closed mid-drag (security.md K7): its touches are let go, unless another connection holds the
    /// same fader. The messages wait in `takeLogicOutput` for DeckHost, which sends them as the connection ends.
    func releaseLogicTouches(owner: Int) {
        for strip in logic.touchOwners.keys.sorted() where logic.touchOwners[strip]?.contains(owner) == true {
            logic.touchOwners[strip]?.remove(owner)
            guard logic.touchOwners[strip]?.isEmpty == true else { continue }
            logic.touchOwners[strip] = nil
            logic.touched[strip] = nil
            logicOutput.append(MackieControl.touch(strip, false))
        }
    }

    /// Messages for Logic made outside an input (a connection that closed); DeckHost sends them.
    public func takeLogicOutput() -> [OutputMessage] {
        defer { logicOutput = [] }
        return logicOutput
    }

    /// Logic quit (or never ran): nothing it showed stays. True if it just happened.
    public func expireLogic() -> Bool {
        guard logic.connected || logicAX != nil,
              !desktop.apps.contains(where: { LogicPro.bundleIDs.contains($0.bundleID ?? "") }),
              !desktop.apps.isEmpty else { return false }
        logic = LogicState()
        logicAX = nil
        logicAXMoves = [:]
        return true
    }

    /// State and behavior of one control of the Logic Pro Mixer page (protocol.md 7.5).
    func logicControl(_ slot: DynamicSlot, view: DynamicView) -> DynamicControl {
        let hidden = DynamicControl(state: ControlState(enabled: false, hidden: true), behavior: .none)
        let shows = view.showsLogicLevels
        func strip(_ i: Int) -> Int? { logic.isEmpty(i) ? nil : i }
        switch slot {
        case .logicMaster:
            let badge = logic.connected ? nil : DynamicText.logicSilent
            return DynamicControl(
                state: ControlState(title: "Stereo Out", value: logic.position(LogicPro.master), badge: badge,
                                    enabled: true, subtitle: shows ? logicDB(LogicPro.master) : logic.db(LogicPro.master)),
                behavior: .logicVolume(LogicPro.master))
        case .logicVolume(let i):
            guard let i = strip(i) else { return hidden }
            let name = shows ? logicName(i) : logic.name(i)
            return DynamicControl(
                state: ControlState(title: name.isEmpty ? "\(logic.bank * LogicPro.perGroup + i + 1)" : name,
                                    value: logic.position(i), enabled: true, subtitle: shows ? logicDB(i) : logic.db(i),
                                    note: shows ? logic.peak(i) : nil, levels: shows ? logic.levels(i) : nil),
                behavior: .logicVolume(i))
        case .logicPan(let i):
            guard let i = strip(i) else { return hidden }
            let pan = logic.pan(i, now: logic.clock)
            return DynamicControl(state: ControlState(title: DynamicText.pan, value: Double(pan + 64) / 127,
                                                      enabled: true, subtitle: LogicState.panText(pan)),
                                  behavior: .logicPan(i))
        case .logicSwitch(let flag, let i):
            guard let i = strip(i) else { return hidden }
            let on = logic.isOn(flag, i)
            let title: String
            switch flag {
            case .mute: title = on ? DynamicText.unmute : DynamicText.mute
            case .solo: title = DynamicText.solo
            case .arm: title = DynamicText.arm
            }
            return DynamicControl(state: ControlState(title: title, enabled: true, active: on ? true : nil),
                                  behavior: .logicSwitch(flag, i))
        case .logicSelect(let i):
            guard let i = strip(i) else { return hidden }
            return DynamicControl(state: ControlState(title: DynamicText.select, enabled: true,
                                                      active: logic.selected == i ? true : nil),
                                  behavior: .logicSelect(i))
        case .logicSelected:
            guard let i = logic.selected else {
                return DynamicControl(state: ControlState(title: "", enabled: false), behavior: .none)
            }
            return DynamicControl(state: ControlState(title: shows ? logicName(i) : logic.name(i), enabled: false,
                                                      note: shows ? logic.peak(i) : nil,
                                                      levels: shows ? logic.levels(i) : nil),
                                  behavior: .none)
        case .logicTransport(let key):
            var state = ControlState(title: key.title, enabled: true,
                                     active: key != .start && logic.isLit(key.note) ? true : nil)
            // The position travels on the play key, like `levels` only while the page is shown.
            if key == .play, shows, !logic.positionText.isEmpty { state.subtitle = logic.positionText }
            if key == .click, shows { state.subtitle = logicAX?.tempoText }
            return DynamicControl(state: state, behavior: .logicTransport(key))
        case .logicGroup(let g):
            guard g < logic.groupsSeen, logic.groupsSeen > 1 || logic.bank > 0 else { return hidden }
            let first = g * LogicPro.perGroup + 1
            return DynamicControl(state: ControlState(title: "\(first)-\(first + LogicPro.perGroup - 1)",
                                                      enabled: true, active: logic.bank == g ? true : nil),
                                  behavior: .logicGroup(g))
        default:
            return hidden
        }
    }

    /// States of the Logic Pro Mixer alone, for its frequent updates.
    func logicStates(view: DynamicView) -> [String: ControlState] {
        guard config.hasLogicPage else { return [:] }
        return Dictionary(uniqueKeysWithValues: DynamicLayout.slots(.logic, menu: false, grid: grid).map {
            ($0.0.controlID, logicControl($0.0, view: view).state)
        })
    }

    /// A fader input: touched at `begin`, released at `end` (Logic then takes the fader back), moved in between.
    func setLogicVolume(_ strip: Int, _ phase: FaderPhase, _ value: Double, now: Double, owner: Int = 0)
        -> [OutputMessage] {
        let v = value.isFinite ? Int((min(max(value, 0), 1) * 16383).rounded()) : 0
        var messages: [OutputMessage] = []
        if phase == .begin || logic.touched[strip] == nil { messages.append(MackieControl.touch(strip, true)) }
        logic.touched[strip] = now
        logic.touchOwners[strip, default: []].insert(owner)
        if logic.faders[strip] != v || phase != .change {
            logic.faders[strip] = v
            messages.append(MackieControl.fader(strip, v))
        }
        logic.moved[strip] = now
        logicAXMoves[logicAXMoveIndex(strip)] = now
        if phase == .end {
            logic.touchOwners[strip]?.remove(owner)
            // Another connection still drags it: Logic keeps the touch until that one ends.
            if logic.touchOwners[strip]?.isEmpty ?? true {
                logic.touched[strip] = nil
                logic.touchOwners[strip] = nil
                messages.append(MackieControl.touch(strip, false))
            }
        }
        return messages
    }

    /// The pan knob: the V-Pot turned by the steps between Logic's pan and the new one.
    func setLogicPan(_ strip: Int, _ value: Double, now: Double) -> [OutputMessage] {
        guard value.isFinite else { return [] }
        let target = min(63, max(-64, Int((min(max(value, 0), 1) * 127).rounded()) - 64))
        let current = logic.pan(strip, now: now)
        guard target != current else { return [] }
        logic.sentPan[strip] = target
        logic.panMoved[strip] = now
        return MackieControl.turn(strip, by: target - current)
    }

    /// Mute, solo or record: the light changes at once and Logic's answer confirms it.
    func toggleLogic(_ flag: FLStudioSwitch, _ strip: Int) -> [OutputMessage] {
        let note = MackieControl.note(flag, strip)
        logic.lights[Int(note)] = logic.isOn(flag, strip) ? nil : 2
        return MackieControl.press(note)
    }

    /// Selects the strip in Logic too.
    func selectLogic(_ strip: Int) -> [OutputMessage] {
        for s in 0..<LogicPro.perGroup { logic.lights[Int(MackieControl.selectNote) + s] = nil }
        logic.lights[Int(MackieControl.selectNote) + strip] = 2
        return MackieControl.press(MackieControl.selectNote + UInt8(strip))
    }

    /// One press; "Go to Start" stops first when Logic plays.
    func logicTransportMessage(_ key: LogicTransport) -> [OutputMessage] {
        if key == .start, logic.isLit(LogicTransport.play.note) {
            return MackieControl.press(key.note) + MackieControl.press(key.note)
        }
        return MackieControl.press(key.note)
    }

    /// Another bank of eight: the bank keys pressed as often as it takes.
    func showLogicGroup(_ group: Int) -> [OutputMessage] {
        let g = min(max(group, 0), LogicPro.groups - 1)
        let steps = g - logic.bank
        guard steps != 0 else { return [] }
        let released = releaseLogicTouches()
        logic.bank = g
        // What settles belongs to the old bank's channels: the new ones take Logic's values at once.
        logic.moved = [:]
        logic.panMoved = [:]
        logic.sentPan = [:]
        // The new bank's names come from Logic; until then none are known.
        logic.lcd = [UInt8](repeating: 0x20, count: MackieControl.lcdSize)
        logic.lcdHeard = false
        let note = steps > 0 ? MackieControl.bankRightNote : MackieControl.bankLeftNote
        return released + (0..<abs(steps)).flatMap { _ in MackieControl.press(note) }
    }
}

extension DynamicView {
    init(showingLogic: Bool) {
        self.init()
        showsLogicLevels = showingLogic
    }
}

// MARK: - Universal MIDI Packets

/// Bytes of one MIDI 1.0 message, a channel message or a whole SysEx, as Universal MIDI Packets of group 0, the
/// way CoreMIDI sends them: one word for a channel message, two words per six SysEx bytes.
public enum MIDIPackets {
    public static func packets(_ bytes: [UInt8]) -> [[UInt32]] {
        guard let first = bytes.first else { return [] }
        if first == 0xF0 {
            guard bytes.last == 0xF7 else { return [] }
            let data = Array(bytes.dropFirst().dropLast())
            guard data.allSatisfy({ $0 < 0x80 }) else { return [] }
            let chunks = stride(from: 0, to: max(data.count, 1), by: 6).map {
                Array(data[$0..<min($0 + 6, data.count)])
            }
            return chunks.enumerated().map { i, chunk in
                let status: UInt32 = chunks.count == 1 ? 0 : i == 0 ? 1 : i == chunks.count - 1 ? 3 : 2
                let b = chunk + [UInt8](repeating: 0, count: 6 - chunk.count)
                let w0 = 0x3000_0000 | status << 20 | UInt32(chunk.count) << 16 | UInt32(b[0]) << 8 | UInt32(b[1])
                let w1 = UInt32(b[2]) << 24 | UInt32(b[3]) << 16 | UInt32(b[4]) << 8 | UInt32(b[5])
                return [w0, w1]
            }
        }
        guard first >= 0x80, first < 0xF0, (2...3).contains(bytes.count),
              bytes.dropFirst().allSatisfy({ $0 < 0x80 }) else { return [] }
        var word: UInt32 = 0x2000_0000 | UInt32(bytes[0]) << 16 | UInt32(bytes[1]) << 8
        if bytes.count == 3 { word |= UInt32(bytes[2]) }
        return [[word]]
    }
}
