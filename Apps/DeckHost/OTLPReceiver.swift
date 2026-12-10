import DeckCore
import Foundation
import Network
import os

/// A tiny OTLP/HTTP JSON receiver for Claude Code's metrics (protocol.md 7.6, security.md 5.3).
/// Listens on 127.0.0.1:4318 only, accepts `POST /v1/metrics`, keeps only
/// `claude_code.token.usage`, and answers every request with an empty body. Separate from the
/// deckOS listener; nothing here reaches the network. Main queue only.
final class OTLPReceiver {
    static let port: UInt16 = 4318
    /// Open connections at once; more are closed at once.
    static let maxConnections = 4
    /// A connection that has not sent a whole request by then is closed.
    static let timeout: TimeInterval = 10

    /// Called on the main queue with the newest rate, after data or every few seconds while
    /// there is any.
    var onChange: (ClaudeTokenRate) -> Void = { _ in }
    /// Why the listener is not running (port taken), for the menu.
    private(set) var failure: String?
    var onFailureChange: () -> Void = {}

    private let log = Logger(subsystem: "com.efegunay.deckos.host", category: "otlp")
    private var listener: NWListener?
    private var open: [ObjectIdentifier: NWConnection] = [:]
    private var tracker = ClaudeTokenTracker()
    private var last: ClaudeTokenRate?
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
                    self.failure = "127.0.0.1:\(Self.port) kullanımda; token/dk kutucuğu veri alamaz."
                    self.onFailureChange()
                    self.listener?.cancel()
                    self.listener = nil
                }
            }
            l.start(queue: .main)
            listener = l
        } catch {
            failure = "Token alıcısı açılamadı: \(error.localizedDescription)"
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
        guard r.path == "/v1/metrics" else { return 404 }
        guard r.method == "POST" else { return 405 }
        guard r.headers["content-type"]?.lowercased().hasPrefix("application/json") == true else { return 415 }
        guard let points = OTLPTokenUsage.parse(r.body) else { return 400 }
        tracker.record(points, at: Date().timeIntervalSince1970)
        publish()
        return 200
    }

    private func reply(_ c: NWConnection, status: Int) {
        c.send(content: LocalHTTP.response(status: status), completion: .contentProcessed { _ in c.cancel() })
    }

    private func publish() {
        guard tracker.hasData else { return }
        let rate = tracker.rate(now: Date().timeIntervalSince1970)
        guard rate != last else { return }
        last = rate
        onChange(rate)
    }
}
