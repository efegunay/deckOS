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
                guard let id = app?.bundleIdentifier, PlaybackApp(rawValue: id) != nil else { return }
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
            guard Self.isRunning(app) else {
                onSample?(app, NowPlayingSample(app: app, status: .off))
                left -= 1
                continue
            }
            Self.runScript(app.nowPlayingScript, maxBytes: NowPlayingSample.maxOutputBytes) { [weak self] output in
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

    // MARK: Cover art

    /// Fetches the cover of the track `key` as a PNG of at most `Limits.iconMaxBytes`, or nil.
    /// The player is read again afterwards: if the track changed meanwhile, the cover is dropped.
    func fetchArtwork(_ app: PlaybackApp, key: String, completion: @escaping (Data?) -> Void) {
        fetchCurrentArtwork(app) { png in
            guard let png else { return completion(nil) }
            Self.runScript(app.nowPlayingScript, maxBytes: NowPlayingSample.maxOutputBytes) { output in
                let sample = output.flatMap { NowPlayingSample.parse(app: app, output: $0) }
                completion(sample?.trackKey == key ? png : nil)
            }
        }
    }

    private func fetchCurrentArtwork(_ app: PlaybackApp, completion: @escaping (Data?) -> Void) {
        guard Self.isRunning(app) else { return completion(nil) }
        let maxBytes = app == .music ? Self.artworkOutputBytes : 1024
        Self.runScript(app.artworkScript, maxBytes: maxBytes) { output in
            guard let output else { return completion(nil) }
            switch app {
            case .music:
                completion(NowPlayingArtwork.rawData(fromScriptOutput: output).flatMap(Self.png))
            case .spotify:
                guard let url = NowPlayingArtwork.url(fromScriptOutput: output) else { return completion(nil) }
                ArtworkDownloader.shared.get(url) { data in completion(data.flatMap(Self.png)) }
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

/// Downloads Spotify covers (security.md 5.6): allowed URLs only, no cookies or cache, no
/// redirects, 5 s, and the transfer stops once it passes `NowPlayingArtwork.maxBytes`.
final class ArtworkDownloader: NSObject, URLSessionDataDelegate {
    static let shared = ArtworkDownloader()

    private struct Transfer {
        var data = Data()
        let completion: (Data?) -> Void
    }
    /// Touched only on the session's serial delegate queue.
    private var transfers: [Int: Transfer] = [:]
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        return q
    }()

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 5
        return URLSession(configuration: config, delegate: self, delegateQueue: queue)
    }()

    /// Calls back on the main queue with the body, or nil.
    func get(_ url: URL, completion: @escaping (Data?) -> Void) {
        guard PlaybackApp.isAllowedArtworkURL(url) else { return completion(nil) }
        let task = session.dataTask(with: url)
        queue.addOperation {
            self.transfers[task.taskIdentifier] = Transfer { data in DispatchQueue.main.async { completion(data) } }
            task.resume()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let http = response as? HTTPURLResponse
        let ok = http?.statusCode == 200 && response.expectedContentLength <= Int64(NowPlayingArtwork.maxBytes)
        completionHandler(ok ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard var t = transfers[dataTask.taskIdentifier] else { return }
        t.data.append(data)
        transfers[dataTask.taskIdentifier] = t
        if t.data.count > NowPlayingArtwork.maxBytes { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let t = transfers.removeValue(forKey: task.taskIdentifier) else { return }
        let ok = error == nil && !t.data.isEmpty && t.data.count <= NowPlayingArtwork.maxBytes
        t.completion(ok ? t.data : nil)
    }

    /// No redirects: the cover must come from the allowed host itself.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
