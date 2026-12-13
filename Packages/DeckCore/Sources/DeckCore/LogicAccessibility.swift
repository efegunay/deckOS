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
    /// Bound filtering work and the size of a name made of multibyte scalars.
    static let maxNameBytes = 192
    /// A snapshot older than this no longer counts: the page goes back to Mackie Control's values.
    public static let maxAge: Double = 3
    /// How often DeckHost reads the window while the page is shown.
    public static let interval: Double = 1

    /// Printable text without control characters, cut to `limit` characters; empty if nothing is left.
    static func clean(_ text: String, limit: Int) -> String {
        let bytes = text.utf8
        var end = bytes.index(bytes.startIndex, offsetBy: maxNameBytes, limitedBy: bytes.endIndex) ?? bytes.endIndex
        // Drop a partial last scalar rather than adding a replacement character beyond the byte limit.
        while end != bytes.endIndex, bytes[end] & 0xC0 == 0x80 {
            end = bytes.index(before: end)
        }
        let scalars = String(decoding: bytes[..<end], as: UTF8.self).unicodeScalars
        let kept = scalars.filter { !CharacterSet.controlCharacters.contains($0)
            && !CharacterSet.illegalCharacters.contains($0) && $0.properties.generalCategory != .format }
        let trimmed = String(String.UnicodeScalarView(kept)).trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix(limit))
    }

    /// Logic's fader description in deckOS's dB format (`-6.2`, `0.0`, `+3.5`, `-∞`), or nil if it is not one.
    /// The decimal sign follows the Mac's language (`0,0 dB` in Turkish).
    static func decibels(_ text: String) -> String? {
        guard text.utf8.prefix(25).count <= 24, text.hasSuffix("dB") else { return nil }
        var s = text.dropLast(2)
            .replacingOccurrences(of: "\u{2212}", with: "-")
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespaces)
        if s == "-\u{221E}" { return s }
        let sign = s.hasPrefix("-") ? "-" : ""
        if s.hasPrefix("+") || s.hasPrefix("-") { s.removeFirst() }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), parts.allSatisfy({ !$0.isEmpty && asciiDigits($0) }),
              let whole = Int(parts[0]), let db = Double(sign + s), (-200...24).contains(db) else { return nil }
        let decimal = parts.count == 2 ? String(parts[1]) : "0"
        return (db > 0 ? "+" : db < 0 ? "-" : "") + "\(whole).\(decimal)"
    }

    /// `120 BPM · 4/4`; the tempo with up to two decimals, as Logic shows it.
    static func tempoText(_ tempo: Double?, _ signature: String?) -> String? {
        guard let tempo, tempo.isFinite, (5...990).contains(tempo) else { return nil }
        var number = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), tempo)
        while number.hasSuffix("0") { number.removeLast() }
        if number.hasSuffix(".") { number.removeLast() }
        let sig = signature.flatMap(timeSignature)
        return sig.map { "\(number) BPM \u{00B7} \($0)" } ?? "\(number) BPM"
    }

    private static func timeSignature(_ text: String) -> String? {
        guard text.utf8.prefix(8).count <= 7 else { return nil }
        let parts = text.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy(asciiDigits),
              let beats = Int(parts[0]), (1...99).contains(beats),
              let unit = Int(parts[1]), [1, 2, 4, 8, 16, 32, 64].contains(unit) else { return nil }
        return "\(beats)/\(unit)"
    }

    private static func asciiDigits(_ text: Substring) -> Bool {
        text.utf8.allSatisfy { (48...57).contains($0) }
    }

    static func view(_ snapshot: LogicAXSnapshot, at: Double) -> LogicAXView {
        var tracks: [(name: String, db: String?)] = []
        var output: String?
        for strip in snapshot.strips.prefix(maxStrips) {
            let db = strip.level.flatMap(decibels)
            switch strip.kind {
            case .track: tracks.append((clean(strip.name, limit: maxName), db))
            case .output:
                if output == nil, clean(strip.name, limit: maxName) == "Stereo Out" { output = db }
            case .master: break
            }
        }
        return LogicAXView(tracks: tracks, outputDB: output,
                           tempoText: tempoText(snapshot.tempo, snapshot.signature), at: at)
    }

    /// The full name may stand for the display's short one: Logic shortens names to seven characters for
    /// Mackie Control. Check the initial and the remaining letters in order before using that Mixer position.
    static func matches(full: String, short: String) -> Bool {
        guard !full.isEmpty else { return false }
        guard !short.isEmpty else { return true }
        func letters(_ text: String) -> [Character] {
            text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
                .filter { $0.isLetter || $0.isNumber }.map { $0 }
        }
        let name = letters(full)
        let abbreviated = letters(short)
        guard let initial = abbreviated.first else { return full.hasPrefix(short) }
        guard name.first == initial else { return false }
        var rest = name.dropFirst()
        for letter in abbreviated.dropFirst() {
            guard let match = rest.firstIndex(of: letter) else { return false }
            rest = rest.suffix(from: rest.index(after: match))
        }
        return true
    }
}

extension HostCore {
    /// A new reading of Logic's window, or nil when there is none (Logic quit, no Mixer window, no
    /// Accessibility). True if the page shows something else now.
    public func receiveLogicAX(_ snapshot: LogicAXSnapshot?, now: Double) -> Bool {
        let new = snapshot.map { LogicAccessibility.view($0, at: now) }
        defer { logicAX = new }
        guard new == logicAX, let old = logicAX else { return new != logicAX }
        // A new sample can restore exact dB even if the reading itself did not change.
        return ([LogicPro.master] + Array(0..<LogicPro.perGroup)).contains {
            logicMovedSinceAX($0, readAt: old.at) != logicMovedSinceAX($0, readAt: now)
        }
    }

    /// Drops a reading that grew old (DeckHost stopped reading). True if it just happened.
    public func expireLogicAX(now: Double) -> Bool {
        guard let ax = logicAX, now - ax.at > LogicAccessibility.maxAge || now < ax.at else { return false }
        logicAX = nil
        return true
    }

    /// The AX reading for strip `strip` of the shown bank, if it fits the surface's name.
    func logicAXTrack(_ strip: Int) -> (name: String, db: String?)? {
        guard let ax = logicAX, (0..<LogicPro.perGroup).contains(strip) else { return nil }
        let index = logic.bank * LogicPro.perGroup + strip
        guard index < ax.tracks.count else { return nil }
        let track = ax.tracks[index]
        return LogicAccessibility.matches(full: track.name, short: logic.name(strip)) ? track : nil
    }

    /// The fader is moved from deckOS since the reading: its dB is newer than Logic's window.
    private func logicMovedSinceAX(_ strip: Int, readAt: Double) -> Bool {
        logic.touched[strip] != nil
            || (logicAXMoves[logicAXMoveIndex(strip)].map { $0 >= readAt - LogicState.settle } ?? false)
    }

    func logicAXMoveIndex(_ strip: Int) -> Int {
        strip == LogicPro.master ? LogicPro.perGroup * LogicPro.groups : logic.bank * LogicPro.perGroup + strip
    }

    /// The name the strip shows: Logic's full one when known, else the display's.
    func logicName(_ strip: Int) -> String {
        logicAXTrack(strip)?.name ?? logic.name(strip)
    }

    /// The strip's dB: Logic's own text when known and the fader is not moved from here, else the curve's.
    func logicDB(_ strip: Int) -> String {
        if let ax = logicAX, !logicMovedSinceAX(strip, readAt: ax.at) {
            if strip == LogicPro.master, let db = ax.outputDB { return db }
            if let db = logicAXTrack(strip)?.db { return db }
        }
        return logic.db(strip)
    }

    public var logicAXProcessID: Int32? {
        let apps = desktop.apps.filter { LogicPro.bundleIDs.contains($0.bundleID ?? "") }
        // A Mixer from one Logic process cannot be paired safely with MIDI from another.
        return apps.count == 1 ? apps.first?.pid : nil
    }

    /// DeckHost also checks that an authenticated remote is showing this page.
    public var wantsLogicAX: Bool {
        config.hasLogicPage && logicAXProcessID != nil
    }
}
