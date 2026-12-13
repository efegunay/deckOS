import Foundation

// MARK: - What Logic's window shows (Accessibility)

/// One channel strip of Logic Pro's Mixer window, read through Accessibility by DeckHost (`LogicAXReader`).
/// Another app's UI is untrusted (security.md 5.13): it only changes what the page shows, never runs an action.
public struct LogicAXStrip: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case track, output, master }

    public var kind: Kind
    /// The strip's full name (its "name" field).
    public var name: String
    /// The fader's value description, as Logic writes it: `0,0 dB`, `-6.2 dB`, `-∞ dB`.
    public var level: String?

    public init(kind: Kind, name: String, level: String?) {
        self.kind = kind
        self.name = name
        self.level = level
    }
}

/// What DeckHost read from Logic Pro's window at one time: the Mixer's strips in order, and the control bar.
public struct LogicAXSnapshot: Equatable, Sendable {
    public var strips: [LogicAXStrip]
    /// The control bar's "Tempo" value (bpm).
    public var tempo: Double?
    /// The control bar's "Time Signature" (`4/4`).
    public var signature: String?

    public init(strips: [LogicAXStrip], tempo: Double?, signature: String?) {
        self.strips = strips
        self.tempo = tempo
        self.signature = signature
    }
}

/// The checked view of a snapshot that the page uses (security.md 5.13: bounded, printable, display only).
struct LogicAXView: Equatable, Sendable {
    /// Track strips in Mixer order: full name, and the exact dB text (deckOS's format) when Logic showed one.
    var tracks: [(name: String, db: String?)]
    var outputDB: String?
    /// `120 BPM · 4/4`.
    var tempoText: String?
    /// When it was read (DeckHost's clock).
    var at: Double

    static func == (a: LogicAXView, b: LogicAXView) -> Bool {
        a.tracks.map(\.name) == b.tracks.map(\.name) && a.tracks.map(\.db) == b.tracks.map(\.db)
            && a.outputDB == b.outputDB && a.tempoText == b.tempoText
    }
}

public enum LogicAccessibility {
    /// More strips than any project shows at once; the rest are dropped.
    public static let maxStrips = 512
    /// Longer names are cut (Logic's own names are short; the strip shows a few words at most).
    public static let maxName = 48
    /// A snapshot older than this no longer counts: the page goes back to Mackie Control's values.
    public static let maxAge: Double = 3
    /// How often DeckHost reads the window while the page is shown.
    public static let interval: Double = 1

    /// Printable text without control characters, cut to `limit` characters; empty if nothing is left.
    static func clean(_ text: String, limit: Int) -> String {
        let kept = text.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0)
            && !CharacterSet.illegalCharacters.contains($0) && $0.properties.generalCategory != .format }
        var s = String(String.UnicodeScalarView(kept)).trimmingCharacters(in: .whitespacesAndNewlines)
        if s.count > limit { s = String(s.prefix(limit)) }
        return s
    }

    /// Logic's fader description in deckOS's dB format (`-6.2`, `0.0`, `+3.5`, `-∞`), or nil if it is not one.
    /// The decimal sign follows the Mac's language (`0,0 dB` in Turkish).
    static func decibels(_ text: String) -> String? {
        guard text.count <= 24 else { return nil }
        var s = text.replacingOccurrences(of: "dB", with: "")
            .replacingOccurrences(of: "\u{2212}", with: "-")
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespaces)
        if s.hasSuffix("\u{221E}") { return MackieControl.dbText(nil) }
        if s.hasPrefix("+") { s.removeFirst() }
        guard let db = Double(s), db.isFinite, (-200...24).contains(db) else { return nil }
        return MackieControl.dbText(db)
    }

    /// `120 BPM · 4/4`; the tempo with up to two decimals, as Logic shows it.
    static func tempoText(_ tempo: Double?, _ signature: String?) -> String? {
        guard let tempo, tempo.isFinite, (5...990).contains(tempo) else { return nil }
        var number = String(format: "%.2f", tempo)
        while number.hasSuffix("0") { number.removeLast() }
        if number.hasSuffix(".") { number.removeLast() }
        let sig = signature.map { clean($0, limit: 7) }.flatMap { s -> String? in
            let parts = s.split(separator: "/")
            return parts.count == 2 && parts.allSatisfy({ Int($0) != nil }) ? s : nil
        }
        return sig.map { "\(number) BPM \u{00B7} \($0)" } ?? "\(number) BPM"
    }

    static func view(_ snapshot: LogicAXSnapshot, at: Double) -> LogicAXView {
        var tracks: [(name: String, db: String?)] = []
        var output: String?
        for strip in snapshot.strips.prefix(maxStrips) {
            let db = strip.level.flatMap(decibels)
            switch strip.kind {
            case .track: tracks.append((clean(strip.name, limit: maxName), db))
            case .output: if output == nil { output = db }
            case .master: break
            }
        }
        return LogicAXView(tracks: tracks, outputDB: output,
                           tempoText: tempoText(snapshot.tempo, snapshot.signature), at: at)
    }

    /// The full name may stand for the display's short one: Logic shortens names to seven characters for
    /// Mackie Control, keeping the first letter. Only a guard against a Mixer showing other strips (another
    /// view, folders) than the surface: an empty short name accepts any.
    static func matches(full: String, short: String) -> Bool {
        guard !full.isEmpty else { return false }
        guard let s = short.first else { return true }
        return full.first.map { String($0).lowercased() == String(s).lowercased() } ?? false
    }
}

extension HostCore {
    /// A new reading of Logic's window, or nil when there is none (Logic quit, no Mixer window, no
    /// Accessibility). True if the page shows something else now.
    public func receiveLogicAX(_ snapshot: LogicAXSnapshot?, now: Double) -> Bool {
        let new = snapshot.map { LogicAccessibility.view($0, at: now) }
        defer { logicAX = new }
        return new != logicAX || (new == nil) != (logicAX == nil)
    }

    /// Drops a reading that grew old (DeckHost stopped reading). True if it just happened.
    public func expireLogicAX(now: Double) -> Bool {
        guard let ax = logicAX, now - ax.at > LogicAccessibility.maxAge || now < ax.at else { return false }
        logicAX = nil
        return true
    }

    /// The AX reading for strip `strip` of the shown bank, if it fits the surface's name.
    func logicAXTrack(_ strip: Int) -> (name: String, db: String?)? {
        guard let ax = logicAX, strip < LogicPro.perGroup else { return nil }
        let index = logic.bank * LogicPro.perGroup + strip
        guard index < ax.tracks.count else { return nil }
        let track = ax.tracks[index]
        return LogicAccessibility.matches(full: track.name, short: logic.name(strip)) ? track : nil
    }

    /// The fader is moved from deckOS since the reading: its dB is newer than Logic's window.
    func logicMovedSinceAX(_ strip: Int) -> Bool {
        guard let ax = logicAX else { return true }
        return logic.touched[strip] != nil || (logic.moved[strip].map { $0 >= ax.at - LogicState.settle } ?? false)
    }

    /// The name the strip shows: Logic's full one when known, else the display's.
    func logicName(_ strip: Int) -> String {
        logicAXTrack(strip)?.name ?? logic.name(strip)
    }

    /// The strip's dB: Logic's own text when known and the fader is not moved from here, else the curve's.
    func logicDB(_ strip: Int) -> String {
        if !logicMovedSinceAX(strip) {
            if strip == LogicPro.master, let db = logicAX?.outputDB { return db }
            if let db = logicAXTrack(strip)?.db { return db }
        }
        return logic.db(strip)
    }

    /// DeckHost reads Logic's window only while someone looks at the page and Logic runs.
    public var wantsLogicAX: Bool {
        config.hasLogicPage && desktop.apps.contains { LogicPro.bundleIDs.contains($0.bundleID ?? "") }
    }
}
