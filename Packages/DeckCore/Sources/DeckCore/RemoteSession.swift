import Foundation

/// Why the remote ended a connection. The app turns these into text (protocol.md 3).
public enum RemoteFailure: Equatable, Sendable {
    /// The host's `hello` named another `hostID` (security.md T3).
    case hostMismatch
    case versionUnsupported(hostIsOlder: Bool)
    case authFailed
    case pairingRejected
    case pairingClosed
    case busy
    case protocolError
    case timeout
}

/// What a `RemoteSession` asks the iPad app to do.
public enum RemoteOutput: Equatable, Sendable {
    case send(Data)
    case close(RemoteFailure)
    /// Show this 6-digit code while the Mac asks for "Add" (security.md 4.2 step 7).
    case showPairingCode(String)
    /// The host accepted this device; store the pairing (fingerprint, hostID, deviceID).
    case paired(deviceID: String)
    case authenticated
    /// New view state to draw.
    case view(RemoteViewState)
    /// An `error` the host sent that does not end the connection (e.g. `action_failed`).
    case hostError(ErrorBody)
    /// Checked icon bytes (protocol.md 7.4): SHA-256 matches `hash`, PNG, within the size limit.
    case icon(hash: String, png: Data)
    /// The open `icon.request` got all its answers; the app may ask for more.
    case iconsIdle
    /// A Claude Code permission prompt to show on the card (protocol.md 7.7).
    case promptShow(PromptShowBody)
    /// Close the card of this prompt; unknown IDs are ignored.
    case promptClear(PromptClearBody)
    /// The answer to the open `claude.compose` (protocol.md 7.8). An `error` answering it, or
    /// the connection closing, counts as not sent.
    case composeResult(ClaudeComposeResultBody)
    /// The host refused the open `claude.select` (protocol.md 7.8 "From a session").
    case selectFailed
    /// The target session's chat to show in the "Write…" sheet (protocol.md 7.9); at most
    /// `ClaudeChat.maxEntries` entries.
    case chat(ClaudeChatBody)
}

/// The iPad side of one connection (protocol.md 5-7, security.md 4.2-4.3). Pure state machine;
/// DeckRemote feeds it frames and performs the outputs. The TLS layer must already have pinned
/// the host fingerprint before any frame reaches it.
public final class RemoteSession {
    public enum Mode: Equatable, Sendable {
        /// First connection after scanning the QR.
        case pair(PairingInvite, deviceName: String)
        /// A paired host.
        case connect(hostID: String)
    }

    public let mode: Mode
    public private(set) var isPaired: Bool
    public private(set) var isAuthenticated = false
    public private(set) var view: RemoteViewState?
    public private(set) var isClosed = false
    private let signer: DeviceSigner
    private let channelBinding: Data
    private let app: AppInfo
    private let device: DeviceInfo
    private var nextID = 1
    private var helloID: Int?
    private var helloDone = false
    private var pairRequestSent = false
    private var lastReceived: Double
    /// Last `ping` this remote sent (protocol.md 5.3).
    private var lastPing: Double
    /// A press probe is open: a frame must arrive before this time (protocol.md 5.3).
    private var probeDeadline: Double?
    private var icons = IconFetcher()
    /// The host declared `claudePrompt.v1` (protocol.md 7.7).
    public private(set) var hostSupportsPrompts = false
    /// The host declared `pageRequest.v1`: swipe and page dots work (protocol.md 7.3).
    public private(set) var hostSupportsPageRequest = false
    /// The host declared `pagePin.v1`: the iPad may pin its page (protocol.md 7.3 "Sabitleme").
    public private(set) var hostSupportsPagePin = false
    /// The host declared `claudeCompose.v1`: the "Write…" sheet can send (protocol.md 7.8).
    public private(set) var hostSupportsCompose = false
    /// The host declared `claudeChat.v1` (protocol.md 7.9).
    public private(set) var hostSupportsChat = false
    /// The host declared `claudeSession.v1`: "Write" in a session's detail (protocol.md 7.8).
    public private(set) var hostSupportsSessionCompose = false
    /// The id of the `claude.compose` waiting for its result; one at a time.
    public private(set) var pendingCompose: Int?
    /// The id of the last `claude.select`; an error answering it is `selectFailed`.
    private var pendingSelect: Int?
    /// The session picked by the last `claude.select`; a text without a key goes only to it.
    private var selectedChannel: Int?

    public init(mode: Mode, signer: DeviceSigner, channelBinding: Data, app: AppInfo,
                device: DeviceInfo, now: Double) {
        self.mode = mode
        self.signer = signer
        self.channelBinding = channelBinding
        self.app = app
        self.device = device
        self.lastReceived = now
        self.lastPing = now
        if case .connect = mode { isPaired = true } else { isPaired = false }
    }

    public var expectedHostID: String {
        switch mode {
        case .pair(let invite, _): return invite.hostID
        case .connect(let id): return id
        }
    }

    public var deviceID: String { DeckCrypto.deviceID(publicKey: signer.publicKey) }

    public func start() -> [RemoteOutput] {
        let id = takeID()
        helloID = id
        let body = HelloBody(protocol: DeckProtocol.supported, app: app, role: .remote, device: device,
                             capabilities: ["icons.v1", ClaudePermission.capability, ClaudeCompose.capability,
                                           ClaudeCompose.sessionCapability, ClaudeChat.capability])
        return [send(.hello(body), id: id)]
    }

    /// Asks for icons the app does not have (protocol.md 7.4): at most 16 per request, one open
    /// request at a time; hashes the host did not send on this connection are not asked again.
    public func requestIcons(_ wanted: [String]) -> [RemoteOutput] {
        guard isAuthenticated, !isClosed else { return [] }
        let batch = icons.nextBatch(wanted)
        guard !batch.isEmpty else { return [] }
        let id = takeID()
        icons.opened(id: id, hashes: batch)
        return [send(.iconRequest(IconRequestBody(hashes: batch)), id: id)]
    }

    /// A key on the grid went down or up. Nothing is queued while not connected (K7).
    /// - Parameter part: a button inside a Now Playing card (protocol.md 6.1).
    /// - Parameter velocity: how hard an FL Studio pad was struck, 0...1, on `down` only; clamped here.
    public func press(controlID: String, event: KeyEvent, t: Double, part: MediaPart? = nil,
                      velocity: Double? = nil) -> [RemoteOutput] {
        guard isAuthenticated, !isClosed, let view else { return [] }
        let v = event == .down ? velocity.flatMap { $0.isFinite ? min(max($0, 0), 1) : nil } : nil
        let body = InputBody(layoutRevision: view.layoutRevision, controlID: controlID,
                             event: .key(event), t: t, part: part, velocity: v)
        return [send(.input(body), id: takeID())]
    }

    /// A fader moved (protocol.md 6.2). The caller limits `change` to 30/s and always sends
    /// `end`; values outside 0...1 are clamped here, non-finite ones are not sent.
    public func fader(controlID: String, phase: FaderPhase, value: Double, t: Double) -> [RemoteOutput] {
        guard value.isFinite else { return [] }
        let clamped = min(Limits.faderRange.upperBound, max(Limits.faderRange.lowerBound, value))
        return input(controlID: controlID, event: .fader(phase: phase, value: clamped), t: t)
    }

    /// A rotary turned by `delta` detents (protocol.md 6.3), clamped to -100...100.
    public func rotary(controlID: String, delta: Int, t: Double) -> [RemoteOutput] {
        guard delta != 0 else { return [] }
        let range = Limits.rotaryDeltaRange
        return input(controlID: controlID, event: .rotary(delta: min(range.upperBound, max(range.lowerBound, delta))),
                     t: t)
    }

    private func input(controlID: String, event: InputEvent, t: Double) -> [RemoteOutput] {
        guard isAuthenticated, !isClosed, let view else { return [] }
        let body = InputBody(layoutRevision: view.layoutRevision, controlID: controlID, event: event, t: t)
        return [send(.input(body), id: takeID())]
    }

    /// "Allow" or "Deny" on the card (protocol.md 7.7): only while connected and only if the
    /// host declared `claudePrompt.v1`. Nothing is queued for a later connection (K7).
    public func answerPrompt(promptID: String, allow: Bool) -> [RemoteOutput] {
        guard isAuthenticated, !isClosed, hostSupportsPrompts,
              ClaudePromptRegistry.isValidPromptID(promptID) else { return [] }
        return [send(.promptAnswer(PromptAnswerBody(promptID: promptID, allow: allow)), id: takeID())]
    }

    /// Send typed text from the "Write…" sheet (protocol.md 7.8). Only while connected, to a host
    /// that declared `claudeCompose.v1`, with text that passes the reply rule, and one at a time.
    /// Never queued for a later connection (K7). Empty when nothing was sent.
    /// `controlID` nil: typed from a session's detail, only to a host with `claudeSession.v1`.
    public func compose(controlID: String?, text: String) -> [RemoteOutput] {
        guard isAuthenticated, !isClosed, hostSupportsCompose, pendingCompose == nil,
              controlID != nil || (hostSupportsSessionCompose && selectedChannel != nil),
              ClaudeReplyText.isValid(text) else { return [] }
        let id = takeID()
        pendingCompose = id
        let channel = controlID == nil ? selectedChannel : nil
        return [send(.claudeCompose(ClaudeComposeBody(controlID: controlID, text: text, channelID: channel)),
                     id: id)]
    }

    /// "Write" in a session's detail: make that session (`TileRowInfo.channel`) the reply target
    /// (protocol.md 7.8 "From a session"). Only to a host with `claudeSession.v1`; never queued.
    public func select(channelID: Int) -> [RemoteOutput] {
        guard isAuthenticated, !isClosed, hostSupportsSessionCompose, channelID > 0 else { return [] }
        let id = takeID()
        pendingSelect = id
        selectedChannel = channelID
        return [send(.claudeSelect(ClaudeSelectBody(channelID: channelID)), id: id)]
    }

    /// The sheet stopped waiting (no answer in time): a late result is ignored.
    public func abandonCompose() {
        pendingCompose = nil
    }

    /// Swipe (`direction`) or page dot (`pageID`) (protocol.md 7.3). Only while connected and
    /// only to a host that declared `pageRequest.v1`; the host decides. Never queued (6.5).
    public func requestPage(_ body: PageRequestBody) -> [RemoteOutput] {
        guard isAuthenticated, !isClosed, hostSupportsPageRequest, body.isWellFormed else { return [] }
        // An older host would answer `bad_message` to a pin (its body has no `pin`).
        guard body.pin == nil || hostSupportsPagePin else { return [] }
        return [send(.pageRequest(body), id: takeID())]
    }

    /// Liveness (protocol.md 5.3): after 3 s without a frame the remote pings, the host answers
    /// `pong`; 10 s without any frame, or an open press probe that got nothing, means the
    /// connection is dead. Call about once a second.
    public func tick(now: Double) -> [RemoteOutput] {
        guard !isClosed else { return [] }
        if now - lastReceived >= Limits.remoteDeadAfterSilenceSeconds { return fail(.timeout) }
        if let deadline = probeDeadline, now >= deadline { return fail(.timeout) }
        guard helloDone, now - max(lastReceived, lastPing) >= Limits.remotePingAfterSilenceSeconds else {
            return []
        }
        lastPing = now
        return [send(.ping, id: takeID())]
    }

    /// A key went down (protocol.md 5.3 "Probe on press"): if nothing came from the Mac for a
    /// second, ping now and expect a frame within 4 s, so a dead connection is seen while the
    /// user waits for the key, not 10 s later. The press itself is never queued (K7).
    public func probe(now: Double) -> [RemoteOutput] {
        guard isAuthenticated, !isClosed, probeDeadline == nil, now - lastReceived >= 1 else {
            return []
        }
        probeDeadline = now + Limits.remoteProbeSeconds
        guard now - lastPing >= 1 else { return [] }
        lastPing = now
        return [send(.ping, id: takeID())]
    }

    public func receive(_ frame: Data, now: Double) -> [RemoteOutput] {
        guard !isClosed else { return [] }
        lastReceived = now
        probeDeadline = nil
        guard frame.count <= Limits.frameBytesAfterAuth else { return fail(.protocolError) }
        guard let envelope = try? WireCoding.decode(frame) else {
            // Unknown or malformed host messages are skipped after auth (forward compatibility).
            return isAuthenticated ? [] : fail(.protocolError)
        }
        switch envelope.message {
        case .hello(let body): return hello(body, re: envelope.re)
        case .authChallenge(let body): return challenge(body)
        case .pairAccept(let body): return pairAccept(body)
        case .authOK:
            guard helloDone, isPaired else { return fail(.protocolError) }
            isAuthenticated = true
            return [.authenticated]
        case .snapshot(let body):
            guard isAuthenticated else { return fail(.protocolError) }
            if view == nil { view = RemoteViewState(snapshot: body) } else { view?.apply(snapshot: body) }
            return [.view(view!)]
        case .statePatch(let body):
            guard isAuthenticated, var v = view else { return [] }
            let outcome = v.apply(patch: body)
            view = v
            return after(outcome)
        case .pageShow(let body):
            guard isAuthenticated, var v = view else { return [] }
            let outcome = v.apply(pageShow: body)
            view = v
            return after(outcome)
        case .ping:
            return [send(.pong, re: envelope.id)]
        case .pong:
            return []
        case .promptShow(let body):
            guard isAuthenticated, hostSupportsPrompts else { return [] }
            return [.promptShow(body)]
        case .promptClear(let body):
            guard isAuthenticated, hostSupportsPrompts else { return [] }
            return [.promptClear(body)]
        case .claudeChat(var body):
            guard isAuthenticated, hostSupportsChat else { return [] }
            if body.entries.count > ClaudeChat.maxEntries {
                body.entries = Array(body.entries.suffix(ClaudeChat.maxEntries))
            }
            return [.chat(body)]
        case .claudeComposeResult(let body):
            guard isAuthenticated, let pending = pendingCompose, envelope.re == pending else { return [] }
            pendingCompose = nil
            return [.composeResult(body)]
        case .iconData(let body):
            guard isAuthenticated else { return [] }
            var out: [RemoteOutput] = []
            if let png = icons.received(body, re: envelope.re) {
                out.append(.icon(hash: body.hash, png: png))
            }
            if icons.isIdle { out.append(.iconsIdle) }
            return out
        case .error(let body):
            // `unknown_icon` or `rate_limited` answering the open icon request (protocol.md 7.4).
            // Any error answering it counts, so a request cannot stay open forever.
            if isAuthenticated, icons.receivedError(re: envelope.re) {
                return icons.isIdle ? [.iconsIdle] : []
            }
            if isAuthenticated, let pending = pendingCompose, envelope.re == pending {
                pendingCompose = nil
                return [.composeResult(.failed(.notSent))]
            }
            if isAuthenticated, let pending = pendingSelect, envelope.re == pending {
                pendingSelect = nil
                selectedChannel = nil
                return [.selectFailed]
            }
            return hostError(body)
        default:
            // Remote-to-host types and unknown types are ignored.
            return []
        }
    }

    // MARK: Handshake

    private func hello(_ body: HelloBody, re: Int?) -> [RemoteOutput] {
        guard !helloDone, re == helloID, body.role == .host,
              let selected = body.selected,
              (DeckProtocol.supported.min...DeckProtocol.supported.max).contains(selected)
        else { return fail(.protocolError) }
        // A spoofed Bonjour record with the right fingerprint is impossible, but a host that
        // is not the one we paired with must still be refused (security.md T3).
        guard body.hostID == expectedHostID else { return fail(.hostMismatch) }
        helloDone = true
        hostSupportsPrompts = body.capabilities.contains(ClaudePermission.capability)
        hostSupportsPageRequest = body.capabilities.contains(PageRequest.capability)
        hostSupportsPagePin = hostSupportsPageRequest && body.capabilities.contains(PageRequest.pinCapability)
        hostSupportsCompose = body.capabilities.contains(ClaudeCompose.capability)
        hostSupportsChat = body.capabilities.contains(ClaudeChat.capability)
        hostSupportsSessionCompose = hostSupportsCompose
            && body.capabilities.contains(ClaudeCompose.sessionCapability)
        return []
    }

    private func challenge(_ body: AuthChallengeBody) -> [RemoteOutput] {
        guard helloDone, !isAuthenticated,
              let nonce = Base64URL.decode(body.nonce), nonce.count == DeckCrypto.nonceLength else {
            return fail(.protocolError)
        }
        if !isPaired {
            guard !pairRequestSent, case .pair(let invite, let name) = mode else { return [] }
            pairRequestSent = true
            let publicKey = signer.publicKey
            let transcript = Transcript.pair(hostID: invite.hostID, publicKey: publicKey,
                                             channelBinding: channelBinding)
            guard let signature = try? signer.sign(transcript) else { return fail(.protocolError) }
            let proof = DeckCrypto.pairingProof(secret: invite.secret, transcript: transcript)
            let body = PairRequestBody(hostID: invite.hostID, deviceName: name,
                                       publicKey: Base64URL.encode(publicKey),
                                       proof: Base64URL.encode(proof), signature: Base64URL.encode(signature))
            return [send(.pairRequest(body), id: takeID()),
                    .showPairingCode(DeckCrypto.sasCode(channelBinding: channelBinding))]
        }
        let transcript = Transcript.auth(hostID: expectedHostID, nonce: nonce, channelBinding: channelBinding)
        guard let signature = try? signer.sign(transcript) else { return fail(.protocolError) }
        return [send(.authResponse(AuthResponseBody(deviceID: deviceID,
                                                    signature: Base64URL.encode(signature))),
                     id: takeID())]
    }

    private func pairAccept(_ body: PairAcceptBody) -> [RemoteOutput] {
        guard pairRequestSent, !isPaired, body.deviceID == deviceID else { return fail(.protocolError) }
        isPaired = true
        return [.paired(deviceID: deviceID)]
    }

    private func hostError(_ body: ErrorBody) -> [RemoteOutput] {
        switch body.code {
        case .authFailed: return fail(.authFailed)
        case .pairingRejected: return fail(.pairingRejected)
        case .pairingClosed: return fail(.pairingClosed)
        case .busy: return fail(.busy)
        case .versionUnsupported:
            let hostIsOlder = (body.host?.max ?? 0) < DeckProtocol.supported.min
            return fail(.versionUnsupported(hostIsOlder: hostIsOlder))
        default:
            return isAuthenticated ? [.hostError(body)] : fail(.protocolError)
        }
    }

    private func after(_ outcome: RemoteViewState.Outcome) -> [RemoteOutput] {
        switch outcome {
        case .applied: return [.view(view!)]
        case .needsResync(let last): return [send(.resync(ResyncBody(lastRevision: last)), id: takeID())]
        }
    }

    // MARK: Helpers

    private func takeID() -> Int {
        defer { nextID += 1 }
        return nextID
    }

    private func send(_ message: Message, id: Int? = nil, re: Int? = nil) -> RemoteOutput {
        guard let data = try? WireCoding.encode(Envelope(id: id, re: re, message)) else {
            return .close(.protocolError)
        }
        return .send(data)
    }

    private func fail(_ reason: RemoteFailure) -> [RemoteOutput] {
        isClosed = true
        isAuthenticated = false
        return [.close(reason)]
    }
}
