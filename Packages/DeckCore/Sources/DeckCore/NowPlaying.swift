import Foundation

// Now Playing card (protocol.md 7.6, security.md 5.6): what Music or Spotify plays on the Mac,
// read with fixed AppleScript text. The remote draws it and sends only a fixed `part` (K1).

/// A button inside the Now Playing card (protocol.md 6.1 `part`).
public enum MediaPart: String, Codable, Sendable, CaseIterable {
    case previous, playPause, next
}

/// What the card shows (`ControlState.media`, protocol.md 7.6). Text is short and has no paths.
public struct NowPlaying: Codable, Equatable, Sendable {
    public var title: String
    public var artist: String?
    public var album: String?
    /// Seconds.
    public var duration: Double?
    /// Seconds into the track at `positionAt`; the remote moves it on while `playing`.
    public var position: Double?
    /// When `position` was read: Unix seconds on the Mac's clock (protocol.md 7.6).
    public var positionAt: Double?
    public var playing: Bool
    /// Cover art, sent through `icon.request` (protocol.md 7.4).
    public var artworkHash: String?
    /// Icon of the app that plays (Music or Spotify).
    public var appIconHash: String?
    /// False: no app to send the buttons to; the remote dims them. Absent = true.
    public var controls: Bool?

    public init(title: String, artist: String? = nil, album: String? = nil, duration: Double? = nil,
                position: Double? = nil, positionAt: Double? = nil, playing: Bool, artworkHash: String? = nil,
                appIconHash: String? = nil, controls: Bool? = nil) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.position = position
        self.positionAt = positionAt
        self.playing = playing
        self.artworkHash = artworkHash
        self.appIconHash = appIconHash
        self.controls = controls
    }

    /// The card when nothing plays (protocol.md 7.6 table).
    public static let idle = NowPlaying(title: "Nothing playing", artist: "Music or Spotify", playing: false,
                                        controls: false)

    /// Where the track is at `time` (Unix seconds, the remote's clock). A clock behind the
    /// Mac's never moves it backwards; it stops at `duration`.
    public func position(at time: Double) -> Double? {
        guard let position else { return nil }
        let elapsed = positionAt.map { time - $0 } ?? 0
        var p = position + (playing ? max(elapsed, 0) : 0)
        if let duration { p = min(p, duration) }
        return p
    }
}

// MARK: - Fixed AppleScript text (security.md 5.6, K3)

extension PlaybackApp {
    /// Reads the player for `osascript` (security.md 5.6): one line of fields separated by
    /// U+001F: state, title, artist, album, duration and position in whole milliseconds (integers,
    /// so no locale decimal comma). Only the state when stopped or no track; `off` when the app
    /// is not running (the script never launches it).
    public var nowPlayingScript: String {
        // Spotify gives duration in milliseconds, Music in seconds.
        let durationScale = self == .spotify ? 1 : 1_000
        return """
        if application id "\(rawValue)" is running then
        tell application id "\(rawValue)"
        set s to player state as text
        if s is "stopped" then return s
        try
        set t to current track
        set d to (round ((duration of t) * \(durationScale)) rounding down)
        set p to (round ((player position) * 1000) rounding down)
        set u to character id 31
        return s & u & (name of t) & u & (artist of t) & u & (album of t) & u & d & u & p
        on error
        return s
        end try
        end tell
        end if
        return "off"
        """
    }

    /// Cover art of the current track: Music prints `«data ....<hex>»`, Spotify an https URL.
    public var artworkScript: String {
        let get = self == .music ? "raw data of artwork 1 of current track" : "artwork url of current track"
        return """
        if application id "\(rawValue)" is running then
        tell application id "\(rawValue)" to return \(get)
        end if
        """
    }

    /// A card button. Music's `back track` restarts the song or goes back, like the lock screen.
    /// Does nothing when the app is not running (DeckHost never launches it).
    public func commandScript(_ part: MediaPart) -> String {
        let verb: String
        switch part {
        case .playPause: verb = "playpause"
        case .next: verb = "next track"
        case .previous: verb = self == .music ? "back track" : "previous track"
        }
        return """
        if application id "\(rawValue)" is running then
        tell application id "\(rawValue)" to \(verb)
        end if
        """
    }

    /// Distributed notification the app posts when playback changes; only a "read now" trigger,
    /// its content is never read (security.md 5.6).
    public var changeNotification: String {
        self == .music ? "com.apple.Music.playerInfo" : "com.spotify.client.PlaybackStateChanged"
    }

    /// Only Spotify cover URLs from its image host are fetched (security.md 5.6).
    public static func isAllowedArtworkURL(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == "i.scdn.co" && url.user == nil && url.password == nil
            && url.port == nil
    }
}

// MARK: - Quit guard (security.md 5.6)

/// Music or Spotify that DeckHost was told to quit. No Now Playing script goes to it until it is
/// gone: an Apple event that reaches an app while it quits relaunches it in the background (the
/// script's `is running` check passes, the app exits between two events, the next one opens it).
/// Times are seconds on one monotonic clock.
public struct PlaybackQuitGuard: Equatable, Sendable {
    /// Scripts stay off this long after the quit request if the app never ends (it refused).
    public static let quitTimeout: Double = 10
    /// And this long after the app ended, while the running-app list may still name it.
    public static let afterTerminate: Double = 2

    private var blockedUntil: [PlaybackApp: Double] = [:]

    public init() {}

    public mutating func quitRequested(_ app: PlaybackApp, now: Double) {
        blockedUntil[app] = now + Self.quitTimeout
    }

    /// The app ended. Only shortens a block that a quit request started.
    public mutating func terminated(_ app: PlaybackApp, now: Double) {
        guard let until = blockedUntil[app], until > now else { return }
        blockedUntil[app] = now + Self.afterTerminate
    }

    public mutating func allowsScripts(_ app: PlaybackApp, now: Double) -> Bool {
        guard let until = blockedUntil[app] else { return true }
        if until > now { return false }
        blockedUntil[app] = nil
        return true
    }
}

// MARK: - One reading

public enum PlayerStatus: String, Equatable, Sendable {
    case playing, paused, stopped, off
}

/// One reading of an app's player, cleaned (security.md 5.6).
public struct NowPlayingSample: Equatable, Sendable {
    public var app: PlaybackApp
    public var status: PlayerStatus
    public var title: String?
    public var artist: String?
    public var album: String?
    public var duration: Double?
    public var position: Double?

    public static let maxTextLength = 80
    /// Longer than a day is garbage.
    static let maxSeconds = 86_400.0

    public init(app: PlaybackApp, status: PlayerStatus, title: String? = nil, artist: String? = nil,
                album: String? = nil, duration: Double? = nil, position: Double? = nil) {
        self.app = app
        self.status = status
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.position = position
    }

    /// What `nowPlayingScript` printed. Anything unexpected gives nil (unreadable) or leaves
    /// the field out; text is cleaned and cut to `maxTextLength`.
    public static func parse(app: PlaybackApp, output: String) -> NowPlayingSample? {
        guard output.utf8.count <= maxOutputBytes else { return nil }
        var line = Substring(output)
        while line.last == "\n" || line.last == "\r" { line = line.dropLast() }
        let fields = line.split(separator: "\u{1F}", omittingEmptySubsequences: false).map(String.init)
        let status: PlayerStatus
        switch fields[0] {
        case "playing": status = .playing
        case "paused": status = .paused
        case "stopped": status = .stopped
        case "off": status = .off
        case "fast forwarding", "rewinding": status = .paused  // shown, not moved on
        default: return nil
        }
        var s = NowPlayingSample(app: app, status: status)
        if fields.count == 1 { return s }  // stopped, off, or no readable track
        guard fields.count == 6, status == .playing || status == .paused else { return nil }
        s.title = text(fields[1])
        guard s.title != nil else { return NowPlayingSample(app: app, status: status) }
        s.artist = text(fields[2])
        s.album = text(fields[3])
        s.duration = seconds(fields[4]).flatMap { $0 > 0 ? $0 : nil }
        s.position = seconds(fields[5])
        if let d = s.duration, let p = s.position { s.position = min(p, d) }
        return s
    }

    /// Bound on what the read script may print.
    public static let maxOutputBytes = 4 * 1024

    static func text(_ s: String) -> String? {
        let printable = String(String.UnicodeScalarView(s.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0)
        }))
        let trimmed = printable.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(maxTextLength))
    }

    /// Whole milliseconds as printed by the script, to seconds in 0...`maxSeconds`.
    static func seconds(_ s: String) -> Double? {
        guard !s.isEmpty, s.count <= 12, s.allSatisfy({ $0.isASCII && $0.isNumber }), let ms = Double(s) else {
            return nil
        }
        return min(ms / 1_000, maxSeconds)
    }

    /// Same song: title, artist and album.
    public var trackKey: String { [title ?? "", artist ?? "", album ?? ""].joined(separator: "\u{1F}") }
}

// MARK: - Cover art (security.md 5.6)

public enum NowPlayingArtwork {
    /// Bound on cover bytes before DeckHost scales them down.
    public static let maxBytes = 2 * 1024 * 1024

    /// Bytes from what Music's `artworkScript` printed: `«data XXXX<hex>»`. Nil if malformed or
    /// over `maxBytes`.
    public static func rawData(fromScriptOutput output: String) -> Data? {
        var text = Substring(output)
        while text.last == "\n" || text.last == "\r" { text = text.dropLast() }
        guard text.hasPrefix("«data "), text.hasSuffix("»") else { return nil }
        let body = text.dropFirst(6).dropLast()
        guard body.count > 4 else { return nil }
        let hex = body.dropFirst(4).utf8  // 4-letter type code, e.g. JPEG, PNGf, tdta
        guard hex.count % 2 == 0, hex.count / 2 <= maxBytes else { return nil }
        var data = Data(capacity: hex.count / 2)
        var high: UInt8?
        for c in hex {
            let v: UInt8
            switch c {
            case 48...57: v = c - 48
            case 65...70: v = c - 55
            case 97...102: v = c - 87
            default: return nil
            }
            if let h = high { data.append(h << 4 | v); high = nil } else { high = v }
        }
        return data.isEmpty ? nil : data
    }

    /// The Spotify cover URL from `artworkScript`'s output, if allowed (security.md 5.6).
    public static func url(fromScriptOutput output: String) -> URL? {
        let line = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.utf8.count <= 512, let url = URL(string: line),
              PlaybackApp.isAllowedArtworkURL(url) else { return nil }
        return url
    }
}

// MARK: - What the card shows

/// Picks the app to show and keeps the position anchor (protocol.md 7.6): the anchor moves
/// only when the track or play state changes, or the real position drifts over `maxDrift`.
public struct NowPlayingTracker: Equatable, Sendable {
    public static let maxDrift = 2.0

    /// The app shown and sent the card's buttons; nil when none is running with a track.
    public private(set) var app: PlaybackApp?
    /// The card; nil when nothing plays (`NowPlaying.idle` is shown).
    public private(set) var shown: NowPlaying?
    private var trackKey: String?
    /// Latest reading per app.
    private var samples: [PlaybackApp: NowPlayingSample] = [:]

    public init() {}

    /// Stores a reading taken at `now` (Unix seconds, the Mac's wall clock). Returns true if the
    /// card changed (the host then sends `state.patch`).
    public mutating func update(_ sample: NowPlayingSample, now: Double) -> Bool {
        samples[sample.app] = sample
        return choose(now: now)
    }

    /// An app could not be read (no permission, script error): treat it as not playing.
    public mutating func unreadable(_ app: PlaybackApp, now: Double) -> Bool {
        update(NowPlayingSample(app: app, status: .off), now: now)
    }

    /// The track whose art the host should fetch now, if it has none yet.
    public var needsArtwork: (app: PlaybackApp, key: String)? {
        guard let app, let trackKey, shown?.artworkHash == nil, artworkTriedFor != trackKey else { return nil }
        return (app, trackKey)
    }
    private var artworkTriedFor: String?

    /// The host is fetching art for `key`; do not ask again for this track.
    public mutating func artworkRequested(key: String) { artworkTriedFor = key }

    /// Art for `key` is ready. Ignored if the track changed meanwhile. Returns true if shown.
    public mutating func setArtwork(hash: String, key: String) -> Bool {
        guard key == trackKey, shown != nil, shown?.artworkHash != hash else { return false }
        shown?.artworkHash = hash
        return true
    }

    private mutating func choose(now: Double) -> Bool {
        let withTrack = PlaybackApp.allCases.compactMap { samples[$0] }
            .filter { $0.title != nil && ($0.status == .playing || $0.status == .paused) }
        // Playing wins; then the app already shown; then any paused one.
        let pick = withTrack.first { $0.status == .playing }
            ?? withTrack.first { $0.app == app }
            ?? withTrack.first
        let before = shown
        guard let pick else {
            app = nil
            shown = nil
            trackKey = nil
            return before != nil
        }
        let playing = pick.status == .playing
        let key = pick.trackKey
        if pick.app != app || key != trackKey || shown == nil {
            // New track: new anchor, no art until the host fetches it.
            app = pick.app
            trackKey = key
            artworkTriedFor = nil
            shown = card(pick, now: now)
        } else if var card = shown {
            let predicted = card.position(at: now)
            let drifted: Bool
            switch (predicted, pick.position) {
            case let (p?, real?): drifted = abs(p - real) > Self.maxDrift
            case (nil, nil): drifted = false
            default: drifted = true
            }
            if card.playing != playing || drifted || card.duration != pick.duration {
                card.playing = playing
                card.position = pick.position
                card.positionAt = pick.position == nil ? nil : now
                card.duration = pick.duration
                shown = card
            }
        }
        return shown != before
    }

    /// A new track's card: no art until the host fetches it.
    private func card(_ s: NowPlayingSample, now: Double) -> NowPlaying {
        NowPlaying(title: s.title ?? "", artist: s.artist, album: s.album, duration: s.duration,
                   position: s.position, positionAt: s.position == nil ? nil : now,
                   playing: s.status == .playing)
    }
}
