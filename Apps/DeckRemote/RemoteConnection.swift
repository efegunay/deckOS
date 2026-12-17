import DeckCore
import Foundation
import Network
import UIKit

/// Finds the Mac over Bonjour (or, when Bonjour finds nothing, at its saved VPN address), opens
/// a pinned TLS 1.3 WebSocket and drives a DeckCore `RemoteSession` (protocol.md 2, 5, 8, 10;
/// security.md 4, 9). Main queue only.
final class RemoteConnection {
    enum Event {
        case status(String)
        case pairingCode(String)
        case paired(PairingRecord)
        case view(RemoteViewState)
        /// Checked icon bytes (protocol.md 7.4).
        case icon(hash: String, png: Data)
        /// The open icon request is answered; more may be asked for.
        case iconsIdle
        /// A Claude Code permission prompt for the card, or the end of one (protocol.md 7.7).
        case promptShow(PromptShowBody)
        case promptClear(PromptClearBody)
        /// The Mac's answer to typed text (protocol.md 7.8).
        case composeResult(ClaudeComposeResultBody)
        /// The target session's chat (protocol.md 7.9).
        case chat(ClaudeChatBody)
        /// The Mac refused "Write" for a session (protocol.md 7.8 "From a session").
        case selectFailed
        case disconnected
        /// Stop retrying; the user must act (re-pair, update an app).
        case failed(String)
    }

    var onEvent: (Event) -> Void = { _ in }

    private var target: Target
    private let signer: DeviceSigner
    private var browser: NWBrowser?
    private var nw: NWConnection?
    private var session: RemoteSession?
    private var timer: Timer?
    private var retryDelay = 0.5
    /// Backoff cap (protocol.md 8).
    private static let maxRetryDelay = 3.0
    /// Where each Mac answered last, by hostID, memory only (protocol.md 8): after a drop or a
    /// return to the foreground it is tried at once, before Bonjour. Pinning and the hostID
    /// check decide as on every path (security.md 4.1, T3); a wrong address only fails.
    private static var lastEndpoints: [String: NWEndpoint] = [:]
    /// The last address was tried in this round of retries; the next try uses Bonjour.
    private var triedLastEndpoint = false
    /// TCP connect timeouts: the remembered address should answer at once; others get longer.
    private static let lastEndpointTimeout = 2
    private static let connectTimeout = 6
    private var stopped = false
    /// Remote-access address (protocol.md 10). Same pinning and auth as on the local network.
    private let address: String?
    /// Counts `browse()` calls so an old VPN fallback timer does nothing.
    private var attempt = 0
    /// The Mac with our hostID showed a certificate other than the pinned one in the last
    /// handshake: its key changed (a new signature, security.md 14) or it is not our Mac (T3).
    private var pinRejected = false
    /// Handshakes in a row that failed the pin. Retrying goes on (a fake Bonjour ad must not stop
    /// the iPad, T3); from `pinHintAfter` on the status says what to do if the Mac's key changed.
    private var pinRejections = 0
    private static let pinHintAfter = 3
    static let pinHint = "The Mac found does not match its pinned identity. If you installed a new version on the "
        + "Mac, open Settings, tap \"Forget This Mac\" and pair again."
    /// Bonjour gets this long before the VPN address is tried.
    private static let bonjourHeadStart = 2.0

    enum Target {
        case pair(PairingInvite)
        case paired(PairingRecord)

        var hostID: String {
            switch self {
            case .pair(let i): return i.hostID
            case .paired(let r): return r.hostID
            }
        }

        var fingerprint: String {
            switch self {
            case .pair(let i): return i.fingerprint
            case .paired(let r): return r.fingerprint
            }
        }
    }

    init(target: Target, signer: DeviceSigner, address: String? = nil) {
        self.target = target
        self.signer = signer
        self.address = address.flatMap { RemoteHostAddress.isValid($0) ? $0 : nil }
    }

    static var now: Double { ProcessInfo.processInfo.systemUptime }
    static let actionFailedStatus = "Action did not run on Mac"

    func start() {
        stopped = false
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        browse()
    }

    /// Called when the app leaves the foreground: nothing is queued while away (K7).
    func stop() {
        stopped = true
        timer?.invalidate()
        browser?.cancel()
        browser = nil
        nw?.cancel()
        nw = nil
        session = nil
    }

    /// - Parameter t: when the touch began, if not now (a stacked tile sends `down` late,
    ///   protocol.md 7.6 "Stack").
    func press(controlID: String, event: KeyEvent, part: MediaPart? = nil, t: Double? = nil, velocity: Double? = nil) {
        perform(session?.press(controlID: controlID, event: event, t: t ?? Self.now, part: part, velocity: velocity) ?? [])
        // A press after silence checks the line at once (protocol.md 5.3 "Probe on press").
        if event == .down { perform(session?.probe(now: Self.now) ?? []) }
    }

    func fader(controlID: String, phase: FaderPhase, value: Double) {
        perform(session?.fader(controlID: controlID, phase: phase, value: value, t: Self.now) ?? [])
    }

    /// Icons the app does not have in its cache (protocol.md 7.4).
    func requestIcons(_ hashes: [String]) {
        perform(session?.requestIcons(hashes) ?? [])
    }

    func rotary(controlID: String, delta: Int) {
        perform(session?.rotary(controlID: controlID, delta: delta, t: Self.now) ?? [])
    }

    /// Swipe or page dot (protocol.md 7.3). The Mac decides; nothing is queued (6.5).
    func requestPage(_ body: PageRequestBody) {
        perform(session?.requestPage(body) ?? [])
    }

    /// The Mac accepts "stay on this page" (protocol.md 7.3 "Sabitleme").
    var supportsPagePin: Bool { session?.hostSupportsPagePin ?? false }

    /// The Mac accepts typed text (`claudeCompose.v1`, protocol.md 7.8).
    var supportsCompose: Bool { session?.hostSupportsCompose ?? false }

    /// The Mac takes "Write" from a session's detail (`claudeSession.v1`, protocol.md 7.8).
    var supportsSessionCompose: Bool { session?.hostSupportsSessionCompose ?? false }

    /// "Write" in a session's detail: that session becomes the target. Never queued (K7).
    func selectSession(channelID: Int) -> Bool {
        let out = session?.select(channelID: channelID) ?? []
        perform(out)
        return !out.isEmpty
    }

    /// Typed text from the "Write…" sheet. False if nothing went out (not connected, another
    /// one still waits, or the text breaks the rule); never queued (K7).
    func compose(controlID: String?, text: String) -> Bool {
        let out = session?.compose(controlID: controlID, text: text) ?? []
        perform(out)
        return !out.isEmpty
    }

    /// The sheet gave up waiting; a late answer is ignored.
    func abandonCompose() {
        session?.abandonCompose()
    }

    /// "Allow" or "Deny" on the card. Sent only on the live connection; never queued (K7).
    func answerPrompt(promptID: String, allow: Bool) {
        perform(session?.answerPrompt(promptID: promptID, allow: allow) ?? [])
    }

    // MARK: Discovery

    private func browse() {
        guard !stopped, nw == nil else { return }
        if case .paired = target, !triedLastEndpoint, let last = Self.lastEndpoints[target.hostID] {
            triedLastEndpoint = true
            return connect(to: last, timeout: Self.lastEndpointTimeout)
        }
        onEvent(.status(showPinHint ? Self.pinHint : "Looking for Mac…"))
        browser?.cancel()
        let b = NWBrowser(for: .bonjourWithTXTRecord(type: DeckProtocol.bonjourServiceType, domain: nil),
                          using: .tcp)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self, self.nw == nil else { return }
            // TXT `hid` only picks the candidate; the pinned fingerprint decides (T3).
            let match = results.first { result in
                if case .bonjour(let txt) = result.metadata { return txt["hid"] == self.target.hostID }
                return false
            }
            if let match { self.connect(to: match.endpoint) }
        }
        browser = b
        b.start(queue: .main)
        // Bonjour does not cross a VPN: after a short head start, try the saved address on the
        // fixed port. TLS pinning and the hostID check work the same way (security.md 9).
        attempt += 1
        let current = attempt
        if let address, let port = NWEndpoint.Port(rawValue: DeckProtocol.port) {
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.bonjourHeadStart) { [weak self] in
                guard let self, !self.stopped, self.nw == nil, self.attempt == current else { return }
                self.connect(to: .hostPort(host: NWEndpoint.Host(address), port: port))
            }
        }
    }

    private func connect(to endpoint: NWEndpoint, timeout: Int = connectTimeout) {
        browser?.cancel()
        browser = nil
        onEvent(.status(showPinHint ? Self.pinHint : "Connecting…"))
        pinRejected = false
        let c = NWConnection(to: endpoint, using: parameters(timeout: timeout))
        nw = c
        c.stateUpdateHandler = { [weak self, weak c] state in
            guard let self, let c, c === self.nw else { return }
            switch state {
            case .ready: self.ready(c)
            case .failed, .cancelled: self.dropped()
            case .waiting: c.cancel()
            default: break
            }
        }
        c.start(queue: .main)
    }

    private func parameters(timeout: Int) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let sec = tls.securityProtocolOptions
        sec_protocol_options_set_min_tls_protocol_version(sec, .TLSv13)
        let pinned = Base64URL.decode(target.fingerprint) ?? Data()
        // Pinning: only the SPKI fingerprint from the QR is trusted; no chain, no host name
        // (security.md 4.1). Any other certificate fails the handshake.
        sec_protocol_options_set_verify_block(sec, { [weak self] _, trust, complete in
            let leafTrust = sec_trust_copy_ref(trust).takeRetainedValue()
            let matches = Self.leafMatches(trust: leafTrust, pinned: pinned)
            if !matches { self?.pinRejected = true }
            complete(matches)
        }, .main)
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = timeout
        let params = NWParameters(tls: tls, tcp: tcp)
        let ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        ws.maximumMessageSize = Limits.frameBytesAfterAuth
        params.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
        params.includePeerToPeer = false
        return params
    }

    static func leafMatches(trust: SecTrust, pinned: Data) -> Bool {
        guard let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate], let leaf = chain.first,
              let key = SecCertificateCopyKey(leaf),
              let x963 = SecKeyCopyExternalRepresentation(key, nil) as Data?,
              let fp = DeckCrypto.fingerprint(p256X963: x963).flatMap(Base64URL.decode) else { return false }
        return DeckCrypto.constantTimeEquals(fp, pinned)
    }

    private func ready(_ c: NWConnection) {
        guard let cb = channelBinding(c) else { return c.cancel() }
        let mode: RemoteSession.Mode
        switch target {
        case .pair(let invite): mode = .pair(invite, deviceName: UIDevice.current.name)
        case .paired(let record): mode = .connect(hostID: record.hostID)
        }
        let bounds = UIScreen.main.bounds
        let screen = ScreenInfo(width: bounds.width, height: bounds.height, scale: UIScreen.main.scale)
        let s = RemoteSession(mode: mode, signer: signer, channelBinding: cb, app: Self.appInfo,
                              device: DeviceInfo(kind: DeckStyle.isPhone ? "iphone" : "ipad",
                                                 name: UIDevice.current.name, screen: screen),
                              now: Self.now)
        session = s
        retryDelay = 0.5
        onEvent(.status("Verifying…"))
        perform(s.start())
        receive(c)
    }

    static var appInfo: AppInfo {
        let info = Bundle.main.infoDictionary
        return AppInfo(name: "DeckRemote", version: info?["CFBundleShortVersionString"] as? String ?? "0",
                       build: info?["CFBundleVersion"] as? String ?? "0")
    }

    private func receive(_ c: NWConnection) {
        c.receiveMessage { [weak self] content, context, _, error in
            guard let self, c === self.nw else { return }
            if error != nil { return c.cancel() }
            let meta = context?.protocolMetadata(definition: NWProtocolWebSocket.definition)
                as? NWProtocolWebSocket.Metadata
            switch meta?.opcode {
            case .text?: self.perform(self.session?.receive(content ?? Data(), now: Self.now) ?? [])
            case .ping?, .pong?: break
            default: return c.cancel()
            }
            if c === self.nw { self.receive(c) }
        }
    }

    private func perform(_ outputs: [RemoteOutput]) {
        for output in outputs {
            switch output {
            case .send(let data):
                let meta = NWProtocolWebSocket.Metadata(opcode: .text)
                let ctx = NWConnection.ContentContext(identifier: "deckos", metadata: [meta])
                nw?.send(content: data, contentContext: ctx, isComplete: true, completion: .idempotent)
            case .showPairingCode(let code):
                onEvent(.pairingCode(code))
            case .paired(let deviceID):
                if case .pair(let invite) = target {
                    let record = PairingRecord(hostID: invite.hostID, fingerprint: invite.fingerprint,
                                               hostName: invite.hostName, deviceID: deviceID, address: address)
                    // From now on reconnects authenticate; the invite is never used again.
                    target = .paired(record)
                    onEvent(.paired(record))
                }
            case .authenticated:
                pinRejections = 0
                // Pinned and authenticated: this address is our Mac's (protocol.md 8).
                if let endpoint = nw?.currentPath?.remoteEndpoint {
                    Self.lastEndpoints[target.hostID] = endpoint
                }
                triedLastEndpoint = false
                onEvent(.status("Connected"))
            case .view(let v):
                onEvent(.view(v))
            case .icon(let hash, let png):
                onEvent(.icon(hash: hash, png: png))
            case .iconsIdle:
                onEvent(.iconsIdle)
            case .promptShow(let body):
                onEvent(.promptShow(body))
            case .promptClear(let body):
                onEvent(.promptClear(body))
            case .composeResult(let body):
                onEvent(.composeResult(body))
            case .chat(let body):
                onEvent(.chat(body))
            case .selectFailed:
                onEvent(.selectFailed)
            case .hostError(let e):
                if e.code == .actionFailed { onEvent(.status(Self.actionFailedStatus)) }
            case .close(let reason):
                fail(reason)
            }
        }
    }

    private func fail(_ reason: RemoteFailure) {
        let message: String?
        switch reason {
        case .authFailed: message = "The Mac does not know this iPad. Pair again."
        case .pairingRejected: message = "Pairing was denied."
        case .pairingClosed: message = "Pairing is off on the Mac, or the code expired."
        case .hostMismatch: message = "The Mac found is not the paired Mac."
        case .versionUnsupported(let hostIsOlder):
            message = hostIsOlder ? "Update deckOS on the Mac." : "Update deckOS on the iPad."
        case .busy, .protocolError, .timeout: message = nil   // retry
        }
        if let message {
            stop()
            onEvent(.failed(message))
        } else {
            nw?.cancel()
        }
    }

    private var showPinHint: Bool { pinRejections >= Self.pinHintAfter }

    private func dropped() {
        nw = nil
        session = nil
        onEvent(.disconnected)
        guard !stopped else { return }
        // Only a new pairing (QR shown on the Mac) trusts another key; never trusted here.
        if pinRejected, case .paired = target {
            pinRejections += 1
            if showPinHint { onEvent(.status(Self.pinHint)) }
        } else {
            pinRejections = 0
        }
        // Backoff 0.5 s doubling to 3 s (protocol.md 8). Pairing is one attempt only.
        if case .pair = target { return fail(.pairingClosed) }
        let delay = retryDelay
        retryDelay = min(retryDelay * 2, Self.maxRetryDelay)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.browse() }
    }

    private func tick() {
        perform(session?.tick(now: Self.now) ?? [])
    }
}

/// `cb` = TLS-Exporter("EXPORTER-deckos-v1", no context, 32) (security.md 4.2 step 4).
func channelBinding(_ nw: NWConnection) -> Data? {
    guard let meta = nw.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata else {
        return nil
    }
    let label = DeckCrypto.exporterLabel
    let secret = label.withCString { ptr in
        sec_protocol_metadata_create_secret(meta.securityProtocolMetadata, label.utf8.count, ptr,
                                            DeckCrypto.channelBindingLength)
    }
    guard let secret else { return nil }
    let data = Data(secret as DispatchData)
    return data.count == DeckCrypto.channelBindingLength ? data : nil
}
