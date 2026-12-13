import DeckCore
import Foundation
import Network
import os

/// A tiny OTLP/HTTP JSON receiver for Claude Code's metrics (protocol.md 7.6, security.md 5.3).
/// Listens on 127.0.0.1:4318 only, accepts `POST /v1/metrics`, keeps only
/// `claude_code.token.usage`, and `POST /v1/claude/hooks` from the Claude Code hook script (session
/// list, security.md 5.4), `POST /v1/codex/hooks` from the Codex hook script (Codex page,
/// security.md 5.15) and token-checked `POST /v1/push/<name>` (push tiles, security.md 5.11).
/// Answers every request with an empty JSON object. Separate from the
/// deckOS listener; nothing here reaches the network. Main queue only.
final class OTLPReceiver {
    static let port: UInt16 = 4318
    /// Open connections at once; more are closed at once.
    static let maxConnections = 16
    /// A connection that has not sent a whole request by then is closed.
    static let timeout: TimeInterval = 10

    /// Called on the main queue with the newest rate, after data or every few seconds while
    /// there is any.
    var onChange: (ClaudeTokenRate) -> Void = { _ in }
    /// Called on the main queue with the session list after each Claude Code hook
    /// (security.md 5.4), and when stale sessions drop out.
    var onSessionsChange: ([ClaudeSessionInfo]) -> Void = { _ in }
    /// Called on the main queue with the Codex page's data after each Codex hook, and every few
    /// seconds while there is any (the rate falls, sessions go stale, the day turns).
    var onCodexChange: (CodexActivitySnapshot) -> Void = { _ in }
    /// Called on the main queue with the Antigravity page's data after each Antigravity hook, and
    /// every few seconds while there is any.
    var onAntigravityChange: (AntigravityActivitySnapshot) -> Void = { _ in }
    /// A pushed value for a configured name (security.md 5.11). Returns the HTTP status (200,
    /// or 429 past the rate limit).
    var onPush: (String, PushValue) -> Int = { _, _ in 404 }
    /// Names `push` tiles show; any other name gets 404.
    var pushNames: Set<String> = []
    /// The push token from `push-auth`; nil refuses every push (401).
    var pushToken: String?
    /// Why the listener is not running (port taken), for the menu.
    private(set) var failure: String?
    var onFailureChange: () -> Void = {}

    private let log = Logger(subsystem: "com.efegunay.deckos.host", category: "otlp")
    private var listener: NWListener?
    private var open: [ObjectIdentifier: NWConnection] = [:]
    private var tracker = ClaudeTokenTracker()
    private var last: ClaudeTokenRate?
    private var sessions = ClaudeSessionTracker()
    private var lastSessions: [ClaudeSessionInfo]?
    private var codex = CodexActivity()
    private var codexSeen = false
    private var lastCodex: CodexActivitySnapshot?
    private var antigravity = AntigravityActivity()
    private var antigravitySeen = false
    private var lastAntigravity: AntigravityActivitySnapshot?
    private var timer: Timer?

    func start() {
        let params = NWParameters.tcp
        // Loopback only: other machines can never reach it (security.md 5.3).
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback),
                                                           port: NWEndpoint.Port(rawValue: Self.port)!)
        params.allowLocalEndpointReuse = false
        do {
            let l = try NWListener(using: params)
            l.newConnectionHandler = { [weak self] c in self?.accept(c) }
            l.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                if case .failed(let error) = state {
                    self.log.error("OTLP listener failed: \(String(describing: error), privacy: .public)")
                    self.failure = "Could not open 127.0.0.1:\(Self.port) (it may be in use); the tokens/min and "
                        + "session list tiles get no data until DeckHost is opened again."
                    self.onFailureChange()
                    self.listener?.cancel()
                    self.listener = nil
                }
            }
            l.start(queue: .main)
            listener = l
        } catch {
            failure = "Could not open the token receiver: \(error.localizedDescription)"
            onFailureChange()
        }
        // The rate falls as time passes even without new data.
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.publish() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func accept(_ c: NWConnection) {
        guard open.count < Self.maxConnections else {
            c.cancel()
            return
        }
        let id = ObjectIdentifier(c)
        open[id] = c
        c.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.open[id] = nil
            default: break
            }
        }
        c.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.timeout) { [weak c] in c?.cancel() }
        receive(c, buffer: Data())
    }

    private func receive(_ c: NWConnection, buffer: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, done, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            switch LocalHTTP.parse(buffer) {
            case .incomplete:
                if done || error != nil { c.cancel() } else { self.receive(c, buffer: buffer) }
            case .reject(let status):
                self.reply(c, status: status)
            case .request(let r):
                self.reply(c, status: self.handle(r))
            }
        }
    }

    private func handle(_ r: LocalHTTPRequest) -> Int {
        if r.path.hasPrefix(PushEndpoint.pathPrefix) {
            // Token before name: without it nobody learns which names exist (security.md 5.11).
            if let status = PushEndpoint.check(r, port: Self.port, token: pushToken, configured: pushNames) {
                return status
            }
            guard let name = PushEndpoint.name(fromPath: r.path),
                  let value = PushValue.parse(r.body, now: Date().timeIntervalSince1970) else { return 400 }
            return onPush(name, value)
        }
        let paths: Set<String> = [LocalHTTP.metricsPath, LocalHTTP.hooksPath, CodexHooks.path, AntigravityHooks.path]
        if let status = LocalHTTP.checkLocalRequest(r, port: Self.port, paths: paths) { return status }
        if r.path == LocalHTTP.hooksPath {
            // Unknown events and bad bodies still get 200: a hook error would only add noise
            // in Claude Code, and nothing here can change what Claude Code does.
            if let event = ClaudeHookEvent.parse(r.body) {
                sessions.apply(event, at: Date().timeIntervalSince1970)
                publishSessions()
            }
            return 200
        }
        if r.path == CodexHooks.path {
            // Same as Claude's hooks: always 200, the body only feeds the Codex page (5.15).
            if let hook = CodexHook.parse(r.body) {
                codex.apply(hook, at: Date().timeIntervalSince1970, timeZone: .current)
                codexSeen = true
                publishCodex()
            }
            return 200
        }
        if r.path == AntigravityHooks.path {
            // Same as Codex hooks: always 200, the body only feeds the Antigravity page (5.21).
            if let hook = AntigravityHook.parse(r.body) {
                antigravity.apply(hook, at: Date().timeIntervalSince1970, timeZone: .current)
                antigravitySeen = true
                publishAntigravity()
            }
            return 200
        }
        guard let points = OTLPTokenUsage.parse(r.body) else { return 400 }
        let now = Date().timeIntervalSince1970
        tracker.record(points, at: now)
        // Per-session totals for the session detail, only for listed sessions (security.md 5.4).
        sessions.record(points, at: now)
        publish()
        return 200
    }

    private func reply(_ c: NWConnection, status: Int) {
        c.send(content: LocalHTTP.response(status: status), completion: .contentProcessed { _ in c.cancel() })
    }

    private func publishSessions() {
        guard sessions.hasData else { return }
        let list = sessions.list(now: Date().timeIntervalSince1970)
        guard list != lastSessions else { return }
        lastSessions = list
        onSessionsChange(list)
    }

    private func publishCodex() {
        guard codexSeen else { return }
        let snapshot = codex.snapshot(now: Date().timeIntervalSince1970, timeZone: .current)
        guard snapshot != lastCodex else { return }
        lastCodex = snapshot
        onCodexChange(snapshot)
    }

    private func publishAntigravity() {
        guard antigravitySeen else { return }
        let snapshot = antigravity.snapshot(now: Date().timeIntervalSince1970, timeZone: .current)
        guard snapshot != lastAntigravity else { return }
        lastAntigravity = snapshot
        onAntigravityChange(snapshot)
    }

    private func publish() {
        publishSessions()
        publishCodex()
        publishAntigravity()
        guard tracker.hasData else { return }
        let rate = tracker.rate(now: Date().timeIntervalSince1970)
        guard rate != last else { return }
        last = rate
        onChange(rate)
    }
}
