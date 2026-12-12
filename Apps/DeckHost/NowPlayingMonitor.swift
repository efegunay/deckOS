import AppKit
import DeckCore
import os

/// Reads what Music or Spotify plays for the Now Playing card (protocol.md 7.6, security.md 5.6).
/// The scripts are DeckCore's fixed text, run with `/usr/bin/osascript` (argv, no shell) and a
/// 3 s limit, so a hung app cannot block DeckHost. Nothing runs unless a `media.nowPlaying`
/// tile exists, and a script is only sent to an app that already runs.
final class NowPlayingMonitor {
    /// One reading per app, on the main queue. Nil: the app runs but could not be read.
    var onSample: ((PlaybackApp, NowPlayingSample?) -> Void)?
    /// Turned on while the config has a Now Playing tile.
    var enabled = false {
        didSet { if enabled && !oldValue { refreshSoon() } }
    }
    /// Set by the owner after each reading: read every 3 s while playing, otherwise 15 s.
    var playing = false

    private let log = Logger(subsystem: "com.efegunay.deckos.host", category: "nowplaying")
    private var timer: Timer?
    private var lastRead: Double = -.infinity
    private var reading = false
    /// A read was asked for while one ran: read again when it ends.
    private var readAgain = false
    private var observers: [NSObjectProtocol] = []
    /// Apps DeckHost is quitting get no script (security.md 5.6): one would relaunch them.
    private var quitGuard = PlaybackQuitGuard()
    /// Scripts running per app; a quit waits for that app's to end.
    private var inFlight: [PlaybackApp: Int] = [:]
    private var waitingQuits: [PlaybackApp: [() -> Void]] = [:]

    static let scriptTimeout: TimeInterval = 3
    /// Hex of a 2 MB cover plus the `«data ...»` wrapper.
    static let artworkOutputBytes = NowPlayingArtwork.maxBytes * 2 + 64
    static let artworkPixels: CGFloat = 256

    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    func start() {
        // The apps' change notifications only trigger a read; their content is never used.
        let distributed = DistributedNotificationCenter.default()
        for app in PlaybackApp.allCases {
            observers.append(distributed.addObserver(forName: Notification.Name(app.changeNotification),
                                                     object: nil, queue: .main) { [weak self] _ in
                self?.refreshSoon()
            })
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard let id = app?.bundleIdentifier, let playback = PlaybackApp(rawValue: id) else { return }
                if name == NSWorkspace.didTerminateApplicationNotification {
                    self?.quitGuard.terminated(playback, now: Self.now)
                }
                self?.refreshSoon()
            })
        }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Read now, at most once a second (security.md 5.6).
    func refreshSoon() {
        guard enabled else { return }
        let wait = max(0, lastRead + 1 - Self.now)
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in self?.read() }
    }

    private func tick() {
        guard enabled else { return }
        let interval: Double = playing ? 3 : 15
        if Self.now - lastRead >= interval { read() }
    }

    private func read() {
        guard enabled else { return }
        if reading { readAgain = true; return }
        guard Self.now - lastRead >= 1 else { return }
        reading = true
        lastRead = Self.now
        var left = PlaybackApp.allCases.count
        for app in PlaybackApp.allCases {
            // Never send a script to an app that is not running: `tell` would launch it.
            guard canScript(app) else {
                onSample?(app, NowPlayingSample(app: app, status: .off))
                left -= 1
                continue
            }
            runScript(app, app.nowPlayingScript, maxBytes: NowPlayingSample.maxOutputBytes) { [weak self] output in
                guard let self else { return }
                self.onSample?(app, output.flatMap { NowPlayingSample.parse(app: app, output: $0) })
                left -= 1
                if left == 0 { self.finishRead() }
            }
        }
        if left == 0 { finishRead() }
    }

    private func finishRead() {
        reading = false
        if readAgain {
            readAgain = false
            refreshSoon()
        }
    }

    static func isRunning(_ app: PlaybackApp) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).isEmpty
    }

    /// Running, and not being quit by DeckHost (security.md 5.6).
    private func canScript(_ app: PlaybackApp) -> Bool {
        Self.isRunning(app) && quitGuard.allowsScripts(app, now: Self.now)
    }

    // MARK: Quit

    /// Quits an app for a deckOS key. For Music or Spotify, no script goes to it from now on and
    /// `terminate` runs once its scripts in flight ended (at most `scriptTimeout`): an Apple event
    /// that reaches it while it quits would open it again (security.md 5.6).
    func quit(bundleID: String?, then terminate: @escaping () -> Void) {
        guard let app = bundleID.flatMap(PlaybackApp.init(rawValue:)) else { return terminate() }
        quitGuard.quitRequested(app, now: Self.now)
        guard inFlight[app, default: 0] > 0 else { return terminate() }
        waitingQuits[app, default: []].append(terminate)
        // The script times out by then anyway; never hold a quit longer.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.scriptTimeout + 0.5) { [weak self] in
            self?.runWaitingQuits(app)
        }
    }

    private func runWaitingQuits(_ app: PlaybackApp) {
        let waiting = waitingQuits.removeValue(forKey: app) ?? []
        for terminate in waiting { terminate() }
    }

    /// `runScript` counted per app, so a quit can wait for it.
    private func runScript(_ app: PlaybackApp, _ source: String, maxBytes: Int,
                           completion: @escaping (String?) -> Void) {
        inFlight[app, default: 0] += 1
        Self.runScript(source, maxBytes: maxBytes) { [weak self] output in
            if let self {
                self.inFlight[app, default: 1] -= 1
                if self.inFlight[app] == 0 {
                    self.inFlight[app] = nil
                    self.runWaitingQuits(app)
                }
            }
            completion(output)
        }
    }

    // MARK: Cover art

    /// Fetches the cover of the track `key` as a PNG of at most `Limits.iconMaxBytes`, or nil.
    /// The player is read again afterwards: if the track changed meanwhile, the cover is dropped.
    func fetchArtwork(_ app: PlaybackApp, key: String, completion: @escaping (Data?) -> Void) {
        fetchCurrentArtwork(app) { [weak self] png in
            guard let png, let self, self.canScript(app) else { return completion(nil) }
            self.runScript(app, app.nowPlayingScript, maxBytes: NowPlayingSample.maxOutputBytes) { output in
                let sample = output.flatMap { NowPlayingSample.parse(app: app, output: $0) }
                completion(sample?.trackKey == key ? png : nil)
            }
        }
    }

    private func fetchCurrentArtwork(_ app: PlaybackApp, completion: @escaping (Data?) -> Void) {
        guard canScript(app) else { return completion(nil) }
        let maxBytes = app == .music ? Self.artworkOutputBytes : 1024
        runScript(app, app.artworkScript, maxBytes: maxBytes) { output in
            guard let output else { return completion(nil) }
            switch app {
            case .music:
                completion(NowPlayingArtwork.rawData(fromScriptOutput: output).flatMap(Self.png))
            case .spotify:
                guard let url = NowPlayingArtwork.url(fromScriptOutput: output) else { return completion(nil) }
                BoundedDownloader.artwork.get(url) { data in completion(data.flatMap(Self.png)) }
            }
        }
    }

    /// Scales any image macOS can read to a square PNG within the icon limit (protocol.md 7.4).
    static func png(_ data: Data) -> Data? {
        guard let image = NSImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        for side in [artworkPixels, 192, 128] {
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(side), pixelsHigh: Int(side),
                                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
                return nil
            }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            // Fill the square, cropping the longer side (like the lock screen card).
            let scale = max(side / image.size.width, side / image.size.height)
            let w = image.size.width * scale, h = image.size.height * scale
            image.draw(in: NSRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
            NSGraphicsContext.restoreGraphicsState()
            if let png = rep.representation(using: .png, properties: [:]), png.count <= Limits.iconMaxBytes {
                return png
            }
        }
        return nil
    }

    // MARK: osascript

    /// Runs fixed script text with `osascript -e` (K3: nothing from the network goes into it).
    /// Calls back on the main queue with stdout, or nil on failure, timeout or too much output.
    static func runScript(_ source: String, maxBytes: Int, completion: @escaping (String?) -> Void) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        do {
            try process.run()
        } catch {
            return DispatchQueue.main.async { completion(nil) }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + scriptTimeout) {
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global(qos: .utility).async {
            var output = Data()
            let handle = pipe.fileHandleForReading
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                output.append(chunk)
                if output.count > maxBytes {
                    process.terminate()
                    break
                }
            }
            process.waitUntilExit()
            let ok = process.terminationReason == .exit && process.terminationStatus == 0 && output.count <= maxBytes
            let text = ok ? String(data: output, encoding: .utf8) : nil
            DispatchQueue.main.async { completion(text) }
        }
    }
}
