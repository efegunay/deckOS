import Foundation

/// Host state shared by all connections: identity, paired devices, pairing window, auth
/// throttle and configuration. No I/O: DeckHost persists and drives it.
/// Not thread-safe: use it and every `HostConnection` from one queue.
public final class HostCore {
    public let hostID: String
    public let epoch: String
    public let grid: Grid
    public private(set) var registry: DeviceRegistry
    public private(set) var pairing: PairingWindow?
    public private(set) var config: HostConfig
    /// Host-wide layout counter (protocol.md 7.1). Changes only when the layout changes.
    public private(set) var layoutRevision = 1
    public var authThrottle = AuthThrottle()
    /// Connections that finished auth (limit `Limits.authenticatedConnections`).
    public internal(set) var authenticatedConnections = 0
    /// Action kinds this build can run. Controls bound to anything else show as disabled.
    public var supportedActions: Set<Action.Kind>
    /// macOS permissions the host has now (security.md 10). Controls whose action needs a
    /// missing one are disabled and carry `permissionBadge`. DeckHost updates this when the
    /// user grants or revokes a permission, then calls `HostConnection.hostChanged`.
    public var grantedPermissions: Set<HostPermission> = Set(HostPermission.allCases)
    public let app: AppInfo
    /// What DeckHost last heard from Mixr (protocol.md 9). Mixr controls follow it; after a
    /// change DeckHost calls `HostConnection.statesChanged` so remotes get a `state.patch`.
    public var mixr = MixrState() { didSet { refreshDynamicLists() } }
    /// Mixr is on this Mac (DeckHost finds the app or Mixr answers). Without it the audio page and
    /// every Mixr control are left out: no tab, no key that can never work (protocol.md 7.5, 9.1).
    /// After a change DeckHost calls `HostConnection.hostChanged`.
    public var mixrInstalled = true {
        didSet {
            guard mixrInstalled != oldValue else { return }
            layoutRevision += 1
        }
    }
    /// What DeckHost last heard from OBS (security.md 5.12); `obs.*` keys follow it.
    public var obs = OBSState()
    /// MIDI CC values, OSC positions and toggles, held notes (security.md 5.13).
    public var outputs = OutputState()
    /// FL Studio's mixer and the reader of what its script sends (security.md 5.13).
    public internal(set) var flStudio = FLStudioState()
    var flStudioFeedback = FLStudioFeedback()
    /// Knobs the user put on FL Studio plug-ins, by plug-in name (FLStudioPlugin.swift); DeckHost stores them.
    public var flPluginKnobs = FLPluginKnobs()
    var flPluginKnobsChanged = false
    /// Messages for FL Studio waiting for `takeFLPluginMessages`.
    var flPluginPending: [OutputMessage] = []
    /// Ableton Live's mixer and the reader of what its script sends (security.md 5.13).
    public internal(set) var ableton = AbletonState()
    var abletonFeedback = AbletonFeedback()
    /// Live's clips and scenes in the window it reports, and that window (AbletonClips.swift).
    public internal(set) var abletonSession = AbletonSession()
    public internal(set) var abletonWindow = AbletonWindow()
    var abletonWantsWindow = false
    /// Logic Pro's mixer as its Mackie Control sees it, and the reader of what Logic sends (security.md 5.13).
    public internal(set) var logic = LogicState()
    var logicFeedback = LogicFeedback()
    /// When the Mackie Control setup was last sent (`logicSetup`); kept across Logic going away.
    var lastLogicSetup: Double?
    /// Touch releases of connections that closed, until DeckHost takes them (`takeLogicOutput`).
    var logicOutput: [OutputMessage] = []
    /// Note-offs of FL Studio pads held on connections that closed, until DeckHost takes them (`takeFLPadOutput`).
    var flPadOutput: [OutputMessage] = []
    /// How many connections hold each FL Studio pad note (channel, note): only the last release sends
    /// the note-off, so one remote letting go never cuts a note another still holds (K7).
    var flPadHolders: [FLPadNote: Int] = [:]
    /// The call DeckHost found in Zoom, Teams or Meet (security.md 5.20); the meeting page and the
    /// App tab follow it. After a change DeckHost calls `HostConnection.statesChanged`.
    public var meeting: MeetingCall?
    /// The Mac's open apps and displays (security.md 5.1). Dynamic pages follow it; after a
    /// change DeckHost calls `HostConnection.statesChanged`.
    public var desktop = DesktopState() { didSet { refreshDynamicLists() } }
    /// Data of dashboard tiles (protocol.md 7.6, security.md 5.2). After a change DeckHost
    /// calls `HostConnection.statesChanged`.
    public var dashboard = DashboardState()
    /// Bundle ID of the Mac's frontmost app, for `app.front` page rules (AutoPages.swift).
    public var frontmostBundleID: String?
    /// App icons DeckHost rendered (protocol.md 7.4). After adding one DeckHost calls
    /// `HostConnection.statesChanged` so remotes get the new `iconHash`.
    public var icons = IconStore()
    /// Slots of the apps page (by pid) and the audio page (by Mixr app ID): stable order, no holes
    /// (protocol.md 7.5).
    public internal(set) var appSlots = StickySlots<Int32>(compacting: true)
    public internal(set) var audioSlots = StickySlots<String>(compacting: true)
    /// Apps seen on the audio page: name and bundle ID, kept while the app is open.
    var audioKnown: [String: (name: String, bundleID: String?)] = [:]
    var dynamicSlotsByID: [String: DynamicSlot] = [:]
    /// Open Claude Code permission prompts (protocol.md 7.7, security.md 5.5). DeckHost opens,
    /// expires and cancels them; connections answer them (`HostConnection`).
    public internal(set) var claudePrompts = ClaudePromptRegistry()
    /// Connected Claude Code channel helpers and the reply target (security.md 5.16). DeckHost
    /// adds and removes helpers, then calls `HostConnection.statesChanged`.
    public var claudeChannels = ClaudeChannelRegistry()
    /// When the last `claude.newSession` press was let through, from any device (security.md 5.18).
    var lastNewSession: Double?

    /// At most one new Claude session per `ClaudeNewSession.minimumInterval` seconds from all
    /// devices together (K8); a press in between is ignored. Records the press when it passes.
    func allowNewSession(now: Double) -> Bool {
        if let last = lastNewSession, now - last < ClaudeNewSession.minimumInterval, now >= last { return false }
        lastNewSession = now
        return true
    }

    /// Prompts and end-of-turn answers of the helpers' sessions, memory only (protocol.md 7.9,
    /// security.md 5.16 "Chat view"). DeckHost feeds it; connections send the target's chat.
    public var claudeChat = ClaudeChatLog()

    /// Mixr actions; DeckHost runs them through Mixr's local API.
    public static let mixrActions: Set<Action.Kind> = [.mixrAppVolume, .mixrAppMute, .mixrAppOutput,
                                                        .mixrOutputVolume, .mixrOutputMute,
                                                        .mixrInputMute, .mixrInputTalk]
    /// OBS actions; DeckHost runs them through obs-websocket (security.md 5.12).
    public static let obsActions: Set<Action.Kind> = [.obsScene, .obsRecord, .obsRecordPause, .obsStream,
                                                       .obsVirtualCam, .obsInputMute]
    /// MIDI and OSC actions; DeckHost sends what `outputMessages` builds (security.md 5.13).
    public static let outputActions: Set<Action.Kind> = [.midiNote, .midiCC, .midiProgram, .oscSend]

    /// The MIDI/OSC messages for a validated input on `controlID`, updating `outputs`. Empty
    /// for other actions. The only network value used is the checked fader/rotary number (K3).
    public func outputMessages(controlID: String, event: InputEvent) -> [OutputMessage] {
        guard let action = config.control(id: controlID)?.action else { return [] }
        return outputs.messages(for: action, controlID: controlID, event: event)
    }

    /// Ends a note held on `controlID` (key up, cancel, closed connection; K7).
    public func releaseOutput(controlID: String) -> [OutputMessage] {
        outputs.release(controlID: controlID)
    }

    /// After a config change: forget controls that are gone, end their notes.
    public func pruneOutputs() -> [OutputMessage] {
        outputs.prune(keep: Set(config.pages.flatMap(\.controls).map(\.controlID)))
    }

    /// Actions DeckCore runs itself: page keys only change one connection's view (protocol.md
    /// 7.3, security.md 5), so every build supports them.
    public static let builtInActions: Set<Action.Kind> = [.page]

    /// Badge text on a control that waits for a macOS permission (security.md 10).
    public static let permissionBadge = "Permission needed"

    public init(hostID: String, registry: DeviceRegistry, config: HostConfig, grid: Grid,
                app: AppInfo, supportedActions: Set<Action.Kind> = [.openApp],
                epoch: String = Base64URL.encode(DeckCrypto.randomBytes(12))) {
        self.hostID = hostID
        self.registry = registry
        self.config = config
        self.grid = grid
        self.app = app
        self.supportedActions = supportedActions
        self.epoch = epoch
        indexDynamicSlots()
    }

    private func indexDynamicSlots() {
        dynamicSlotsByID = Dictionary(uniqueKeysWithValues: dynamicSlotList.map { ($0.controlID, $0) })
    }

    // MARK: Pairing (security.md 4.2)

    /// "Pair new device" on the Mac: a fresh one-use secret for 120 s.
    @discardableResult
    public func openPairing(now: Double) -> PairingWindow {
        let w = PairingWindow(now: now)
        pairing = w
        return w
    }

    public func closePairing() { pairing = nil }

    func evaluatePairing(_ request: PairRequestBody, channelBinding: Data, address: String,
                         now: Double) -> PairDecision {
        guard var w = pairing else { return .closed }
        let decision = w.evaluate(request, hostID: hostID, channelBinding: channelBinding,
                                  address: address, now: now)
        pairing = w
        return decision
    }

    /// "Add" on the Mac. Stores the device and closes the window. Returns nil if the request
    /// is gone or timed out.
    public func confirmPairing(deviceID: String, now: Double, date: Date = Date()) -> PairedDevice? {
        guard var w = pairing, let p = w.confirm(deviceID: deviceID, now: now) else { return nil }
        pairing = nil
        let device = PairedDevice(deviceID: p.deviceID, name: p.deviceName,
                                  publicKey: Base64URL.encode(p.publicKey), pairedAt: date)
        registry.add(device)
        return device
    }

    public func rejectPairing(deviceID: String) {
        pairing?.dropPending(deviceID: deviceID)
    }

    /// "Remove" on the Mac (security.md 4.4). The caller also closes that device's connections.
    public func removeDevice(id: String) { registry.remove(id: id) }

    public func touchDevice(id: String, date: Date = Date()) { registry.touch(id: id, at: date) }

    // MARK: Claude Code permission prompts (protocol.md 7.7, security.md 5.5)

    /// "May answer Claude permission prompts" for one device, from the Mac menu. DeckHost then
    /// calls `HostConnection.syncPrompts` on every connection and saves `devices.json`.
    public func setClaudeApprovals(deviceID: String, _ on: Bool) {
        registry.setClaudeApprovals(id: deviceID, on)
    }

    /// "Can Type to Claude" and "Confirm Typed Text on Mac" for one device (security.md 5.16
    /// "Typed text"). DeckHost saves `devices.json` afterwards.
    public func setClaudeCompose(deviceID: String, _ on: Bool) {
        registry.setClaudeCompose(id: deviceID, on)
    }

    public func setClaudeComposeConfirm(deviceID: String, _ on: Bool) {
        registry.setClaudeComposeConfirm(id: deviceID, on)
    }

    /// Opens a prompt for a parsed hook request. Nil (answer `none` at once) while
    /// `settings.claudeApprovals` is off or 4 prompts are open. DeckHost checks first that some
    /// connection `canShowPrompts`, then calls `showPrompt` on each connection.
    public func openClaudePrompt(_ request: ClaudePermissionRequest, now: Double) -> ClaudeOpenPrompt? {
        guard config.settings.claudeApprovals else { return nil }
        return claudePrompts.open(request, now: now)
    }

    /// Prompts whose 60 s passed: DeckHost answers `none` and sends `prompt.clear` (`expired`).
    public func expireClaudePrompts(now: Double) -> [ClaudeOpenPrompt] {
        claudePrompts.expire(now: now)
    }

    /// The hook closed its socket: the prompt goes, with `prompt.clear` (`cancelled`).
    public func cancelClaudePrompt(_ promptID: String) -> ClaudeOpenPrompt? {
        claudePrompts.cancel(promptID)
    }

    /// `claudeApprovals` was turned off: every open prompt gets `none` and `cancelled`.
    public func cancelAllClaudePrompts() -> [ClaudeOpenPrompt] {
        claudePrompts.cancelAll()
    }

    /// The listener runs only while a device is paired or pairing is open (security.md 7).
    public func shouldListen(now: Double) -> Bool {
        !registry.devices.isEmpty || (pairing?.isOpen(now: now) ?? false)
    }

    /// Drops an expired pairing window. Returns true if it changed.
    public func expirePairing(now: Double) -> Bool {
        guard let w = pairing, !w.isOpen(now: now), w.pending == nil || w.isClosed else { return false }
        pairing = nil
        return true
    }

    // MARK: Configuration and snapshot (protocol.md 7.1)

    /// Dynamic pages left out of the layout: the audio page while Mixr is not on this Mac.
    var omittedPages: Set<DynamicPageKind> { mixrInstalled ? [] : [.audio] }

    /// The layout remotes get (protocol.md 7.1): the config's pages less `omittedPages`.
    public func layout(currentPageID: String? = nil) -> Layout {
        config.layout(grid: grid, currentPageID: currentPageID, omitting: omittedPages)
    }

    public func replaceConfig(_ config: HostConfig) {
        if config.layout(grid: grid, omitting: omittedPages) != layout() { layoutRevision += 1 }
        self.config = config
        indexDynamicSlots()
    }

    /// - Parameter overVPN: the connection came in over the user's VPN (security.md 9).
    public func isRunnable(_ control: ControlConfig, overVPN: Bool = false) -> Bool {
        guard control.enabled, let action = control.action else { return false }
        // security.md 9: over VPN, scripts run only with "Run scripts on remote connections".
        // Scripts have no runner yet (K4), so today this only keeps the rule in place.
        if action.isScript, overVPN, !config.settings.allowScriptsOverVPN { return false }
        // Push-to-talk opens the microphone while held, before any Mac prompt could answer, so
        // a talk key that asks for confirmation never runs (security.md K8, protocol.md 9.4).
        if action == .mixrInputTalk, control.confirmOnMac { return false }
        // Faders and rotaries have no Mac prompt; one that asks for it never runs (K8). The
        // config check refuses it at load; this keeps a control built in code safe too.
        if control.kind != .key, control.confirmOnMac { return false }
        let supported = supportedActions.contains(action.kind) || Self.builtInActions.contains(action.kind)
        guard supported, !action.isScript, !needsPermission(control) else {
            return false
        }
        // Claude replies: the Mac switch, and a session to send to (security.md 5.16). Device
        // and VPN are checked per connection on the press.
        if action.isClaudeChannel {
            guard config.settings.claudeReplies, claudeChannels.target != nil else { return false }
        }
        // A new session loads the channel: the same Mac switch, no session needed (5.18).
        if action.kind == .claudeNewSession, !config.settings.claudeReplies { return false }
        // OBS keys only while OBS is connected (security.md 5.12).
        if case .obs(let a) = action { return obs.display(for: a).available }
        // Mixr controls are usable only while Mixr runs and the app plays (protocol.md 9.1).
        return mixr.display(for: action)?.available ?? true
    }

    /// True if the control's action needs a macOS permission the host does not have.
    public func needsPermission(_ control: ControlConfig) -> Bool {
        guard let action = control.action else { return false }
        return !action.requiredPermissions.isSubset(of: grantedPermissions)
    }

    /// Current state of every control (protocol.md 7.1). Mixr controls carry Mixr's value and
    /// badge, if their action is supported and enabled (protocol.md 9.3).
    /// - Parameters:
    ///   - view: this connection's dynamic page view (protocol.md 7.5).
    ///   - promptsShown: permission prompts shown to this connection (clock summary, 7.6, 7.7).
    public func controlStates(overVPN: Bool = false, view: DynamicView = DynamicView(),
                              promptsShown: Int = 0) -> [String: ControlState] {
        var states = dynamicStates(view: view)
        states.merge(appTabStates) { $1 }
        let readsNowPlaying = config.pages.contains { $0.controls.contains { $0.show == .mediaNowPlaying } }
        for control in config.pages.flatMap(\.controls) {
            var badge = control.enabled && needsPermission(control) ? Self.permissionBadge : nil
            var value: Double?
            if control.enabled, let action = control.action, supportedActions.contains(action.kind),
               let mixr = mixr.display(for: action) {
                badge = badge ?? mixr.badge
                value = mixr.value
            }
            var active: Bool?
            if control.enabled, case .obs(let a)? = control.action, supportedActions.contains(control.action!.kind) {
                let obs = obs.display(for: a)
                badge = badge ?? obs.badge
                active = obs.active ? true : nil
            }
            // MIDI/OSC: the last value sent and toggles (security.md 5.13).
            if control.enabled, let action = control.action, Self.outputActions.contains(action.kind) {
                let shown = outputs.display(for: action, controlID: control.controlID)
                value = shown.value
                active = shown.active ? true : nil
            }
            var state = ControlState(title: control.title, iconHash: iconHash(control), value: value,
                                     badge: badge, enabled: isRunnable(control, overVPN: overVPN))
            // No Mixr on this Mac: its controls are not drawn (protocol.md 9.1).
            // Like an empty slot, also `enabled: false` for remotes that ignore `hidden` (7.5).
            if !mixrInstalled, control.action?.isMixr == true {
                state.hidden = true
                state.enabled = false
            }
            if let action = control.action, action.isClaudeChannel {
                claudeKeyState(&state, action)
            }
            if case .claudeNewSession(let folder, _)? = control.action {
                newSessionKeyState(&state, folder: folder)
            }
            state.active = active
            // A dashboard tile shows host data (7.6); an action, if any, still runs as usual.
            if let source = control.show {
                let tile = dashboard.state(for: source, title: control.title, overVPN: overVPN,
                                           pairedDevices: registry.devices.count,
                                           promptsShown: promptsShown, readsNowPlaying: readsNowPlaying,
                                           // With an action a tap is `input`, so no detail (7.6).
                                           rowInfo: control.action == nil,
                                           // Bars show each app's own icon (protocol.md 7.4, 7.6).
                                           appIcon: { icons.iconHash(bundleID: $0) })
                state.title = tile.title
                state.subtitle = tile.subtitle
                state.value = tile.value
                state.series = tile.series
                state.mark = tile.mark
                state.note = tile.note
                state.rows = tile.rows
                state.media = tile.media
                state.weather = tile.weather
                state.tint = tile.tint
                state.calendar = tile.calendar
                state.clock = tile.clock
                state.bars = tile.bars
                state.rings = tile.rings
                state.theme = tile.theme
                if source == .push {
                    // Pushed values by name; `"vpn": "hide"` sends only the title over VPN (5.11).
                    let push = PushValue.state(control.push.flatMap(dashboard.pushed.value),
                                               title: tile.title ?? source.defaultTitle,
                                               hidden: overVPN && control.vpn == .hide,
                                               now: dashboard.pushNow)
                    state.subtitle = push.subtitle
                    state.value = push.value
                    state.tint = push.tint
                }
                // Only two fixed cases lift a stacked tile to the front (protocol.md 7.6 "Stack").
                if control.stack != nil, dashboard.raises(source) { state.raise = true }
                // The card shows the playing app's own icon (protocol.md 7.4, 7.6).
                if state.media != nil, let app = dashboard.nowPlaying.app {
                    state.media?.appIconHash = icons.iconHash(bundleID: app.bundleID)
                }
            }
            states[control.controlID] = state
        }
        return states
    }

    /// A Claude reply or target key shows where a reply goes (security.md 5.16 "It goes to the
    /// target you see"). The same for every connection (protocol.md 8).
    func claudeKeyState(_ state: inout ControlState, _ action: Action) {
        // The sheet opens even while sending is not possible; it shows why (protocol.md 7.8).
        if action.kind == .claudeCompose { state.compose = [] }
        guard config.settings.claudeReplies else {
            state.subtitle = "Off on the Mac"
            return
        }
        guard let target = claudeChannels.target else {
            state.subtitle = "No open session"
            return
        }
        let label = claudeChannels.label(target)
        if action.kind == .claudeTarget {
            state.subtitle = label + "\n\(claudeChannels.candidates.count) session\(claudeChannels.candidates.count == 1 ? "" : "s")"
        } else {
            if action.kind == .claudeCompose { state.compose = composeChips }
            state.subtitle = label
            state.note = "If Claude is busy, it reads this when the turn ends"
        }
    }

    /// Ties each session id to the channel helper of its Claude Code process, for the session
    /// rows' "Write" (protocol.md 7.8). Only helpers that can be a target count. DeckHost calls it
    /// after a chat hook event and when a helper connects or goes; true when the map changed.
    @discardableResult
    public func refreshSessionChannels() -> Bool {
        var map: [String: Int] = [:]
        for channel in claudeChannels.candidates {
            if let sid = claudeChat.sessionID(claudePID: channel.claudePID) { map[sid] = channel.id }
        }
        guard map != dashboard.sessionChannels else { return false }
        dashboard.sessionChannels = map
        return true
    }

    /// Fixed reply keys offered as chips in the "Write…" sheet: enabled `claude.reply` keys in
    /// page order. A chip presses that key (`input`), so its text never goes to the remote.
    var composeChips: [String] {
        let replies = config.pages.flatMap(\.controls).filter {
            $0.enabled && $0.kind == .key && $0.action?.kind == .claudeReply
        }
        return Array(replies.prefix(ClaudeCompose.maxChips).map(\.controlID))
    }

    /// A new session key shows the folder it opens, from the config (security.md 5.18). The same
    /// for every connection (protocol.md 8).
    func newSessionKeyState(_ state: inout ControlState, folder: String?) {
        guard config.settings.claudeReplies else {
            state.subtitle = "Off on the Mac"
            return
        }
        state.subtitle = "in " + ClaudeNewSession.label(folder)
        state.note = "Confirm the channel prompt on the Mac"
    }

    /// An `app.open` key, and a keyboard shortcut sent to a chosen app, show that app's icon;
    /// other keys show the symbol of their action kind (`KeySymbols`), if DeckHost has rendered
    /// it (protocol.md 7.4).
    func iconHash(_ control: ControlConfig) -> String? {
        guard let action = control.action else { return nil }
        if case .openApp(let bundleID, _) = action { return icons.iconHash(bundleID: bundleID) }
        if case .keyboardShortcut(let shortcut) = action, let bundleID = shortcut.bundleID,
           let hash = icons.iconHash(bundleID: bundleID) {
            return hash
        }
        var muted = false
        if case .mixrAppMute(let appID) = action { muted = mixr.app(appID)?.muted == true }
        if case .mixrOutputMute = action { muted = mixr.output?.muted == true }
        if case .obs(.inputMute(let name)) = action { muted = obs.mutedInputs[name] == true }
        if case .mixrInputMute = action { muted = mixr.input?.muted == true }
        return icons.iconHash(symbol: KeySymbols.symbol(for: action, muted: muted))
    }

    /// Apps whose icon a control could show and that DeckHost has not rendered yet: `app.open`
    /// keys, keyboard shortcuts sent to an app, app pages (7.3), open apps (apps page), apps on the audio page and `mac.topApps` bars.
    public var appsMissingIcons: Set<String> {
        var ids = Set<String>()
        for control in config.pages.flatMap(\.controls) {
            if case .openApp(let bundleID, _)? = control.action { ids.insert(bundleID) }
            if case .keyboardShortcut(let s)? = control.action, let bundleID = s.bundleID { ids.insert(bundleID) }
            if control.show == .mediaNowPlaying { ids.formUnion(PlaybackApp.allCases.map(\.bundleID)) }
            if control.show == .macTopApps { ids.formUnion(dashboard.topApps?.compactMap(\.bundleID) ?? []) }
        }
        ids.formUnion(config.pages.flatMap { $0.dynamic?.appBundleIDs ?? [] })
        if config.hasMeetingPage, let call = meeting { ids.insert(call.bundleID) }
        ids.formUnion(desktop.apps.compactMap(\.bundleID))
        ids.formUnion(audioKnown.values.compactMap(\.bundleID))
        return ids.filter { !icons.hasAppIcon($0) }
    }

    /// - Parameter currentPageID: the page this connection shows (protocol.md 7.3); nil or a
    ///   page that no longer exists means the first page.
    public func snapshot(currentPageID: String? = nil, overVPN: Bool = false,
                         view: DynamicView = DynamicView(), promptsShown: Int = 0) -> SnapshotBody {
        SnapshotBody(epoch: epoch, revision: 1, layoutRevision: layoutRevision,
                     layout: layout(currentPageID: currentPageID),
                     states: controlStates(overVPN: overVPN, view: view, promptsShown: promptsShown))
    }
}

/// What a `HostConnection` asks its driver to do.
public enum HostOutput: Equatable, Sendable {
    /// Send this frame as one WebSocket text message.
    case send(Data)
    /// Close the connection (after sending any frames before this output).
    case close
    /// Show the device name and code on the Mac and ask "Add" / "Reject".
    case pairingPending(PendingPairing)
    /// The pairing request went away (timeout, disconnect); hide the prompt.
    case pairingAbandoned(deviceID: String)
    case authenticated(deviceID: String)
    /// Run the action of this control (a validated key `down`). Report failure with
    /// `actionFailed(inputID:)`.
    case runAction(controlID: String, inputID: Int?)
    /// Apply a validated fader or rotary input to the control's value-taking action
    /// (`Action.acceptsValue`). Report failure with `actionFailed(inputID:)`.
    case runInput(controlID: String, event: InputEvent, inputID: Int?)
    /// Run a dynamic control's action (protocol.md 7.5, security.md 5.1). Every target in it
    /// comes from the host's own lists. Report failure with `actionFailed(inputID:)`.
    case runDynamic(DynamicRun, inputID: Int?)
    /// A held action ended (`up`, `cancel`, or its control changed): end its note (K7,
    /// security.md 5.13). Only for actions that do not `runsOnce`.
    case releaseAction(controlID: String)
    /// A valid `prompt.answer` closed this prompt (security.md 5.5): reply `answer` (`allow` or
    /// `deny`) to the waiting hook and send `prompt.clear` (`answered`) to the other connections.
    case promptAnswered(promptID: String, answer: ClaudeHookAnswer, deviceID: String)
    /// Send this fixed reply to the channel helper `channelID` (security.md 5.16). Report a
    /// failed write with `actionFailed(inputID:)`.
    case claudeReply(channelID: Int, text: String, controlID: String, inputID: Int?)
    /// Send this typed text to the channel helper `channelID` (security.md 5.16 "Typed text"),
    /// after "Send" on the Mac when `confirm` is set. Answer with `HostConnection.composeResult`
    /// (`re` = `messageID`) in every case; never log the text.
    case claudeCompose(channelID: Int, text: String, controlID: String?, messageID: Int?, confirm: Bool)
    /// `claude.target` moved the target: send `statesChanged` to every connection.
    case claudeTargetChanged
}

/// One remote connection on the host: handshake, pairing, auth and input checks
/// (protocol.md 5-6, security.md 4, K1, K6, K7). Pure state machine; DeckHost feeds it frames
/// and timer ticks and performs the outputs.
public final class HostConnection {
    public enum Phase: Equatable, Sendable {
        case awaitingHello
        case awaitingAuth
        /// A valid `pair.request` waits for "Add" on the Mac.
        case pairing(deviceID: String)
        case authenticated(deviceID: String)
        case closed
    }

    public private(set) var phase: Phase = .awaitingHello
    public let address: String
    /// The connection came in over the user's VPN (security.md 9): scripts stay off unless
    /// "Run scripts on remote connections" is on.
    public let overVPN: Bool
    private let core: HostCore
    private let channelBinding: Data
    private var nonce: Data?
    private var preAuthDeadline: Double
    private var lastReceived: Double
    private var lastPing: Double
    private var nextID = 1
    private var pressed: Set<String> = []
    /// The remote holds the EQ header to ask for FL Studio's spectrum (protocol.md 7.5). Kept out of
    /// `pressed` so page swipes, auto pages and config changes are not held up by it.
    private var spectrumHeld = false
    /// FL Studio pads held down on this connection, with the note-off each one sends on `up`, `cancel` or a
    /// closed connection (FLStudioPads.swift, K7). Bound at `down`: a bank or FL Studio change meanwhile does
    /// not move the note-off to another channel.
    private var heldPads: [String: FLPad] = [:]
    /// Faders between an accepted `begin` and their `end` (protocol.md 6.2, 6.4).
    private var dragging: Set<String> = []
    /// Accepted `begin`/`change`/`delta` times per control, for the 30/s limit (protocol.md 2).
    private var continuous: [String: [Double]] = [:]
    /// The states the remote has, and the stream counter it has seen (protocol.md 7.2).
    private var sentStates: [String: ControlState] = [:]
    /// The reply target as of the last states this connection was sent (security.md 5.16): a
    /// press goes only to the target the key showed.
    private var sentReplyTarget: Int?
    private var revision = 1
    private var keyDowns: [Double] = []
    /// Icon bytes sent in the last minute, for the 32 MiB/min limit (protocol.md 2, 7.4).
    private var iconSends: [(time: Double, bytes: Int)] = []
    private var lastResync = -Double.infinity
    /// The page this connection shows (protocol.md 7.3, 8: page choice is per connection) and
    /// the pages before it, for `back`. nil = the first page.
    private var currentPageID: String?
    private var pageHistory: [String] = []
    /// Last input or prompt answer (uptime seconds), for automatic pages (AutoPages.swift).
    private var lastTouch: Double
    /// The page a rule moved this connection to, and the page it showed before.
    private var autoShown: String?
    private var pageBeforeAuto: String?
    /// The iPad pinned its page (`page.request { "pin": true }`, protocol.md 7.3 "Pinning").
    public private(set) var pinned = false
    /// Menu targets and "More ›" groups of dynamic pages (protocol.md 7.5).
    public private(set) var view = DynamicView()
    /// What a dragged dynamic fader was bound to at `begin` (Mixr app ID or "output").
    private var dragBinding: [String: String] = [:]
    /// This connection as the owner of a Logic fader touch.
    private lazy var logicOwner = ObjectIdentifier(self).hashValue
    /// Capabilities the remote declared in `hello` (protocol.md 5.1, 7.7).
    public private(set) var remoteCapabilities: Set<String> = []
    /// Prompts this connection was sent `prompt.show` for and that are not cleared: the only
    /// ones it may answer (protocol.md 7.7).
    public private(set) var shownPrompts: Set<String> = []
    /// Arrival times of `prompt.answer`, for the 10/s limit (protocol.md 2).
    private var promptAnswers: [Double] = []
    /// Arrival times of `page.request`, for the 10/s limit (protocol.md 2).
    private var pageRequests: [Double] = []
    /// Arrival times of `claude.compose`, for the 1/s limit (protocol.md 2, 7.8).
    private var composeArrivals: [Double] = []
    private var selectArrivals: [Double] = []
    /// `DeviceInfo.kind` from `hello` (`ipad`, `iphone`), only to label this device's prompts.
    private var deviceKind: String?
    /// The last `claude.chat` sent; nil before the first (protocol.md 7.9).
    private var sentChat: ClaudeChatBody?
    static let pageHistoryLimit = 32

    /// - Parameters:
    ///   - channelBinding: `cb`, the 32-byte TLS exporter value of this session (security.md 4.2).
    ///   - address: source address, for throttling and logs.
    ///   - overVPN: the source filter accepted it as a VPN address (security.md 7, 9).
    public init(core: HostCore, channelBinding: Data, address: String, now: Double, overVPN: Bool = false) {
        self.core = core
        self.channelBinding = channelBinding
        self.address = address
        self.overVPN = overVPN
        self.preAuthDeadline = now + Limits.authTimeoutSeconds
        self.lastReceived = now
        self.lastPing = now
        self.lastTouch = now
    }

    public var deviceID: String? {
        if case .authenticated(let id) = phase { return id }
        return nil
    }

    public var isAuthenticated: Bool { deviceID != nil }

    // MARK: Frames

    public func receive(_ frame: Data, now: Double) -> [HostOutput] {
        guard phase != .closed else { return [] }
        lastReceived = now
        let limit = isAuthenticated ? Limits.frameBytesAfterAuth : Limits.frameBytesBeforeAuth
        guard frame.count <= limit else { return close() }
        guard let header = try? EnvelopeHeader.decode(frame) else {
            return isAuthenticated ? [send(.error(ErrorBody(code: .badMessage)))] : close()
        }
        switch header.messageType.hostHandlingFromRemote(authenticated: isAuthenticated) {
        case .close: return close()
        case .reject(let code): return [send(.error(ErrorBody(code: code)), re: header.id)]
        case .accept: break
        }
        if header.messageType == .promptAnswer {
            // Without `claudePrompt.v1` the type does not exist on this connection (7.7).
            guard remoteCapabilities.contains(ClaudePermission.capability) else {
                return [send(.error(ErrorBody(code: .unknownType)), re: header.id)]
            }
            // 4 KiB and 10/s per connection; extra ones are dropped (protocol.md 2). Every
            // arrival counts, valid or not.
            guard frame.count <= ClaudePermission.answerMaxBytes else { return [] }
            promptAnswers = promptAnswers.filter { now - $0 < 1 }
            guard promptAnswers.count < ClaudePermission.answersPerSecond else { return [] }
            promptAnswers.append(now)
        }
        if header.messageType == .claudeCompose {
            // Without `claudeCompose.v1` the type does not exist on this connection (7.8).
            guard remoteCapabilities.contains(ClaudeCompose.capability) else {
                return [send(.error(ErrorBody(code: .unknownType)), re: header.id)]
            }
            // 4 KiB and 1/s per connection; extra ones are dropped (protocol.md 2). Every
            // arrival counts, valid or not.
            guard frame.count <= ClaudeCompose.maxBytes else { return [] }
            composeArrivals = composeArrivals.filter { now - $0 < 1 }
            guard composeArrivals.count < ClaudeCompose.perSecond else { return [] }
            composeArrivals.append(now)
        }
        if header.messageType == .claudeSelect {
            // Without `claudeSession.v1` the type does not exist on this connection (7.8).
            guard remoteCapabilities.contains(ClaudeCompose.sessionCapability) else {
                return [send(.error(ErrorBody(code: .unknownType)), re: header.id)]
            }
            // Same frame limits as `claude.compose`, counted on their own.
            guard frame.count <= ClaudeCompose.maxBytes else { return [] }
            selectArrivals = selectArrivals.filter { now - $0 < 1 }
            // A dropped select is answered, so the sheet does not open on the old session.
            guard selectArrivals.count < ClaudeCompose.perSecond else {
                return [send(.error(ErrorBody(code: .actionFailed)), re: header.id)]
            }
            selectArrivals.append(now)
        }
        if header.messageType == .pageRequest {
            // 4 KiB and 10/s per connection; extra ones are dropped (protocol.md 2, 7.3).
            guard frame.count <= PageRequest.maxBytes else { return [] }
            pageRequests = pageRequests.filter { now - $0 < 1 }
            guard pageRequests.count < PageRequest.perSecond else { return [] }
            pageRequests.append(now)
        }
        guard let envelope = try? WireCoding.decode(frame) else {
            return isAuthenticated ? [send(.error(ErrorBody(code: .badMessage)), re: header.id)] : close()
        }
        switch envelope.message {
        case .ping: return [send(.pong, re: envelope.id)]
        case .pong: return []
        case .hello(let body): return hello(body, id: envelope.id)
        case .pairRequest(let body): return pairRequest(body, now: now)
        case .authResponse(let body): return authResponse(body, id: envelope.id, now: now)
        case .input(let body): return input(body, id: envelope.id, size: frame.count, now: now)
        case .iconRequest(let body): return iconRequest(body, id: envelope.id, now: now)
        case .resync: return resync(now: now)
        case .promptAnswer(let body): return promptAnswer(body, now: now)
        case .pageRequest(let body): return pageRequest(body, id: envelope.id, now: now)
        case .claudeCompose(let body): return claudeCompose(body, id: envelope.id, now: now)
        case .claudeSelect(let body): return claudeSelect(body, id: envelope.id)
        default: return close()     // unreachable: filtered by hostHandlingFromRemote
        }
    }

    /// Timers: pre-auth and pairing deadlines (K6), confirm timeout (4.2 step 7), liveness
    /// (protocol.md 5.3). Call about once a second.
    public func tick(now: Double) -> [HostOutput] {
        switch phase {
        case .closed:
            return []
        case .awaitingHello, .awaitingAuth:
            if now >= preAuthDeadline { return close() }
        case .pairing(let id):
            if now >= preAuthDeadline || core.pairing?.pending?.deviceID != id {
                core.rejectPairing(deviceID: id)
                return [send(.error(ErrorBody(code: .pairingRejected))), .pairingAbandoned(deviceID: id)]
                    + close()
            }
            if let p = core.pairing?.pending, now - p.requestedAt >= PairingWindow.confirmTimeout {
                core.rejectPairing(deviceID: id)
                return [send(.error(ErrorBody(code: .pairingRejected))), .pairingAbandoned(deviceID: id)]
                    + close()
            }
        case .authenticated:
            if now - lastReceived >= Limits.deadAfterSilenceSeconds { return close() }
            var out = autoPage(now: now)
            if now - max(lastReceived, lastPing) >= Limits.pingAfterSilenceSeconds {
                lastPing = now
                let id = nextID
                nextID += 1
                out.append(send(.ping, id: id))
            }
            return out
        }
        return []
    }

    /// Page rules and idle return (config.md `autoPages`, `idleHomeMinutes`; protocol.md 7.3).
    /// A connection touched in the last `touchGrace` seconds is left alone until it is quiet.
    private func autoPage(now: Double) -> [HostOutput] {
        // The iPad asked to stay where it is (7.3 "Pinning"): no rule, no idle return.
        guard !pinned else { return [] }
        // Not under a finger: no input for `touchGrace` seconds and nothing held (K7).
        let quiet = now - lastTouch >= AutoPages.touchGrace && pressed.isEmpty && dragging.isEmpty
            && heldPads.isEmpty
        let target = core.autoPageTarget
        let first = core.layout().pages.homePageID
        let idleExpired = core.idleHomeSeconds.map { now - lastTouch >= $0 } ?? false
        if target != autoShown {
            // A start or an end waits until the connection is quiet; nothing is dropped.
            guard quiet else { return [] }
            let shown = shownPageID
            if let target {
                // A new rule, or the user left the previous rule's page: remember where they are.
                if autoShown == nil || shown != autoShown { pageBeforeAuto = shown }
                autoShown = target
                return showPage(.go(pageID: target))
            }
            // The rule stopped: go back only if the page is still the one it showed; straight to
            // the first page if the idle time already passed (one move, not two).
            let ruled = autoShown
            let before = pageBeforeAuto
            autoShown = nil
            pageBeforeAuto = nil
            guard shown == ruled, let before else { return [] }
            return showPage(.go(pageID: idleExpired ? (first ?? before) : before))
        }
        // The App tab follows the app in front, and an app's page stays while its app is in front.
        if target == nil, quiet, let app = core.appTabPageID {
            let shown = shownPageID
            if shown == app { return [] }
            if core.config.pages.contains(where: { $0.pageID == shown && $0.dynamic?.isAppPage == true }) {
                return showPage(.go(pageID: app))
            }
        }
        if target == nil, idleExpired, quiet, let first, shownPageID != first {
            return showPage(.go(pageID: first))
        }
        return []
    }

    /// The Mac answered the pairing prompt for `deviceID`. Other connections ignore it.
    public func pairingResolved(deviceID: String, accepted: Bool) -> [HostOutput] {
        guard phase == .pairing(deviceID: deviceID) else { return [] }
        guard accepted else {
            return [send(.error(ErrorBody(code: .pairingRejected)))] + close()
        }
        // Paired: auth starts at once on the same connection (step 8).
        phase = .awaitingAuth
        return [send(.pairAccept(PairAcceptBody(deviceID: deviceID))), challenge()]
    }

    /// The action for an `input` failed on the Mac (K8: no script output, only the code).
    public func actionFailed(inputID: Int?) -> [HostOutput] {
        guard isAuthenticated else { return [] }
        return [send(.error(ErrorBody(code: .actionFailed)), re: inputID)]
    }

    /// The host configuration or permissions changed (protocol.md 6.4, 7.1). A pressed key
    /// whose control is gone or now has another action is cancelled: its later `up` is ignored
    /// and a new `down` starts fresh. Authenticated connections get a new `snapshot`.
    public func hostChanged(previous: HostConfig) -> [HostOutput] {
        guard isAuthenticated else { return [] }
        let unchanged: (String) -> Bool = { id in
            guard let now = self.core.config.control(id: id), let before = previous.control(id: id) else {
                return false
            }
            return now.action == before.action && now.kind == before.kind
        }
        let released = pressed.filter { !unchanged($0) }
        pressed = pressed.filter(unchanged)
        // A page that is gone falls back to the first page (protocol.md 7.3).
        let pageIDs = Set(core.layout().pages.map(\.pageID))
        if let id = currentPageID, !pageIDs.contains(id) { currentPageID = nil }
        pageHistory = pageHistory.filter(pageIDs.contains)
        // A dragged fader whose action changed stops; its later `end` is ignored (6.4). Mixr
        // already has the last value, so nothing needs to be applied.
        dragging = dragging.filter { unchanged($0) || core.dynamicSlot($0) != nil }
        dragBinding = dragBinding.filter { dragging.contains($0.key) }
        // A held key whose action changed ends now; DeckHost ends notes of removed controls too.
        let ends = released.filter { previous.control(id: $0)?.action?.runsOnce == false }
            .sorted().map { HostOutput.releaseAction(controlID: $0) }
        return ends + [sendSnapshot()]
    }

    /// Control states changed on the host without a layout change (Mixr state, protocol.md
    /// 9.3). Sends one `state.patch` with the fields that differ from what the remote has.
    public func statesChanged() -> [HostOutput] {
        guard isAuthenticated else { return [] }
        let now = core.controlStates(overVPN: overVPN, view: shownView, promptsShown: shownPrompts.count)
        // Same label means the same target for the user, so this follows even without a patch.
        sentReplyTarget = core.claudeChannels.target?.id
        // The chat follows the target and the device marks (protocol.md 7.9).
        return patch(now) + chatChanged()
    }

    /// FL Studio's mixer changed, about 20 times a second while it plays: only its own controls, and
    /// only to a connection that shows them. Others catch up with `statesChanged` or `showPage`.
    public func flStudioChanged() -> [HostOutput] {
        guard isAuthenticated else { return [] }
        let shown = shownView
        guard shown.showsLevels else { return [] }
        return patch(core.flStudioStates(view: shown))
    }

    /// Ableton Live's mixer changed, like `flStudioChanged`.
    public func abletonChanged() -> [HostOutput] {
        guard isAuthenticated else { return [] }
        let shown = shownView
        guard shown.showsAbletonLevels else { return [] }
        return patch(core.abletonStates(view: shown))
    }

    /// Logic Pro's mixer changed, like `flStudioChanged`.
    public func logicChanged() -> [HostOutput] {
        guard isAuthenticated else { return [] }
        let shown = shownView
        guard shown.showsLogicLevels else { return [] }
        return patch(core.logicStates(view: shown))
    }

    /// One `state.patch` with the fields of `now` that differ from what the remote has.
    private func patch(_ now: [String: ControlState]) -> [HostOutput] {
        var changes: [String: ControlStatePatch] = [:]
        for (id, state) in now {
            let old = sentStates[id] ?? ControlState()
            let patch = ControlStatePatch(diff: old, state)
            if patch != ControlStatePatch() { changes[id] = patch }
        }
        guard !changes.isEmpty else { return [] }
        revision += 1
        for (id, state) in now { sentStates[id] = state }
        return [send(.statePatch(StatePatchBody(epoch: core.epoch, revision: revision, changes: changes)))]
    }

    /// `view`, and whether the FL Studio Mixer is on screen.
    private var shownView: DynamicView {
        var v = view
        let shown = shownPageID
        v.showsLevels = core.config.pages.contains { $0.dynamic == .flStudio && $0.pageID == shown }
        v.showsAbletonLevels = core.config.pages.contains { $0.dynamic == .ableton && $0.pageID == shown }
        v.showsLogicLevels = core.config.pages.contains { $0.dynamic == .logic && $0.pageID == shown }
        return v
    }

    /// The device was removed on the Mac (security.md 4.4).
    public func deviceRemoved(_ id: String) -> [HostOutput] {
        deviceID == id ? close() : []
    }

    /// A push-to-talk key (`mixr.input.talk`) is held on this connection now. DeckHost keeps the
    /// microphone open while any connection holds one (protocol.md 9.4, K7): `up`, `cancel`, a
    /// closed connection and a key that stops being runnable (removed, disabled, permission,
    /// VPN, confirm on Mac) all end it.
    public var holdsTalkKey: Bool {
        guard isAuthenticated else { return false }
        return pressed.contains { id in
            guard let control = core.config.control(id: id), control.action == .mixrInputTalk else {
                return false
            }
            return core.isRunnable(control, overVPN: overVPN)
        }
    }

    /// This connection shows the FL Studio page: DeckHost asks the script for the pads' names and colours
    /// (FLStudioPads.leaseCC) while any connection does.
    public var showsFLStudioPage: Bool { isAuthenticated && shownView.showsLevels }

    /// The EQ page on this connection shows FL Studio's spectrum: it holds the EQ header
    /// (protocol.md 7.5), shows the FL Studio page, and is not over VPN (security.md 8). DeckHost
    /// keeps Mixr's spectrum lease while any connection does.
    public var holdsSpectrumKey: Bool {
        guard isAuthenticated, !overVPN, shownView.showsLevels else { return false }
        return spectrumHeld && core.dynamicControl(.flStudioPlugin(.eqHeader), view: shownView).isRunnable
    }

    /// True while this connection holds `controlID` down. DeckHost ends a shared held output
    /// (a MIDI note) only when no other connection still holds that key (K7).
    public func isPressing(_ controlID: String) -> Bool {
        isAuthenticated && pressed.contains(controlID)
    }

    /// The transport closed. Pressed keys are cancelled (K7); returns their control IDs. A
    /// connection the host already closed has nothing left: its keys were released then.
    @discardableResult
    public func transportClosed() -> [String] {
        let cancelled = Array(pressed)
        _ = close()
        return cancelled
    }

    // MARK: Handshake

    private func hello(_ body: HelloBody, id: Int?) -> [HostOutput] {
        guard phase == .awaitingHello, body.role == .remote, let range = body.protocol else {
            return close()
        }
        guard let selected = DeckProtocol.negotiate(local: DeckProtocol.supported, remote: range) else {
            return [send(.error(ErrorBody(code: .versionUnsupported, host: DeckProtocol.supported)), re: id)]
                + close()
        }
        phase = .awaitingAuth
        remoteCapabilities = Set(body.capabilities)
        deviceKind = body.device?.kind
        let reply = HelloBody(selected: selected, hostID: core.hostID, app: core.app, role: .host,
                              capabilities: ["icons.v1", ClaudePermission.capability, PageRequest.capability,
                                             PageRequest.pinCapability, ClaudeCompose.capability,
                                             ClaudeCompose.sessionCapability,
                                             ClaudeChat.capability])
        return [send(.hello(reply), re: id), challenge()]
    }

    private func challenge() -> HostOutput {
        let n = DeckCrypto.randomBytes(DeckCrypto.nonceLength)
        nonce = n
        return send(.authChallenge(AuthChallengeBody(nonce: Base64URL.encode(n))))
    }

    private func pairRequest(_ body: PairRequestBody, now: Double) -> [HostOutput] {
        guard phase == .awaitingAuth else { return close() }
        switch core.evaluatePairing(body, channelBinding: channelBinding, address: address, now: now) {
        case .awaitingConfirmation(let p):
            phase = .pairing(deviceID: p.deviceID)
            preAuthDeadline = now + Limits.pairingConnectionSeconds
            return [.pairingPending(p)]
        case .closed:
            return [send(.error(ErrorBody(code: .pairingClosed)))] + close()
        case .busy:
            return [send(.error(ErrorBody(code: .busy)))] + close()
        case .rejected:
            return [send(.error(ErrorBody(code: .pairingRejected)))] + close()
        }
    }

    private func authResponse(_ body: AuthResponseBody, id: Int?, now: Double) -> [HostOutput] {
        guard phase == .awaitingAuth, let nonce else { return close() }
        // One answer per challenge.
        self.nonce = nil
        // Unknown device and bad signature get the same answer (security.md 4.3 step 3).
        let fail = [send(.error(ErrorBody(code: .authFailed)), re: id)] + close()
        guard !core.authThrottle.isBlocked(address, now: now) else { return fail }
        let transcript = Transcript.auth(hostID: core.hostID, nonce: nonce, channelBinding: channelBinding)
        guard let device = core.registry.device(id: body.deviceID),
              let publicKey = Base64URL.decode(device.publicKey),
              let signature = Base64URL.decode(body.signature),
              DeckCrypto.verify(signature: signature, of: transcript, publicKey: publicKey) else {
            core.authThrottle.recordFailure(address, now: now)
            return fail
        }
        guard core.authenticatedConnections < Limits.authenticatedConnections else {
            return [send(.error(ErrorBody(code: .busy)), re: id)] + close()
        }
        core.authenticatedConnections += 1
        phase = .authenticated(deviceID: device.deviceID)
        lastPing = now
        // Open prompts go again with their remaining time, same promptID (protocol.md 7.7).
        return [send(.authOK, re: id), .authenticated(deviceID: device.deviceID),
                sendSnapshot()] + syncPrompts(now: now) + chatChanged()
    }

    // MARK: After auth (K1)

    private func input(_ body: InputBody, id: Int?, size: Int, now: Double) -> [HostOutput] {
        lastTouch = now
        guard size <= Limits.inputMessageBytes else {
            return [send(.error(ErrorBody(code: .badMessage)), re: id)]
        }
        do {
            try body.validate(currentLayoutRevision: core.layoutRevision,
                              controlKinds: core.layout().controlKinds)
        } catch let error as InputValidationError {
            var out = [send(.error(ErrorBody(code: error.code)), re: id)]
            if error == .staleLayout { out.append(sendSnapshot()) }
            return out
        } catch {
            return [send(.error(ErrorBody(code: .badMessage)), re: id)]
        }
        switch body.event {
        case .key(.down):
            // 60 downs per second per connection; a dropped down is never pressed, so its
            // up/cancel is ignored below (protocol.md 2).
            keyDowns = keyDowns.filter { now - $0 < 1 }
            guard keyDowns.count < Limits.keyDownsPerSecondPerConnection else {
                return [send(.error(ErrorBody(code: .rateLimited)), re: id)]
            }
            keyDowns.append(now)
            let slot = core.dynamicSlot(body.controlID)
            // A velocity only on a pad (protocol.md 6.1).
            if body.velocity != nil {
                guard case .flStudioPad(.pad)? = slot, body.part == nil else {
                    return [send(.error(ErrorBody(code: .badMessage)), re: id)]
                }
            }
            if let part = body.part { return mediaKeyDown(body.controlID, part, id: id) }
            if let slot { return dynamicKeyDown(slot, velocity: body.velocity, id: id) }
            guard !pressed.contains(body.controlID) else { return [] }
            guard let control = core.config.control(id: body.controlID),
                  core.isRunnable(control, overVPN: overVPN) else {
                return [send(.error(ErrorBody(code: .actionFailed)), re: id)]
            }
            // Page keys change only this connection's view; nothing runs on the Mac (7.3). They
            // are not recorded as pressed: the key leaves the screen with its page, so its `up`
            // may never come, and nothing is held that a `cancel` would have to release.
            if case .page(let target)? = control.action { return showPage(target) }
            if let action = control.action, action.isClaudeChannel {
                return claudeKeyDown(control.controlID, action, id: id, now: now)
            }
            // A new Claude session: the same device and VPN rule as replies (security.md 5.18).
            if control.action?.kind == .claudeNewSession {
                guard canReplyToClaude else { return [send(.error(ErrorBody(code: .actionFailed)), re: id)] }
                guard core.allowNewSession(now: now) else { return [] }
            }
            pressed.insert(body.controlID)
            return [.runAction(controlID: body.controlID, inputID: id)]
        case .key(.up), .key(.cancel):
            // Finishing events are never rate limited or revision checked (K7). A card
            // button is never recorded as pressed (protocol.md 6.1).
            guard body.part == nil else { return [] }
            if body.controlID == DynamicSlot.flStudioPlugin(.eqHeader).controlID { spectrumHeld = false }
            if let pad = heldPads.removeValue(forKey: body.controlID) {
                let off = core.releaseFLPad(pad)
                return off.isEmpty ? [] : [.runDynamic(.output(off), inputID: nil)]
            }
            guard pressed.remove(body.controlID) != nil else { return [] }
            return core.config.control(id: body.controlID)?.action?.runsOnce == false
                ? [.releaseAction(controlID: body.controlID)] : []
        case .fader(.end, _):
            // Finishing: never rate limited; only for a fader whose `begin` was accepted.
            guard dragging.remove(body.controlID) != nil else { return [] }
            if let slot = core.dynamicSlot(body.controlID) {
                return dynamicValue(slot, body, id: id, finishing: true)
            }
            guard let control = core.config.control(id: body.controlID),
                  core.isRunnable(control, overVPN: overVPN) else {
                return []
            }
            return [.runInput(controlID: body.controlID, event: body.event, inputID: id)]
        case .fader(.change, _):
            guard dragging.contains(body.controlID) else { return [] }
            return continuousInput(body, id: id, now: now)
        case .fader(.begin, _):
            let out = continuousInput(body, id: id, now: now)
            switch out.first {
            case .runInput?, .runDynamic?: dragging.insert(body.controlID)
            default: break
            }
            return out
        case .rotary:
            return continuousInput(body, id: id, now: now)
        }
    }

    /// A Now Playing card button (protocol.md 6.1, security.md 5.6): only on a
    /// `media.nowPlaying` tile, sent to the app the card shows now; nothing if none runs.
    private func mediaKeyDown(_ controlID: String, _ part: MediaPart, id: Int?) -> [HostOutput] {
        guard core.config.control(id: controlID)?.show == .mediaNowPlaying,
              let app = core.dashboard.nowPlaying.app else {
            return [send(.error(ErrorBody(code: .actionFailed)), re: id)]
        }
        return [.runDynamic(.app(.media(app, part)), inputID: id)]
    }

    /// Fader `begin`/`change` and rotary `delta` (protocol.md 2, 6.2, 6.3): 30 per second per
    /// control, extra ones are dropped; only for runnable controls with a value-taking action.
    private func continuousInput(_ body: InputBody, id: Int?, now: Double) -> [HostOutput] {
        let recent = (continuous[body.controlID] ?? []).filter { now - $0 < 1 }
        guard recent.count < Limits.continuousEventsPerSecondPerControl else {
            continuous[body.controlID] = recent
            return []
        }
        // Refused inputs count too, so a disabled control is not an unlimited error source.
        continuous[body.controlID] = recent + [now]
        if let slot = core.dynamicSlot(body.controlID) {
            return dynamicValue(slot, body, id: id, finishing: false)
        }
        guard let control = core.config.control(id: body.controlID),
              core.isRunnable(control, overVPN: overVPN),
              control.action?.acceptsValue == true else {
            return [send(.error(ErrorBody(code: .actionFailed)), re: id)]
        }
        return [.runInput(controlID: body.controlID, event: body.event, inputID: id)]
    }

    // MARK: Pages (protocol.md 7.3)

    /// The page this connection shows now.
    public var shownPageID: String {
        let pages = core.layout().pages
        if let id = currentPageID, pages.contains(where: { $0.pageID == id }) { return id }
        return pages.homePageID ?? ""
    }

    /// Swipe or page dot on the iPad (protocol.md 7.3, security.md K1): a request the host may
    /// ignore. Only pages with a dot (not hidden menus), no wrap at the ends, nothing from a menu
    /// page or while a key is held or a fader dragged (K7). Runs nothing on the Mac.
    private func pageRequest(_ body: PageRequestBody, id: Int?, now: Double) -> [HostOutput] {
        guard body.isWellFormed else { return [send(.error(ErrorBody(code: .badMessage)), re: id)] }
        lastTouch = now
        if let pin = body.pin {
            // "Stay on this page" (7.3 "Pinning"): no page changes now; automatic moves stop
            // or resume. A rule that holds when the pin is lifted moves the iPad once it is quiet.
            // Only a real change forgets the rule state; a repeated pin keeps the way back.
            guard pin != pinned else { return [] }
            pinned = pin
            autoShown = nil
            pageBeforeAuto = nil
            return []
        }
        guard pressed.isEmpty, dragging.isEmpty else { return [] }
        let visible = core.layout().pages.filter { $0.hidden != true }.map(\.pageID)
        // A swipe walks the tabs; the overview may also ask for an app's page without one now.
        let tabs = core.tabPageIDs(current: shownPageID)
        // On a menu page neither a swipe nor a dot leaves it; the menu has "‹ Back" (7.5).
        guard let i = tabs.firstIndex(of: shownPageID) else { return [] }
        let destination: String?
        if let direction = body.direction {
            let j = direction == .next ? i + 1 : i - 1
            destination = tabs.indices.contains(j) ? tabs[j] : nil
        } else {
            destination = body.pageID.flatMap { visible.contains($0) ? $0 : nil }
        }
        guard let destination else { return [] }
        return showPage(.go(pageID: destination))
    }

    /// Moves this connection to another page and sends `page.show`. Going to the page already
    /// shown sends nothing. `page.show` advances only this connection's `revision`; the
    /// `layoutRevision` stays the same.
    private func showPage(_ target: PageTarget) -> [HostOutput] {
        // `next`/`previous` walk the configured pages; `go` and `back` may also reach a hidden
        // menu page (protocol.md 7.5).
        // A page left out of the layout (the audio page without Mixr) is skipped.
        let pages = core.tabPageIDs(current: shownPageID)
        let reachable = core.layout().pages.map(\.pageID)
        let current = shownPageID
        var destination: String?
        switch target {
        case .go(let id):
            destination = id
        case .back:
            while let last = pageHistory.popLast() {
                if last != current, reachable.contains(last) { destination = last; break }
            }
            destination = destination ?? pages.first
        case .next, .previous:
            // From a menu page, next/previous count from the first page.
            guard !pages.isEmpty else { break }
            let i = pages.firstIndex(of: current) ?? 0
            let step = target == .next ? 1 : -1
            destination = pages[(i + step + pages.count) % pages.count]
        }
        guard let destination, destination != current, reachable.contains(destination) else { return [] }
        if target != .back {
            pageHistory.append(current)
            if pageHistory.count > Self.pageHistoryLimit { pageHistory.removeFirst() }
        }
        currentPageID = destination
        revision += 1
        // The mixer's state as it is now; it is not sent while another page is shown.
        return [send(.pageShow(PageShowBody(pageID: destination, revision: revision)))] + flStudioChanged() + abletonChanged()
            + logicChanged()
    }

    // MARK: Dynamic pages (protocol.md 7.5, security.md 5.1)

    /// A key `down` on a generated control. Dynamic keys are one-shot: they are not recorded as
    /// pressed (menus change the page under the finger, like page keys).
    private func dynamicKeyDown(_ slot: DynamicSlot, velocity: Double? = nil, id: Int?) -> [HostOutput] {
        let control = core.dynamicControl(slot, view: view)
        guard control.isRunnable else { return [send(.error(ErrorBody(code: .actionFailed)), re: id)] }
        switch control.behavior {
        case .none:
            return []
        case .openAppMenu(let app):
            // The menu acts on this app until it is opened again, whatever the slots do later.
            view.appMenuTarget = app
            view.appMenuDisplays = core.desktop.displays.map(\.id)
            return statesChanged() + showPage(.go(pageID: DynamicLayout.appMenuPageID))
        case .openAudioMenu(let appID):
            view.audioMenuTarget = appID
            view.audioMenuDevices = core.mixr.devices.map(\.uid)
            return statesChanged() + showPage(.go(pageID: DynamicLayout.audioMenuPageID))
        case .nextGroup(let kind):
            if kind == .apps { view.appsGroup += 1 } else { view.audioGroup += 1 }
            let per = kind == .apps ? DynamicLayout.appSlots(core.grid) : DynamicLayout.audioColumns(core.grid)
            let count = (kind == .apps ? core.appSlots.groupCount(perGroup: per)
                         : core.audioSlots.groupCount(perGroup: per))
            if kind == .apps { view.appsGroup %= count } else { view.audioGroup %= count }
            return statesChanged()
        case .flStudioGroup(let group):
            view.flStudioGroup = group
            return flStudioChanged()
        case .flStudioSwitch(let flag, let track):
            return [.runDynamic(.output(core.toggleFLStudio(flag, track, now: lastTouch)), inputID: id)]
        case .flStudioSelect(let track):
            return [.runDynamic(.output(core.selectFLStudioTrack(track, now: lastTouch)), inputID: id)]
        case .flStudioTransport(let key):
            return [.runDynamic(.output(core.flStudioTransportMessage(key)), inputID: id)]
        case .flStudioParameter(let parameter, let track):
            return [.runDynamic(.output(core.toggleFLStudio(parameter, track, now: lastTouch)), inputID: id)]
        case .flStudioPluginLearn(let knob, let target):
            return [.runDynamic(.output(core.learnFLPlugin(knob, target)), inputID: id)] + flStudioChanged()
        case .flStudioPluginTarget(let target):
            return [.runDynamic(.output(core.selectFLPlugin(target)), inputID: id)]
        case .flStudioPluginPreset(let target, let next):
            return [.runDynamic(.output(core.flPluginPreset(target, next: next)), inputID: id)]
        case .flStudioEQSpectrum:
            // Held, not run: DeckHost asks Mixr for the spectrum while a connection holds it
            // (`holdsSpectrumKey`); `up`, `cancel` and a closed connection end it (K7).
            spectrumHeld = true
            return []
        case .flStudioPad(let pad):
            // Held, like the EQ header: the note sounds until `up`, `cancel` or a closed connection (K7).
            guard heldPads[slot.controlID] == nil else { return [] }
            heldPads[slot.controlID] = pad
            core.flPadHolders[FLPadNote(pad), default: 0] += 1
            return [.runDynamic(.output(FLStudioPads.noteOn(pad, velocity: FLStudioPads.velocity(velocity))), inputID: id)]
        case .flStudioPadBank(let bank):
            view.flStudioPadBank = bank
            return flStudioChanged()
        case .flStudioEQ(let band, let field, let target) where FLEQField.toggles.contains(field):
            return [.runDynamic(.output(core.toggleFLEQ(band, field, target, now: lastTouch)), inputID: id)]
                + flStudioChanged()
        case .flStudioEQGlobal(let g, let target) where g.isToggle:
            return [.runDynamic(.output(core.toggleFLEQGlobal(g, target, now: lastTouch)), inputID: id)]
                + flStudioChanged()
        case .flStudioVolume, .abletonVolume, .logicVolume, .logicPan, .flStudioPluginKnob, .flStudioEQ,
             .flStudioEQGlobal:
            return []
        case .logicSwitch(let flag, let strip):
            return [.runDynamic(.output(core.toggleLogic(flag, strip)), inputID: id)]
        case .logicSelect(let strip):
            return [.runDynamic(.output(core.selectLogic(strip)), inputID: id)]
        case .logicTransport(let key):
            return [.runDynamic(.output(core.logicTransportMessage(key)), inputID: id)]
        case .logicGroup(let group):
            return [.runDynamic(.output(core.showLogicGroup(group)), inputID: id)] + logicChanged()
        case .abletonGroup(let group):
            view.abletonGroup = group
            return [.runDynamic(.output(core.showAbletonWindow(view)), inputID: id)] + abletonChanged()
        case .abletonScenes(let up):
            view.abletonScene = core.abletonSceneOffset(view) + (up ? -1 : 1) * AbletonClips.perPage
            view.abletonScene = core.abletonSceneOffset(view)
            return [.runDynamic(.output(core.showAbletonWindow(view)), inputID: id)] + abletonChanged()
        case .abletonParameter(let parameter, let track):
            return [.runDynamic(.output(core.toggleAbleton(parameter, track, now: lastTouch)), inputID: id)]
        case .abletonRefresh:
            return [.runDynamic(.output(core.showAbletonWindow(view)), inputID: id)] + abletonChanged()
        case .abletonClip(let track, let scene):
            return [.runDynamic(.output(core.showAbletonWindow(view) + core.fireAbletonClip(track: track, scene: scene)),
                                inputID: id)]
        case .abletonScene(let scene):
            return [.runDynamic(.output(core.showAbletonWindow(view)
                + core.abletonSessionMessage(AbletonClips.sceneCC, scene)), inputID: id)]
        case .abletonStopTrack(let track):
            return [.runDynamic(.output(core.abletonSessionMessage(AbletonClips.stopTrackCC, track)), inputID: id)]
        case .abletonStopAll:
            return [.runDynamic(.output(core.abletonSessionMessage(AbletonClips.stopAllCC, 127)), inputID: id)]
        case .abletonSwitch(let flag, let track):
            return [.runDynamic(.output(core.toggleAbleton(flag, track, now: lastTouch)), inputID: id)]
        case .abletonSelect(let track):
            return [.runDynamic(.output(core.selectAbletonTrack(track, now: lastTouch)), inputID: id)]
        case .abletonTransport(let key):
            return [.runDynamic(.output(core.abletonTransportMessage(key)), inputID: id)]
        case .meeting(let key):
            return [.runDynamic(.meeting(key), inputID: id)]
        case .finalCut(let key):
            guard core.config.pages.contains(where: { $0.pageID == shownPageID && $0.dynamic == .finalCut })
            else { return [send(.error(ErrorBody(code: .actionFailed)), re: id)] }
            return [.runDynamic(.finalCut(key), inputID: id)]
        case .back:
            return showPage(.back)
        case .app(let action, let thenBack):
            return [.runDynamic(.app(action), inputID: id)] + (thenBack ? showPage(.back) : [])
        case .mixr(let action, _):
            return [.runDynamic(.mixr(action, .key(.down)), inputID: id)]
        }
    }

    /// Fader and rotary input on a generated control. A drag stays bound to what the slot held
    /// at `begin`; if the slot now holds another app, the rest of the drag is ignored (7.5).
    private func dynamicValue(_ slot: DynamicSlot, _ body: InputBody, id: Int?, finishing: Bool) -> [HostOutput] {
        let control = core.dynamicControl(slot, view: view)
        let binding: String, run: () -> DynamicRun
        switch control.behavior {
        case .mixr(let action, let id) where control.isRunnable && action.acceptsValue:
            binding = id
            run = { .mixr(action, body.event) }
        case .flStudioVolume(let track) where control.isRunnable:
            binding = "flStudio.\(track)"
            run = {
                guard case .fader(_, let value) = body.event else { return .output([]) }
                return .output(self.core.setFLStudioVolume(track, value, now: self.lastTouch))
            }
        case .abletonVolume(let track) where control.isRunnable:
            binding = "ableton.\(track)"
            run = {
                guard case .fader(_, let value) = body.event else { return .output([]) }
                return .output(self.core.setAbletonVolume(track, value, now: self.lastTouch))
            }
        case .logicVolume(let strip) where control.isRunnable:
            // The bank: the same strip of another bank is another channel.
            binding = "logic.\(core.logic.bank).\(strip)"
            run = {
                guard case .fader(let phase, let value) = body.event else { return .output([]) }
                return .output(self.core.setLogicVolume(strip, phase, value, now: self.lastTouch,
                                                        owner: self.logicOwner))
            }
        case .logicPan(let strip) where control.isRunnable:
            binding = "logic.\(core.logic.bank).\(strip).pan"
            run = {
                guard case .fader(_, let value) = body.event else { return .output([]) }
                return .output(self.core.setLogicPan(strip, value, now: self.lastTouch))
            }
        case .abletonParameter(let parameter, let track) where control.isRunnable:
            binding = "ableton.\(track).\(parameter)"
            run = {
                guard case .fader(_, let value) = body.event else { return .output([]) }
                return .output(self.core.setAbleton(parameter, track, value, now: self.lastTouch))
            }
        case .flStudioPluginKnob(let knob, let target, let param) where control.isRunnable:
            binding = "flStudio.plugin.\(target.index).\(target.slot).\(knob).\(param)"
            run = {
                guard case .fader(_, let value) = body.event else { return .output([]) }
                return .output(self.core.setFLPlugin(knob, target, param: param, value, now: self.lastTouch))
            }
        case .flStudioEQ(let band, let field, let target)
            where control.isRunnable && !FLEQField.toggles.contains(field):
            binding = "flStudio.eq.\(target.index).\(target.slot).\(band).\(field.id)"
            run = {
                guard case .fader(_, let value) = body.event else { return .output([]) }
                return .output(self.core.setFLEQ(band, field, target, value, now: self.lastTouch))
            }
        case .flStudioEQGlobal(let g, let target) where control.isRunnable && !g.isToggle:
            binding = "flStudio.eq.\(target.index).\(target.slot).global.\(g.rawValue)"
            run = {
                guard case .fader(_, let value) = body.event else { return .output([]) }
                return .output(self.core.setFLEQGlobal(g, target, value, now: self.lastTouch))
            }
        case .flStudioParameter(let parameter, let track) where control.isRunnable:
            binding = "flStudio.\(track).\(parameter)"
            run = {
                guard case .fader(_, let value) = body.event else { return .output([]) }
                return .output(self.core.setFLStudio(parameter, track, value, now: self.lastTouch))
            }
        default:
            if case .fader = body.event { dragBinding[body.controlID] = nil }
            return finishing ? [] : [send(.error(ErrorBody(code: .actionFailed)), re: id)]
        }
        switch body.event {
        case .fader(.begin, _):
            dragBinding[body.controlID] = binding
        case .fader(let phase, _):
            guard dragBinding[body.controlID] == binding else {
                dragBinding[body.controlID] = nil
                dragging.remove(body.controlID)
                return []
            }
            if phase == .end { dragBinding[body.controlID] = nil }
        default:
            break
        }
        return [.runDynamic(run(), inputID: id)]
    }

    /// One answer per hash: `icon.data`, or `unknown_icon`, or `rate_limited` once this
    /// connection has had 32 MiB of icons in the last minute (protocol.md 2, 7.4).
    private func iconRequest(_ body: IconRequestBody, id: Int?, now: Double) -> [HostOutput] {
        guard body.isWithinLimit else { return [send(.error(ErrorBody(code: .badMessage)), re: id)] }
        iconSends.removeAll { now - $0.time >= 60 }
        var used = iconSends.reduce(0) { $0 + $1.bytes }
        return body.hashes.map { hash in
            guard let data = core.icons.data(hash) else {
                return send(.error(ErrorBody(code: .unknownIcon)), re: id)
            }
            guard used + data.count <= Limits.iconBytesPerMinutePerConnection else {
                return send(.error(ErrorBody(code: .rateLimited)), re: id)
            }
            used += data.count
            iconSends.append((now, data.count))
            let body = IconDataBody(hash: hash, mime: "image/png", data: data.base64EncodedString())
            return send(.iconData(body), re: id)
        }
    }

    private func resync(now: Double) -> [HostOutput] {
        guard now - lastResync >= 1.0 / Double(Limits.resyncPerSecondPerConnection) else { return [] }
        lastResync = now
        return [sendSnapshot()]
    }

    // MARK: Claude replies (security.md 5.16)

    /// This connection may send Claude replies and move the target: not over VPN (never in v1),
    /// and the device is marked on the Mac (the same mark as permission prompts, 5.5).
    public var canReplyToClaude: Bool {
        guard let id = deviceID, !overVPN, core.config.settings.claudeReplies else { return false }
        return core.registry.device(id: id)?.claudeApprovals == true
    }

    private func claudeKeyDown(_ controlID: String, _ action: Action, id: Int?, now: Double) -> [HostOutput] {
        guard canReplyToClaude, let target = core.claudeChannels.target else {
            return [send(.error(ErrorBody(code: .actionFailed)), re: id)]
        }
        switch action {
        case .claudeTarget:
            core.claudeChannels.cycle()
            return [.claudeTargetChanged]
        case .claudeReply(let text):
            // The target changed since this iPad was told: nothing goes, the new one is shown.
            guard target.id == sentReplyTarget else {
                return [send(.error(ErrorBody(code: .actionFailed)), re: id)] + statesChanged()
            }
            // One per session per 3 s; a held key does not repeat (pressed until `up`). With
            // "Confirm on Mac" the send is counted at delivery (`allowConfirmedSend`).
            let confirm = core.config.control(id: controlID)?.confirmOnMac == true
            guard !pressed.contains(controlID),
                  confirm ? core.claudeChannels.canSend(to: target, now: now)
                          : core.claudeChannels.allowSend(to: target, now: now) else {
                return []
            }
            pressed.insert(controlID)
            return [.claudeReply(channelID: target.id, text: text, controlID: controlID, inputID: id)]
        case .claudeCompose:
            // The key only opens the sheet on the remote; the text comes in `claude.compose`.
            return []
        default:
            return [send(.error(ErrorBody(code: .actionFailed)), re: id)]
        }
    }

    // MARK: Typed text to Claude (protocol.md 7.8, security.md 5.16 "Typed text")

    /// This connection may send typed text: everything `canReplyToClaude` needs, the remote
    /// declared `claudeCompose.v1`, and the device is marked "Can Type to Claude" on the Mac.
    public var canTypeToClaude: Bool {
        guard canReplyToClaude, remoteCapabilities.contains(ClaudeCompose.capability),
              let id = deviceID else { return false }
        return core.registry.device(id: id)?.claudeCompose == true
    }

    /// `claude.compose`: every check of a fixed reply, then the text rule on the typed text.
    /// Refusals answer `claude.composeResult` with a reason; the text is never logged or kept.
    private func claudeCompose(_ body: ClaudeComposeBody, id: Int?, now: Double) -> [HostOutput] {
        func fail(_ reason: ClaudeComposeFailure) -> [HostOutput] { composeResult(.failed(reason), re: id) }
        // From a key: that key must be an enabled `claude.compose` key that may run here. From a
        // session's detail (no key): `claudeSession.v1` and the same device and Mac switches.
        var control: ControlConfig?
        if let controlID = body.controlID {
            guard let c = core.config.control(id: controlID), c.kind == .key, c.action == .claudeCompose,
                  c.enabled, canTypeToClaude else { return fail(.notAllowed) }
            control = c
        } else {
            guard canTypeFromSession else { return fail(.notAllowed) }
        }
        guard let target = core.claudeChannels.target,
              control.map({ core.isRunnable($0, overVPN: overVPN) }) ?? true else {
            return fail(.noSession)
        }
        // It goes to the target you see (5.16): a changed target sends nothing and shows the new one.
        guard target.id == sentReplyTarget else { return fail(.targetChanged) + statesChanged() }
        // From a session's detail it goes only to the session that was picked: another device's
        // select or a target fallback since then sends nothing (protocol.md 7.8 "From a session").
        if control == nil, body.channelID != target.id { return fail(.targetChanged) + statesChanged() }
        guard ClaudeReplyText.isValid(body.text) else { return fail(.invalidText) }
        let confirm = control?.confirmOnMac == true
            || deviceID.flatMap { core.registry.device(id: $0)?.claudeComposeConfirm } == true
        // One message per session per 3 s, shared with fixed replies. With the Mac's confirmation
        // the send is counted at delivery (`allowConfirmedSend`), so approvals cannot burst.
        guard confirm ? core.claudeChannels.canSend(to: target, now: now)
                      : core.claudeChannels.allowSend(to: target, now: now) else { return fail(.rateLimited) }
        lastTouch = now
        return [.claudeCompose(channelID: target.id, text: body.text, controlID: control?.controlID,
                               messageID: id, confirm: confirm)]
    }

    /// This connection may type from a session's detail: it may type to Claude and declared
    /// `claudeSession.v1` (protocol.md 7.8 "From a session"). No key is needed.
    public var canTypeFromSession: Bool {
        canTypeToClaude && remoteCapabilities.contains(ClaudeCompose.sessionCapability)
    }

    /// `claude.select`: the session of a detail becomes the reply target for every device, as a
    /// `claude.target` key does. Only a connected helper that can be a target (5.16); anything
    /// else answers `action_failed` and changes nothing.
    private func claudeSelect(_ body: ClaudeSelectBody, id: Int?) -> [HostOutput] {
        guard canTypeFromSession, core.claudeChannels.select(id: body.channelID) else {
            return [send(.error(ErrorBody(code: .actionFailed)), re: id)]
        }
        return [.claudeTargetChanged]
    }

    /// How this device's prompts are labelled in the chat (protocol.md 7.9).
    public var chatSource: String { deviceKind == "iphone" ? "iPhone" : "iPad" }

    /// This connection may see the chat: it may type to Claude and declared `claudeChat.v1`
    /// (security.md 5.16 "Chat view"). Never over VPN (part of `canTypeToClaude`).
    public var canSeeChat: Bool {
        canTypeToClaude && remoteCapabilities.contains(ClaudeChat.capability)
    }

    /// Sends `claude.chat` when what this connection should see changed: the target's chat, or
    /// an empty one once it may no longer see it. Nothing to a remote without `claudeChat.v1`.
    public func chatChanged() -> [HostOutput] {
        guard isAuthenticated, remoteCapabilities.contains(ClaudeChat.capability) else { return [] }
        var body = ClaudeChatBody.empty
        if canSeeChat, let target = core.claudeChannels.target {
            body = core.claudeChat.body(claudePID: target.claudePID, target: core.claudeChannels.label(target))
        }
        guard body != (sentChat ?? .empty) else { return [] }
        sentChat = body
        return [send(.claudeChat(body))]
    }

    /// The answer to one `claude.compose` (`re` = its id). Nothing on a closed connection.
    public func composeResult(_ result: ClaudeComposeResultBody, re: Int?) -> [HostOutput] {
        guard isAuthenticated else { return [] }
        return [send(.claudeComposeResult(result), re: re)]
    }

    /// DeckHost, at delivery after the Mac's confirmation (fixed reply or typed text): `channelID`
    /// is still the target and the shared 3 s limit allows it now; records the send (5.16).
    public func allowConfirmedSend(channelID: Int, now: Double) -> Bool {
        guard let target = core.claudeChannels.target, target.id == channelID else { return false }
        return core.claudeChannels.allowSend(to: target, now: now)
    }

    /// DeckHost, after the Mac's confirmation: the text may still go only if this connection
    /// may still type and `channelID` is still the target (security.md 5.16, K8).
    public func mayStillSendCompose(controlID: String?, channelID: Int) -> Bool {
        if let controlID {
            guard canTypeToClaude, let control = core.config.control(id: controlID), control.kind == .key,
                  control.action == .claudeCompose, control.enabled else { return false }
        } else {
            guard canTypeFromSession else { return false }
        }
        return core.claudeChannels.target?.id == channelID
    }

    // MARK: Claude Code permission prompts (protocol.md 7.7, security.md 5.5)

    /// This connection may see and answer prompts: authenticated, not over VPN (never in v1),
    /// the remote declared `claudePrompt.v1`, `settings.claudeApprovals` is on, and the device is
    /// marked "may answer Claude permission prompts" on the Mac.
    public var canShowPrompts: Bool {
        guard let id = deviceID, !overVPN, remoteCapabilities.contains(ClaudePermission.capability),
              core.config.settings.claudeApprovals else { return false }
        return core.registry.device(id: id)?.claudeApprovals == true
    }

    /// Sends `prompt.show` if this connection may see prompts and the prompt has time left.
    public func showPrompt(_ prompt: ClaudeOpenPrompt, now: Double) -> [HostOutput] {
        guard canShowPrompts, let body = prompt.showBody(now: now) else { return [] }
        shownPrompts.insert(prompt.promptID)
        // The clock summary counts prompts shown to this device (protocol.md 7.6).
        return [send(.promptShow(body))] + statesChanged()
    }

    /// Sends `prompt.clear` if this connection was shown the prompt. Others get nothing, so a
    /// remote never learns about prompts it was not shown.
    public func clearPrompt(_ promptID: String, reason: PromptClearReason) -> [HostOutput] {
        guard shownPrompts.remove(promptID) != nil, isAuthenticated else { return [] }
        return [send(.promptClear(PromptClearBody(promptID: promptID, reason: reason)))] + statesChanged()
    }

    /// After auth and whenever eligibility may have changed (setting, device switch): an
    /// eligible connection gets every open prompt it has not seen; one that is no longer
    /// eligible gets `prompt.clear` (`cancelled`) for what it was shown and can answer nothing.
    public func syncPrompts(now: Double) -> [HostOutput] {
        guard isAuthenticated else { return [] }
        var out: [HostOutput] = []
        let active = canShowPrompts ? core.claudePrompts.active(now: now) : []
        let keep = Set(active.map(\.promptID))
        for id in shownPrompts.subtracting(keep).sorted() { out += clearPrompt(id, reason: .cancelled) }
        for p in active where !shownPrompts.contains(p.promptID) { out += showPrompt(p, now: now) }
        return out
    }

    /// `prompt.answer` (size, rate and capability were checked in `receive`). Anything but a
    /// valid answer from a connection that was shown this open prompt is ignored silently, so
    /// nothing tells which IDs are open. The answering remote closes its own card.
    private func promptAnswer(_ body: PromptAnswerBody, now: Double) -> [HostOutput] {
        lastTouch = now
        guard let device = deviceID, canShowPrompts,
              ClaudePromptRegistry.isValidPromptID(body.promptID),
              shownPrompts.contains(body.promptID),
              let answer = core.claudePrompts.answer(body.promptID, allow: body.allow, now: now) else { return [] }
        shownPrompts.remove(body.promptID)
        return [.promptAnswered(promptID: body.promptID, answer: answer, deviceID: device)] + statesChanged()
    }

    // MARK: Helpers

    private func send(_ message: Message, id: Int? = nil, re: Int? = nil) -> HostOutput {
        // Encoding our own value types cannot fail; fall back to closing if it ever does.
        guard let data = try? WireCoding.encode(Envelope(id: id, re: re, message)) else { return .close }
        return .send(data)
    }

    /// A full `snapshot` restarts the stream counter at 1 (protocol.md 7.2).
    private func sendSnapshot() -> HostOutput {
        let snapshot = core.snapshot(currentPageID: currentPageID, overVPN: overVPN, view: shownView,
                                     promptsShown: shownPrompts.count)
        sentStates = snapshot.states
        sentReplyTarget = core.claudeChannels.target?.id
        revision = snapshot.revision
        return send(.snapshot(snapshot))
    }

    /// Every way the host ends a connection (heartbeat timeout, device removed, protocol
    /// violation, bad frame) comes here; closing twice does nothing. Keys still held are
    /// released first, like a `cancel`, so a held MIDI note gets its note-off (K7, security.md
    /// 5.13) even when the transport has not dropped yet.
    private func close() -> [HostOutput] {
        if phase == .closed { return [] }
        var out: [HostOutput] = pressed.sorted().map { .releaseAction(controlID: $0) }
        // Held pads end like a held note key (K7): DeckHost sends these as the connection ends (`takeFLPadOutput`).
        core.flPadOutput += heldPads.keys.sorted().flatMap { heldPads[$0].map(core.releaseFLPad) ?? [] }
        heldPads.removeAll()
        if case .pairing(let id) = phase {
            core.rejectPairing(deviceID: id)
            out.append(.pairingAbandoned(deviceID: id))
        }
        if isAuthenticated { core.authenticatedConnections -= 1 }
        phase = .closed
        shownPrompts.removeAll()
        pressed.removeAll()
        spectrumHeld = false
        dragging.removeAll()
        dragBinding.removeAll()
        // A Logic fader still touched from here is let go (K7).
        core.releaseLogicTouches(owner: logicOwner)
        return out + [.close]
    }
}
