import AppKit
import Darwin
import DeckCore
import Foundation
import Network
import os

/// TLS 1.3 + WebSocket listener advertised over Bonjour (protocol.md 2). Every connection is
/// handed to a DeckCore `HostConnection`; this class only moves frames and runs timers.
/// Everything runs on the main queue, so `HostCore` is never touched concurrently.
final class HostServer {
    enum Event {
        case pairingPending(PendingPairing)
        case pairingAbandoned(deviceID: String)
        case devicesChanged
        case listening(Bool)
        /// The pairing window expired or was closed.
        case pairingClosed
        /// macOS permissions changed (security.md 10).
        case permissionsChanged
        /// The listener's port or VPN reachability changed (menu text).
        case remoteAccessChanged
        /// Open apps or connected displays changed (menu "Displays").
        case desktopChanged
        /// The local OTLP receiver could not start (menu text).
        case tokenReceiverChanged
        /// OBS connected, closed or refused the password (security.md 5.12).
        case obsChanged
        /// A device finished auth or a connection closed (menu: who is connected).
        case connectionsChanged
        /// The Claude permission socket opened or failed (menu text, security.md 5.5).
        case claudePermissionsChanged
        /// Weather could not be fetched, or works again (menu text, security.md 5.7).
        case weatherChanged
    }

    let core: HostCore
    let identity: HostIdentity
    var onEvent: (Event) -> Void = { _ in }

    private let log = Logger(subsystem: "com.efegunay.deckos.host", category: "server")
    private var listener: NWListener?
    /// The fixed port (protocol.md 2) was taken: listen on a random one, local network only.
    private(set) var fixedPortUnavailable = false
    /// Last VPN address shown in the menu; checked every few seconds (Tailscale may start later).
    private var lastVPNAddress: String?
    private var ticks = 0
    private var connections: [ObjectIdentifier: ConnectionDriver] = [:]
    private var timer: Timer?
    private var frontmostObserver: NSObjectProtocol?
    private let runner = ActionRunner()
    private let mixr = MixrClient()
    /// OBS Studio over obs-websocket on 127.0.0.1 (security.md 5.12).
    private let obs = OBSClient()
    /// MIDI through a virtual source, OSC over UDP to configured addresses (security.md 5.13).
    private let outputs = OutputSender()
    /// Open apps and displays for dynamic pages (protocol.md 7.5).
    private let desktop = DesktopMonitor()
    /// Claude Code usage from the status line bridge, for dashboard tiles (protocol.md 7.6).
    private let claude = ClaudeUsageMonitor()
    /// `claude -p /usage` for the limit tiles without a session (security.md 5.17).
    private let plan = ClaudePlanMonitor()
    /// What this Mac's Claude Code sessions spent, for the off-Mac estimate (security.md 5.17).
    private var localCost = ClaudeLocalCostMeter()
    /// Claude Code token metrics over OTLP on 127.0.0.1 (protocol.md 7.6, security.md 5.3).
    private let tokens = OTLPReceiver()
    /// Bundle IDs whose icon could not be rendered (not installed); not tried again.
    private var iconFailures: Set<String> = []
    /// The Claude Code permission hook's Unix socket (protocol.md 7.7, security.md 5.5).
    private let permissions = ClaudePermissionServer()
    /// Hook connections waiting for an answer, by promptID, with the tool for the log.
    private var claudeWaiting: [String: (client: Int, tool: String)] = [:]
    /// Music or Spotify for the Now Playing card (protocol.md 7.6, security.md 5.6).
    private let nowPlaying = NowPlayingMonitor()
    /// Open-Meteo weather for the weather tile (security.md 5.7).
    private let weather = WeatherMonitor()
    /// CPU, GPU, memory and network for `mac.*` tiles (security.md 5.8).
    private let system = SystemMonitor()
    /// Per-app CPU for the `mac.topApps` tile (security.md 5.8 "Exception, `mac.topApps`").
    private let topApps = TopAppsMonitor()
    /// Next events for the calendar tile (security.md 5.9).
    private let calendar = CalendarMonitor()
    /// Codex usage limits from `codex app-server` (security.md 5.15).
    private let codex = CodexUsageMonitor()
    /// Antigravity quota limits from `agy usage --json` (security.md 5.21).
    private let antigravity = AntigravityUsageMonitor()
    /// Claude Code channel helpers for fixed replies from the iPad (security.md 5.16).
    private let channels = ClaudeChannelServer()
    /// Zoom, Teams and Meet calls for the meeting page (security.md 5.20).
    private let meetings = MeetingMonitor()
    /// Key symbols this macOS could not draw; not tried again.
    private var symbolFailures: Set<KeySymbol> = []

    init(core: HostCore, identity: HostIdentity) {
        self.core = core
        self.identity = identity
        core.supportedActions = ActionRunner.supported
        core.grantedPermissions = Permissions.granted()
        runner.mixr = mixr
        runner.obs = obs
        runner.onMediaCommand = { [weak self] in self?.nowPlaying.refreshSoon() }
        runner.beforeQuit = { [weak self] bundleID, quit in
            guard let self else { return quit() }
            self.nowPlaying.quit(bundleID: bundleID, then: quit)
        }
        core.flPluginKnobs = Self.loadFLPluginKnobs()
        runner.output = { [weak self] controlID, event in
            guard let self else { return false }
            let messages = self.core.outputMessages(controlID: controlID, event: event)
            let ok = self.outputs.send(messages)
            if !messages.isEmpty { self.broadcastStates() }
            return ok
        }
        runner.sendMessages = { [weak self] messages in
            guard let self else { return false }
            let ok = self.outputs.send(messages)
            self.saveFLPluginKnobs()
            self.broadcastFLStudio()
            self.broadcastAbleton()
            self.broadcastLogic()
            return ok
        }
        runner.meeting = { [weak self] key, completion in
            guard let self else { return completion(false) }
            self.meetings.press(key, fallback: { [weak self] shortcut, done in
                guard let self else { return done() }
                self.runner.sendMeetingShortcut(shortcut, done: done)
            }, completion: completion)
        }
        runner.releaseOutput = { [weak self] controlID in
            guard let self else { return }
            // Another iPad still holds the same key: its note keeps sounding until its own
            // up, cancel or close (K7).
            if self.connections.values.contains(where: { $0.session?.isPressing(controlID) == true }) {
                return
            }
            let messages = self.core.releaseOutput(controlID: controlID)
            guard !messages.isEmpty else { return }
            _ = self.outputs.send(messages)
            self.broadcastStates()
        }
    }

    static var now: Double { ProcessInfo.processInfo.systemUptime }

    func start() {
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        // Common modes: keeps ticking while a menu is open.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        updateListening()
        // The frontmost app, for `app.front` page rules; the tick applies them (AutoPages.swift).
        core.frontmostBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        frontmostObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let self else { return }
            let page = self.core.appTabPageID
            self.core.frontmostBundleID = app?.bundleIdentifier
            // The App tab (protocol.md 7.3).
            if self.core.appTabPageID != page { self.broadcastStates() }
        }
        // Mixr state drives Mixr controls; remotes get a `state.patch` (protocol.md 9.3).
        mixr.onChange = { [weak self] in
            guard let self else { return }
            self.core.mixr = self.mixr.state
            self.updateMixrInstalled()
            self.loadIcons()
            self.broadcastStates()
        }
        mixr.onSpectrum = { [weak self] app, levels in
            guard let self, self.core.receiveFLSpectrum(appID: app, levels: levels, now: Self.now) else { return }
            self.scheduleFLStudioBroadcast()
        }
        updateMixrInstalled()
        mixr.start()
        // DAWs list the "deckOS" source before the first key is pressed (security.md 5.13).
        outputs.onReceive = { [weak self] words in
            guard let self else { return }
            // Both readers see every message: each takes only its own SysEx header or channels.
            let fl = self.core.receiveFLStudio(words, now: Self.now)
            let live = self.core.receiveAbleton(words, now: Self.now)
            // A plug-in shown again gets the knobs the user put on it (FLStudioPlugin.swift).
            let plugin = self.core.takeFLPluginMessages()
            if !plugin.isEmpty { _ = self.outputs.send(plugin) }
            // Live just started answering: it reports the clips deckOS shows, not its first ones.
            if self.core.takeAbletonWindowRequest() { _ = self.outputs.send(self.core.abletonWindowMessages()) }
            guard fl || live else { return }
            self.scheduleFLStudioBroadcast()
        }
        // Logic's Mackie Control: handshake answers go straight back; the page updates like FL Studio's.
        outputs.onLogicReceive = { [weak self] words in
            guard let self else { return }
            let (changed, replies) = self.core.receiveLogic(words, now: Self.now)
            if !replies.isEmpty { _ = self.outputs.send(replies) }
            if self.core.logic.connected { self.startLogicMeters() }
            guard changed, !self.logicPending else { return }
            self.logicPending = true
            let wait = max(0.008, self.logicSentAt + 0.045 - Self.now)
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                guard let self else { return }
                self.logicPending = false
                self.logicSentAt = Self.now
                self.broadcastLogic()
            }
        }
        openMIDI(core.config)
        // A call in Zoom, Teams or Meet drives the meeting page and the App tab (security.md 5.20).
        meetings.onChange = { [weak self] call in
            guard let self else { return }
            self.core.meeting = call
            self.loadIcons()
            self.broadcastStates()
        }
        meetings.setEnabled(core.config.hasMeetingPage)
        // OBS state drives `obs.*` keys: `active`, badge (security.md 5.12).
        obs.onChange = { [weak self] in
            guard let self else { return }
            self.core.obs = self.obs.state
            self.onEvent(.obsChanged)
            self.broadcastStates()
        }
        obs.configure(actions: core.config.obsActions, port: core.config.settings.effectiveOBSPort)
        // Apps and displays drive the dynamic pages; remotes get a `state.patch` (7.5).
        desktop.onChange = { [weak self] state in
            guard let self else { return }
            self.core.desktop = state
            self.loadIcons()
            self.onEvent(.desktopChanged)
            self.broadcastStates()
        }
        desktop.start()
        // Claude Code usage drives dashboard tiles; remotes get a `state.patch` (7.6).
        claude.onChange = { [weak self] usage in
            guard let self else { return }
            self.core.dashboard.claude = usage
            self.localCost.update(usage.bySession)
            self.refreshDashboardClock()
        }
        // Limits from `claude -p /usage`, and the off-Mac estimate (security.md 5.17).
        core.dashboard.offMac = ClaudeOffMacEstimator(ratios: ClaudeOffMacStore.load())
        plan.onReport = { [weak self] limits in
            guard let self else { return }
            self.core.dashboard.plan = limits
            if let w = limits.fiveHour {
                self.core.dashboard.offMac.add(fiveHour: w, localTotal: self.localCost.total, at: limits.updatedAt)
                ClaudeOffMacStore.save(self.core.dashboard.offMac.ratios)
            }
            self.refreshDashboardClock()
        }
        plan.enabled = Self.hasClaudeLimitTile(core.config)
        calendar.onDisable = { [weak self] in
            guard let self else { return }
            self.core.dashboard.calendarEvents = nil
            self.core.dashboard.calendarAllowed = true
            self.broadcastStates()
        }
        claude.start()
        tokens.onSessionsChange = { [weak self] list in
            guard let self else { return }
            self.core.dashboard.sessions = list
            self.core.dashboard.now = Date().timeIntervalSince1970
            self.broadcastStates()
        }
        tokens.onChange = { [weak self] rate in
            guard let self else { return }
            self.core.dashboard.tokens = rate
            self.broadcastStates()
        }
        // Codex sessions and tokens from Codex hooks (security.md 5.15).
        tokens.onCodexChange = { [weak self] snapshot in
            guard let self else { return }
            self.core.dashboard.codexActivity = snapshot
            self.refreshDashboardClock()
        }
        // Antigravity sessions and tokens from Antigravity hooks (security.md 5.21).
        tokens.onAntigravityChange = { [weak self] snapshot in
            guard let self else { return }
            self.core.dashboard.antigravityActivity = snapshot
            self.refreshDashboardClock()
        }
        tokens.onFailureChange = { [weak self] in self?.onEvent(.tokenReceiverChanged) }
        // Values pushed by local scripts (security.md 5.11).
        tokens.onPush = { [weak self] name, value in self?.pushed(name, value) ?? 404 }
        configurePush(core.config)
        tokens.start()
        // Claude Code permission prompts on the iPad (security.md 5.5).
        permissions.onRequest = { [weak self] client, request in self?.claudeRequest(client, request) }
        permissions.onClosed = { [weak self] client in self?.claudeClientClosed(client) }
        permissions.onFailureChange = { [weak self] in self?.onEvent(.claudePermissionsChanged) }
        // The chat view: prompts and end-of-turn answers (security.md 5.16 "Chat view").
        permissions.onChat = { [weak self] pid, body in self?.claudeChatEvent(pid, body) }
        permissions.start()
        // Fixed replies into Claude Code sessions (security.md 5.16): the target is chosen here,
        // only among helpers DeckHost verified; every key shows it.
        channels.onConnect = { [weak self] id, pid, cwd in
            guard let self,
                  self.core.claudeChannels.add(ClaudeChannel(id: id, claudePID: pid, cwd: cwd)) else { return false }
            // Session rows offer "Write" only for helpers that can be a target (protocol.md 7.8).
            // A `SessionStart` that came before this helper connected is matched now.
            self.applyEarlyStarts()
            self.core.refreshSessionChannels()
            self.broadcastStates()
            self.onEvent(.claudePermissionsChanged)
            return true
        }
        channels.onDisconnect = { [weak self] id in
            guard let self else { return }
            let pid = self.core.claudeChannels.channels.first { $0.id == id }?.claudePID
            self.core.claudeChannels.remove(id: id)
            // The chat lives as long as a helper of that Claude Code process (memory only).
            if let pid, !self.core.claudeChannels.channels.contains(where: { $0.claudePID == pid }) {
                self.core.claudeChat.remove(claudePID: pid)
            }
            self.core.refreshSessionChannels()
            self.broadcastStates()
            self.onEvent(.claudePermissionsChanged)
        }
        channels.onFailureChange = { [weak self] in self?.onEvent(.claudePermissionsChanged) }
        channels.start()
        // What Music or Spotify plays drives the Now Playing card (security.md 5.6).
        nowPlaying.onSample = { [weak self] app, sample in self?.nowPlayingRead(app, sample) }
        nowPlaying.enabled = Self.hasNowPlayingTile(core.config)
        nowPlaying.start()
        weather.onChange = { [weak self] card in  // nil clears a stale card (security.md 5.7)
            guard let self else { return }
            self.core.dashboard.weather = card
            self.broadcastStates()
        }
        weather.onFailureChange = { [weak self] in self?.onEvent(.weatherChanged) }
        weather.start()
        configureWeather(core.config)
        system.onSample = { [weak self] stats in
            guard let self else { return }
            self.core.dashboard.system = stats
            self.broadcastStates()
        }
        system.enabled = Self.hasSystemTile(core.config)
        system.start()
        topApps.onSample = { [weak self] apps in
            guard let self else { return }
            self.core.dashboard.topApps = apps
            // Bars show the apps' own icons (protocol.md 7.4): render the new ones first.
            self.loadIcons()
            self.broadcastStates()
        }
        topApps.enabled = Self.hasTopAppsTile(core.config)
        topApps.start()
        calendar.onChange = { [weak self] events in
            guard let self else { return }
            self.core.dashboard.calendarAllowed = events != nil
            self.core.dashboard.calendarEvents = events
            self.refreshDashboardClock()
        }
        calendar.start()
        calendar.enabled = Self.hasCalendarTile(core.config)
        codex.onChange = { [weak self] status in
            guard let self else { return }
            self.core.dashboard.codex = status
            self.refreshDashboardClock()
        }
        codex.enabled = Self.hasCodexTile(core.config)
        antigravity.onChange = { [weak self] status in
            guard let self else { return }
            self.core.dashboard.antigravity = status
            self.refreshDashboardClock()
        }
        antigravity.enabled = Self.hasAntigravityLimitTile(core.config)
        loadIcons()
    }

    static func hasClaudeLimitTile(_ config: HostConfig) -> Bool {
        let tiles: Set<DashboardSource> = [.claudeFiveHour, .claudeSevenDay, .claudeOffMac,
                                              .claudeRings]
        return config.pages.contains { $0.controls.contains { $0.show.map(tiles.contains) == true } }
    }

    static func hasCodexTile(_ config: HostConfig) -> Bool {
        // Tiles that read the app-server's limits; the hook tiles need no process (5.15).
        let codexTiles: Set<DashboardSource> = [.codexFiveHour, .codexSevenDay, .codexRings]
        return config.pages.contains { $0.controls.contains { $0.show.map(codexTiles.contains) == true } }
    }

    static func hasAntigravityLimitTile(_ config: HostConfig) -> Bool {
        config.pages.contains { $0.controls.contains { $0.show == .antigravityRings } }
    }

    static func hasCalendarTile(_ config: HostConfig) -> Bool {
        config.pages.contains { $0.controls.contains { $0.show == .calendarNext } }
    }

    static func hasSystemTile(_ config: HostConfig) -> Bool {
        config.pages.contains { $0.controls.contains { $0.show?.isSystemStat == true } }
    }

    static func hasTopAppsTile(_ config: HostConfig) -> Bool {
        config.pages.contains { $0.controls.contains { $0.show == .macTopApps } }
    }

    // MARK: Pushed values (security.md 5.11)

    private var pushTimer: Timer?

    /// Configured names, and the token once a `push` tile exists (first use writes `push-auth`).
    private func configurePush(_ config: HostConfig) {
        tokens.pushNames = config.pushNames
        if !config.pushNames.isEmpty, tokens.pushToken == nil { tokens.pushToken = HostStore.pushToken() }
        prunePushed()
    }

    /// The curl example for the menu; writes the token file if it does not exist yet.
    func pushExample(renew: Bool = false) -> String? {
        guard let token = HostStore.pushToken(renew: renew) else { return nil }
        tokens.pushToken = token
        let name = core.config.pushNames.sorted().first ?? "example"
        return """
            curl -s -X POST http://127.0.0.1:\(OTLPReceiver.port)\(PushEndpoint.pathPrefix)\(name) \\
              -H @"$HOME/Library/Application Support/deckOS/push-auth" \\
              -H 'Content-Type: application/json' \\
              -d '{"text":"Passed","detail":"main","value":1,"tint":"green","ttl":3600}'
            """
    }

    private func pushed(_ name: String, _ value: PushValue) -> Int {
        let now = Date().timeIntervalSince1970
        let status = core.dashboard.pushed.apply(value, name: name, now: now)
        guard status == 200 else { return status }
        core.dashboard.pushNow = now
        schedulePushExpiry()
        broadcastStates()
        return status
    }

    /// Drops expired values and names no tile shows; refreshes tiles if any went.
    private func prunePushed() {
        let now = Date().timeIntervalSince1970
        core.dashboard.pushNow = now
        if core.dashboard.pushed.prune(now: now, keep: core.config.pushNames) { broadcastStates() }
        schedulePushExpiry()
    }

    private func schedulePushExpiry() {
        pushTimer?.invalidate()
        pushTimer = nil
        guard let next = core.dashboard.pushed.nextExpiry else { return }
        let t = Timer(timeInterval: max(0.5, next - Date().timeIntervalSince1970 + 0.1), repeats: false) {
            [weak self] _ in self?.prunePushed()
        }
        RunLoop.main.add(t, forMode: .common)
        pushTimer = t
    }

    private func configureWeather(_ config: HostConfig) {
        let tile = config.pages.contains { $0.controls.contains { $0.show == .weather } }
        weather.configure(enabled: tile, city: config.settings.weatherCity)
    }

    /// Why the weather tile has no data, for the panel (security.md 5.7).
    var weatherFailure: String? { weather.failure }

    static func hasNowPlayingTile(_ config: HostConfig) -> Bool {
        config.pages.contains { $0.controls.contains { $0.show == .mediaNowPlaying } }
    }

    /// One reading of Music or Spotify: update the card, fetch its cover once per track.
    private func nowPlayingRead(_ app: PlaybackApp, _ sample: NowPlayingSample?) {
        // Wall clock: the iPad moves the progress on from `positionAt` (protocol.md 7.6).
        let now = Date().timeIntervalSince1970
        let changed = sample.map { core.dashboard.nowPlaying.update($0, now: now) }
            ?? core.dashboard.nowPlaying.unreadable(app, now: now)
        nowPlaying.playing = core.dashboard.nowPlaying.shown?.playing == true
        if let need = core.dashboard.nowPlaying.needsArtwork {
            core.dashboard.nowPlaying.artworkRequested(key: need.key)
            nowPlaying.fetchArtwork(need.app, key: need.key) { [weak self] png in
                guard let self, let png, let hash = self.core.icons.setArtwork(png: png),
                      self.core.dashboard.nowPlaying.setArtwork(hash: hash, key: need.key) else { return }
                self.broadcastStates()
            }
        }
        if changed { broadcastStates() }
    }

    /// Renders icons for apps that controls may show and that have none yet (protocol.md 7.4).
    /// The caller sends the state change; new `iconHash` values go out with it.
    private func loadIcons() {
        for bundleID in core.appsMissingIcons.subtracting(iconFailures).sorted() {
            if let png = AppIcons.png(bundleID: bundleID),
               core.icons.setAppIcon(bundleID: bundleID, png: png) { continue }
            iconFailures.insert(bundleID)
        }
        // Key symbols are a fixed set: rendered once (protocol.md 7.4).
        let missing = KeySymbols.all.filter { !core.icons.hasSymbolIcon($0) && !symbolFailures.contains($0) }
        for symbol in missing {
            if let png = AppIcons.png(symbol: symbol), core.icons.setSymbolIcon(symbol, png: png) { continue }
            symbolFailures.insert(symbol)
        }
    }

    /// OBS status for the menu (security.md 5.12); nil while no key uses OBS.
    var obsStatus: String? {
        guard !core.config.obsActions.isEmpty else { return nil }
        switch obs.state.connection {
        case .closed: return "OBS is closed or its WebSocket server is off (Tools → WebSocket Server Settings)"
        case .badPassword: return "Wrong password, or none entered"
        case .connected:
            return obs.authenticationOff
                ? "Connected. Warning: the OBS password is off; turning it on is recommended" : "Connected"
        }
    }

    /// The menu stored a new OBS password: connect again.
    func obsPasswordChanged() { obs.passwordChanged() }

    /// Why the Claude Code token receiver is not running, for the menu.
    var tokenReceiverFailure: String? { tokens.failure }

    /// Why Claude permission prompts cannot reach the iPad (socket not open), for the menu.
    var claudePermissionFailure: String? { permissions.failure }
    var claudeChannelFailure: String? { channels.failure }
    /// Claude Code sessions with a verified channel helper, for the menu.
    var claudeChannelCount: Int { core.claudeChannels.candidates.count }

    /// Devices with an authenticated connection now, for the menu.
    var connectedDeviceIDs: Set<String> {
        Set(connections.values.compactMap { $0.session?.deviceID })
    }

    /// Connected displays, for the menu (names to use in `app.open` `display`).
    var displays: [DisplayInfo] { core.desktop.displays }

    /// "Reload configuration" on the Mac. The caller has validated `config`. Connected remotes
    /// get a new snapshot; pressed keys whose action changed are cancelled (protocol.md 6.4).
    func replaceConfig(_ config: HostConfig) {
        let previous = core.config
        core.replaceConfig(config)
        // Reload looks again: Mixr may have been installed or removed since.
        core.mixrInstalled = Self.mixrIsInstalled(connected: mixr.state.connected)
        nowPlaying.enabled = Self.hasNowPlayingTile(config)
        configureWeather(config)
        configurePush(config)
        obs.configure(actions: config.obsActions, port: config.settings.effectiveOBSPort)
        // Notes of removed controls end; UDP flows to addresses no longer used close.
        _ = outputs.send(core.pruneOutputs())
        outputs.keepOSC(targets: Self.oscTargets(config))
        openMIDI(config)
        meetings.setEnabled(config.hasMeetingPage)
        system.enabled = Self.hasSystemTile(config)
        topApps.enabled = Self.hasTopAppsTile(config)
        calendar.enabled = Self.hasCalendarTile(config)
        codex.enabled = Self.hasCodexTile(config)
        antigravity.enabled = Self.hasAntigravityLimitTile(config)
        plan.enabled = Self.hasClaudeLimitTile(config)
        loadIcons()
        broadcastChange(previous: previous)
        updateTalk()
        if previous.settings.allowVPN != config.settings.allowVPN { remoteAccessSettingChanged() }
        // `claudeApprovals` turned off: open prompts get `none` and every card closes
        // (`cancelled`, security.md 5.5). Turned on: nothing is open yet.
        if !config.settings.claudeApprovals {
            for p in core.cancelAllClaudePrompts() {
                finishClaudePrompt(p.promptID, .noDecision, result: "cancelled")
            }
        }
        syncClaudePrompts()
    }

    /// Mixr's bundle ID (the mixr repo's Xcode project).
    static let mixrBundleID = "dev.efegunay.Mixr"

    /// Mixr is on this Mac: it answers, or Launch Services knows the app.
    static func mixrIsInstalled(connected: Bool) -> Bool {
        connected || NSWorkspace.shared.urlForApplication(withBundleIdentifier: mixrBundleID) != nil
    }

    /// Without Mixr the audio page and Mixr controls are left out of the layout (HostCore
    /// `mixrInstalled`). Checked at start, on Reload and whenever Mixr's state changes, so a
    /// Mixr opened for the first time brings the page back.
    private func updateMixrInstalled() {
        let installed = Self.mixrIsInstalled(connected: mixr.state.connected)
        guard installed != core.mixrInstalled else { return }
        core.mixrInstalled = installed
        broadcastChange(previous: core.config)
    }

    /// The MIDI ports the config needs (security.md 5.13).
    private func openMIDI(_ config: HostConfig) {
        if config.usesMIDI { outputs.openMIDI() }
        if config.hasFLStudioPage || config.hasAbletonPage { outputs.openFeedback() } else { outputs.closeFeedback() }
        if config.hasLogicPage {
            outputs.openLogic()
        } else {
            // A drag in progress lets go of Logic's fader while the source is still there (security.md K7).
            _ = outputs.send(core.releaseLogicTouches())
            outputs.closeLogic()
        }
    }

    /// `host|port` of every `osc.send` key in the config.
    static func oscTargets(_ config: HostConfig) -> Set<String> {
        Set(config.pages.flatMap(\.controls).compactMap { control in
            guard case .osc(let o)? = control.action else { return nil }
            return "\(o.host)|\(o.port)"
        })
    }

    // MARK: Remote access (security.md 9)

    /// The Mac's Tailscale address for the pairing QR (`a`) and the menu, while "Allow access
    /// over VPN" is on.
    var vpnAddress: String? {
        // Without the fixed port the iPad could not reach the Mac at this address anyway.
        guard core.config.settings.allowVPN, !fixedPortUnavailable else { return nil }
        return NetworkInterfaces.current().tailscaleAddresses.first?.description
    }

    /// "Allow access over VPN" changed: the listener is rebuilt with the matching interface
    /// types, and when it is turned off, connections that came in over VPN are dropped.
    private func remoteAccessSettingChanged() {
        if !core.config.settings.allowVPN {
            for driver in Array(connections.values) where driver.overVPN {
                driver.logClose("VPN access turned off")
                driver.cancel()
            }
        }
        restartListener()
        onEvent(.remoteAccessChanged)
    }

    private func restartListener() {
        listener?.stateUpdateHandler = nil
        listener?.cancel()
        listener = nil
        fixedPortUnavailable = false
        updateListening()
    }

    private func broadcastChange(previous: HostConfig) {
        for driver in Array(connections.values) {
            driver.perform(driver.session?.hostChanged(previous: previous) ?? [])
        }
    }

    // MARK: Claude Code permission prompts (protocol.md 7.7, security.md 5.5)

    /// "May answer Claude permission prompts" for one device, from the menu. Its connections
    /// get open prompts at once, or lose their cards at once.
    func setClaudeApprovals(deviceID: String, _ on: Bool) {
        core.setClaudeApprovals(deviceID: deviceID, on)
        persistDevices()
        syncClaudePrompts()
        // The chat needs this mark too: it appears or goes at once (5.16 "Chat view").
        broadcastChat()
    }

    /// "Can Type to Claude" / "Confirm Typed Text on Mac" for one device (security.md 5.16
    /// "Typed text"). Checked on each `claude.compose`; the chat appears or goes at once.
    func setClaudeCompose(deviceID: String, _ on: Bool) {
        core.setClaudeCompose(deviceID: deviceID, on)
        persistDevices()
        broadcastChat()
    }

    func setClaudeComposeConfirm(deviceID: String, _ on: Bool) {
        core.setClaudeComposeConfirm(deviceID: deviceID, on)
        persistDevices()
    }

    private func syncClaudePrompts() {
        let now = Self.now
        for driver in Array(connections.values) {
            driver.perform(driver.session?.syncPrompts(now: now) ?? [])
        }
    }

    /// A parsed hook request. With the setting off, no eligible iPad connected, or 4 prompts
    /// open, the answer is `none` at once and the terminal asks.
    private func claudeRequest(_ client: Int, _ request: ClaudePermissionRequest) {
        let now = Self.now
        let eligible = connections.values.contains { $0.session?.canShowPrompts == true }
        guard eligible, let prompt = core.openClaudePrompt(request, now: now) else {
            logClaude(tool: request.tool, deviceID: nil, result: "none")
            return permissions.reply(client, .noDecision)
        }
        claudeWaiting[prompt.promptID] = (client, request.tool)
        for driver in Array(connections.values) {
            driver.perform(driver.session?.showPrompt(prompt, now: now) ?? [])
        }
    }

    /// The hook went away (answered in the terminal, turn interrupted): the cards close.
    private func claudeClientClosed(_ client: Int) {
        guard let id = claudeWaiting.first(where: { $0.value.client == client })?.key else { return }
        _ = core.cancelClaudePrompt(id)
        finishClaudePrompt(id, nil, result: "cancelled")
    }

    /// A valid `prompt.answer` from the showing connection (`HostConnection` checked it).
    private func claudeAnswered(_ id: String, _ answer: ClaudeHookAnswer, deviceID: String) {
        finishClaudePrompt(id, answer, result: answer.rawValue, deviceID: deviceID)
    }

    /// Replies to the hook (if it still waits), logs, and clears the prompt on every connection
    /// that was shown it. The answering connection already closed its own card.
    private func finishClaudePrompt(_ id: String, _ answer: ClaudeHookAnswer?, result: String,
                                    deviceID: String? = nil) {
        guard let waiting = claudeWaiting.removeValue(forKey: id) else { return }
        if let answer { permissions.reply(waiting.client, answer) }
        logClaude(tool: waiting.tool, deviceID: deviceID, result: result)
        let reason: PromptClearReason
        switch result {
        case "allow", "deny": reason = .answered
        case "expired": reason = .expired
        default: reason = .cancelled
        }
        for driver in Array(connections.values) {
            driver.perform(driver.session?.clearPrompt(id, reason: reason) ?? [])
        }
    }

    /// Time (the log's own), device name (private), tool and result; never the command, path
    /// or folder (security.md 5.5).
    private func logClaude(tool: String, deviceID: String?, result: String) {
        let name = deviceID.flatMap { core.registry.device(id: $0)?.name } ?? "-"
        log.notice("claude \(tool, privacy: .public) \(result, privacy: .public) by \(name, privacy: .private)")
    }

    // MARK: Mac-side actions

    func openPairing() -> PairingInvite {
        let window = core.openPairing(now: Self.now)
        updateListening()
        let expires = Int(Date().timeIntervalSince1970 + PairingWindow.duration)
        return PairingInvite(hostID: core.hostID, fingerprint: identity.fingerprint, secret: window.secret,
                             expires: expires, hostName: Host.current().localizedName ?? "Mac")
    }

    func cancelPairing() {
        if let id = core.pairing?.pending?.deviceID { resolvePairing(deviceID: id, accepted: false) }
        core.closePairing()
        updateListening()
    }

    /// "Add" or "Reject" on the Mac for a waiting device (security.md 4.2 step 7). Returns true
    /// if the device was stored.
    @discardableResult
    func resolvePairing(deviceID: String, accepted: Bool) -> Bool {
        var ok = accepted
        if accepted {
            if core.confirmPairing(deviceID: deviceID, now: Self.now) != nil {
                persistDevices()
                log.info("paired device \(deviceID, privacy: .public)")
            } else {
                ok = false
            }
        } else {
            core.rejectPairing(deviceID: deviceID)
        }
        for driver in Array(connections.values) {
            driver.perform(driver.session?.pairingResolved(deviceID: deviceID, accepted: ok) ?? [])
        }
        // The secret is one-use (security.md 4.2): a rejected or failed request ends pairing too,
        // so whoever holds the QR cannot simply try again.
        if !ok { core.closePairing() }
        if ok { broadcastStates() }
        updateListening()
        return ok
    }

    /// "Remove" in the device list: forget the key and drop its connections (security.md 4.4).
    func removeDevice(id: String) {
        core.removeDevice(id: id)
        persistDevices()
        for driver in Array(connections.values) {
            driver.perform(driver.session?.deviceRemoved(id) ?? [])
        }
        broadcastStates()
        updateListening()
    }

    /// Paired-device count is shown on `deckos.connection` tiles (protocol.md 7.6).
    private func broadcastStates() {
        for driver in Array(connections.values) {
            driver.perform(driver.session?.statesChanged() ?? [])
        }
    }

    /// New dashboard data: its times are shown relative to the wall clock (protocol.md 7.6).
    private func refreshDashboardClock() {
        core.dashboard.timeZone = .current
        core.dashboard.now = Date().timeIntervalSince1970
        broadcastStates()
    }

    static let flPluginKnobsKey = "flStudioPluginKnobs"

    /// Knobs the user put on FL Studio plug-ins; a stored copy is checked like FL's own reports.
    private static func loadFLPluginKnobs() -> FLPluginKnobs {
        guard let data = UserDefaults.standard.data(forKey: flPluginKnobsKey),
              let stored = try? JSONDecoder().decode(FLPluginKnobs.self, from: data) else { return FLPluginKnobs() }
        return FLPluginKnobs(checking: stored)
    }

    private func saveFLPluginKnobs() {
        guard let knobs = core.takeFLPluginKnobsChange(),
              let data = try? JSONEncoder().encode(knobs) else { return }
        UserDefaults.standard.set(data, forKey: Self.flPluginKnobsKey)
    }

    /// A broadcast of FL Studio's mixer is on its way.
    private var flStudioPending = false
    private var flStudioSentAt: Double = 0

    /// One update of the script is several MIDI messages: they become one patch. Any app on this
    /// Mac can write there, and the spectrum comes 20 times a second too, so the rate is kept here
    /// (protocol.md 7.5: 20 a second).
    private func scheduleFLStudioBroadcast() {
        guard !flStudioPending else { return }
        flStudioPending = true
        let wait = max(0.008, flStudioSentAt + 0.045 - Self.now)
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self else { return }
            self.flStudioPending = false
            self.flStudioSentAt = Self.now
            self.broadcastFLStudio()
            self.broadcastAbleton()
        }
    }

    /// FL Studio's mixer moved (protocol.md 7.5): only to iPads that show it.
    private func broadcastFLStudio() {
        for driver in Array(connections.values) {
            driver.perform(driver.session?.flStudioChanged() ?? [])
        }
    }

    /// Ableton Live's mixer moved, like `broadcastFLStudio`.
    private func broadcastAbleton() {
        for driver in Array(connections.values) {
            driver.perform(driver.session?.abletonChanged() ?? [])
        }
    }

    /// A broadcast of Logic's mixer is on its way.
    private var logicPending = false
    private var logicSentAt: Double = 0
    /// Lowers Logic's meters between its messages, and releases a fader touch left by a lost drag.
    private var logicMeterTimer: Timer?

    /// Logic Pro's mixer moved, like `broadcastFLStudio`.
    private func broadcastLogic() {
        for driver in Array(connections.values) {
            driver.perform(driver.session?.logicChanged() ?? [])
        }
    }

    private func startLogicMeters() {
        guard logicMeterTimer == nil else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self else { return }
            let (changed, messages) = self.core.advanceLogic(now: Self.now)
            if !messages.isEmpty { _ = self.outputs.send(messages) }
            if changed { self.broadcastLogic() }
            if !self.core.logic.connected, !self.core.logic.hasTouches {
                self.logicMeterTimer?.invalidate()
                self.logicMeterTimer = nil
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        logicMeterTimer = timer
    }

    /// Every connection that may see the chat gets the target's new chat (protocol.md 7.9).
    private func broadcastChat() {
        for driver in Array(connections.values) {
            driver.perform(driver.session?.chatChanged() ?? [])
        }
    }

    /// A chat hook event from `run/claude.sock` (security.md 5.16 "Chat view"). It counts only
    /// for a Claude Code process that has a verified channel helper, found by walking the
    /// sender's parent processes; the text is never logged.
    private func claudeChatEvent(_ peerPID: pid_t, _ body: Data) {
        guard let event = ClaudeChatHookEvent.parse(body) else { return }
        var ancestors: [Int32] = []
        var pid = peerPID
        while pid > 1, ancestors.count < ClaudeChat.maxAncestors {
            ancestors.append(pid)
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { break }
            pid = pid_t(info.pbi_ppid)
        }
        guard let owner = ClaudeChatLog.owner(ancestors: ancestors, channels: core.claudeChannels.candidates)
        else {
            // Claude Code may run `SessionStart` before its channel helper connects: keep a few
            // starts for a short while, memory only, and match them when a helper connects.
            if event.kind == .start {
                let now = Self.now
                earlyStarts = Array(earlyStarts.filter { now - $0.time < Self.earlyStartSeconds }.suffix(7))
                earlyStarts.append((ancestors, event, now))
            }
            return
        }
        let changed = core.claudeChat.apply(event, claudePID: owner, now: Self.now)
        // A new session id ties its row to this helper ("Write" in the detail, protocol.md 7.8).
        if core.refreshSessionChannels() { broadcastStates() }
        if changed { broadcastChat() }
    }

    /// `SessionStart` events that came before their helper connected (newest last, at most 8).
    private var earlyStarts: [(ancestors: [Int32], event: ClaudeChatHookEvent, time: Double)] = []
    private static let earlyStartSeconds: Double = 60

    private func applyEarlyStarts() {
        let now = Self.now
        var left: [(ancestors: [Int32], event: ClaudeChatHookEvent, time: Double)] = []
        var changed = false
        // Newest first: a later start of the same process (`/clear`) wins.
        for start in earlyStarts.reversed() where now - start.time < Self.earlyStartSeconds {
            if let owner = ClaudeChatLog.owner(ancestors: start.ancestors, channels: core.claudeChannels.candidates) {
                // Only if nothing newer arrived for that process.
                if core.claudeChat.sessionID(claudePID: owner) == nil {
                    changed = core.claudeChat.apply(start.event, claudePID: owner, now: now) || changed
                }
            } else {
                left.insert(start, at: 0)
            }
        }
        earlyStarts = left
        if changed { broadcastChat() }
    }

    /// A device sent text to a helper's session: shown in the chat with its source.
    private func deviceSentToClaude(channelID: Int, text: String, source: String) {
        guard let pid = core.claudeChannels.channels.first(where: { $0.id == channelID })?.claudePID else { return }
        core.claudeChat.addDevicePrompt(claudePID: pid, text: text, source: source, now: Self.now)
        broadcastChat()
    }

    // MARK: Listener

    /// Listens only while a device is paired or pairing is open (security.md 7).
    private func updateListening() {
        let want = core.shouldListen(now: Self.now)
        if want, listener == nil {
            do {
                try startListener()
            } catch {
                log.error("listener failed: \(error.localizedDescription, privacy: .public)")
            }
        } else if !want, let l = listener {
            l.cancel()
            listener = nil
            for driver in Array(connections.values) { driver.cancel() }
            onEvent(.listening(false))
        }
    }

    private func startListener() throws {
        let tls = NWProtocolTLS.Options()
        let sec = tls.securityProtocolOptions
        sec_protocol_options_set_min_tls_protocol_version(sec, .TLSv13)
        guard let localIdentity = sec_identity_create(identity.identity) else {
            throw NWError.tls(errSecParam)
        }
        sec_protocol_options_set_local_identity(sec, localIdentity)

        let params = NWParameters(tls: tls)
        let ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        ws.maximumMessageSize = Limits.frameBytesAfterAuth
        params.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
        // Defence in depth: no VPN (utun is "other") interfaces unless "Allow access over VPN"
        // is on, never cellular (security.md 7, 9). `accept` also filters by source address.
        // Not a replacement for auth.
        params.prohibitedInterfaceTypes = core.config.settings.allowVPN ? [.cellular] : [.other, .cellular]
        params.includePeerToPeer = false

        // A fixed port so the iPad can reach the Mac over VPN, where Bonjour does not work
        // (protocol.md 2, 10). If it is taken, a random port keeps the local network working.
        let usesFixedPort = !fixedPortUnavailable
        let l = usesFixedPort ? try NWListener(using: params, on: NWEndpoint.Port(rawValue: DeckProtocol.port)!)
                              : try NWListener(using: params)
        l.service = NWListener.Service(name: nil, type: DeckProtocol.bonjourServiceType, domain: nil,
                                       txtRecord: NWTXTRecord(["hid": core.hostID,
                                                               "pv": String(DeckProtocol.version)]))
        l.newConnectionHandler = { [weak self] nw in self?.accept(nw) }
        l.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.onEvent(.listening(true))
            case .failed(let error):
                self.log.error("listener: \(error.localizedDescription, privacy: .public)")
                self.listener?.cancel()
                self.listener = nil
                if usesFixedPort, case .posix(.EADDRINUSE) = error {
                    // Not reported as "not listening": a random port follows at once.
                    self.log.notice("port \(DeckProtocol.port) in use; local network only")
                    self.fixedPortUnavailable = true
                    self.onEvent(.remoteAccessChanged)
                    self.updateListening()
                } else {
                    self.onEvent(.listening(false))
                }
            default:
                break
            }
        }
        listener = l
        l.start(queue: .main)
    }

    private func accept(_ nw: NWConnection) {
        // Source address filter (security.md 7, 9): loopback, link-local and the prefixes of
        // the Mac's physical interfaces; VPN ranges only with "Allow access over VPN". A refused
        // connection is closed before TLS (the connection is not started).
        let endpoint = String(describing: nw.endpoint)
        let verdict = NetworkInterfaces.peerAddress(nw.endpoint).map {
            NetworkInterfaces.filter(allowVPN: core.config.settings.allowVPN).verdict(for: $0)
        } ?? .refused
        guard verdict != .refused else {
            log.notice("refused \(endpoint, privacy: .public): source address not allowed")
            nw.cancel()
            return
        }
        let unauthenticated = connections.values.filter { !($0.session?.isAuthenticated ?? false) }.count
        guard unauthenticated < Limits.unauthenticatedConnections else {
            log.notice("refused \(endpoint, privacy: .public): too many unauthenticated")
            nw.cancel()
            return
        }
        let driver = ConnectionDriver(nw: nw, core: core, runner: runner, log: log, overVPN: verdict == .vpn)
        let key = ObjectIdentifier(driver)
        driver.sendClaudeReply = { [weak self] channelID, text in
            self?.channels.send(text, to: channelID) ?? false
        }
        driver.onSentToClaude = { [weak self] channelID, text, source in
            self?.deviceSentToClaude(channelID: channelID, text: text, source: source)
        }
        driver.onEvent = { [weak self] output in self?.handle(output) }
        driver.onInput = { [weak self] in self?.updateTalk() }
        driver.onClose = { [weak self] in
            self?.connections[key] = nil
            self?.updateTalk()
            self?.onEvent(.connectionsChanged)
        }
        connections[key] = driver
        driver.start()
    }

    private func handle(_ output: HostOutput) {
        switch output {
        case .pairingPending(let p): onEvent(.pairingPending(p))
        case .pairingAbandoned(let id): onEvent(.pairingAbandoned(deviceID: id))
        case .authenticated(let id):
            core.touchDevice(id: id)
            persistDevices()
            onEvent(.connectionsChanged)
        case .promptAnswered(let id, let answer, let deviceID):
            claudeAnswered(id, answer, deviceID: deviceID)
        case .claudeTargetChanged:
            // Every device sees the same target (security.md 5.16).
            broadcastStates()
            onEvent(.claudePermissionsChanged)
        case .send, .close, .runAction, .runInput, .runDynamic, .claudeReply, .claudeCompose,
             .releaseAction:
            break   // handled by the driver
        }
    }

    /// Push-to-talk (protocol.md 9.4, security.md 8): the microphone stays open while any
    /// connection holds a `mixr.input.talk` key. Checked after every received frame, every
    /// close, every config change and every tick, so `up`, `cancel`, a dropped iPad and a
    /// removed key all close it; Mixr also closes it by itself when renewals stop.
    private func updateTalk() {
        let holding = connections.values.contains { $0.session?.holdsTalkKey == true }
        mixr.setTalking(holding)
        updateSpectrum()
    }

    /// FL Studio's spectrum (protocol.md 9.2 `spectrum.*`, security.md 8): Mixr taps FL Studio only
    /// while an iPad holds the EQ page's header and FL Studio plays; checked with push-to-talk.
    private func updateSpectrum() {
        let wanted = connections.values.contains { $0.session?.holdsSpectrumKey == true }
        mixr.setSpectrum(wanted ? core.flStudioMixrAppID : nil)
    }

    private func tick() {
        updateTalk()
        let now = Self.now
        for driver in Array(connections.values) {
            if let session = driver.session {
                driver.perform(session.tick(now: now))
            } else if now - driver.acceptedAt >= Limits.authTimeoutSeconds {
                // TCP or TLS never finished: the 10 s pre-auth limit counts from connect (K6).
                driver.logClose("handshake timeout")
                driver.cancel()
            }
        }
        // The FL Studio pads' names and colours, only while an iPad shows the page (FLStudioPads.leaseCC).
        if ticks % FLStudioPads.leaseInterval == 0, core.config.hasFLStudioPage,
           connections.values.contains(where: { $0.session?.showsFLStudioPage == true }) {
            _ = outputs.send(FLStudioPads.leaseMessages)
        }
        let studioEnded = core.expireFLStudio(now: now)
        let spectrumEnded = core.expireFLSpectrum(now: now)
        if studioEnded || spectrumEnded { broadcastFLStudio() }
        if core.expireAbleton(now: now) { broadcastAbleton() }
        if core.expireLogic() { broadcastLogic() }
        if core.expirePairing(now: now) {
            onEvent(.pairingClosed)
            updateListening()
        }
        // 60 s passed: `none` to the hook (the terminal asks), cards close (`expired`).
        for p in core.expireClaudePrompts(now: now) {
            finishClaudePrompt(p.promptID, .noDecision, result: "expired")
        }
        ticks += 1
        // Limit and session tiles show times relative to now (protocol.md 7.6): refresh them
        // each minute even when no new Claude Code sample arrived. Unchanged tiles send nothing.
        // The calendar countdown and Codex limits too (security.md 5.9, 5.15).
        if ticks % 60 == 0,
           core.dashboard.claude != nil || core.dashboard.sessions != nil || core.dashboard.calendarEvents != nil
            || core.dashboard.codex != nil || core.dashboard.codexActivity != nil
            || core.dashboard.antigravity != nil || core.dashboard.antigravityActivity != nil {
            core.dashboard.now = Date().timeIntervalSince1970  // wall clock, not uptime `now`
            broadcastStates()
        }
        // The fixed port may free up later (another app quit, or sockets of the previous
        // listener closed after a VPN toggle or relaunch): try it again every 60 s. No address
        // reuse option: it could let the bind share a port another process listens on.
        if ticks % 60 == 0, fixedPortUnavailable, listener != nil {
            restartListener()
            onEvent(.remoteAccessChanged)
        } else if ticks % 60 == 0, listener == nil {
            // A listener that failed (not "port in use") is gone: start it again. Start only:
            // stopping here could cut a pairing that waits for "Add" past the window.
            updateListening()
        }
        if ticks % 5 == 0, core.config.settings.allowVPN {
            let address = vpnAddress
            if address != lastVPNAddress {
                lastVPNAddress = address
                onEvent(.remoteAccessChanged)
            }
        }
        // The user may grant or revoke Accessibility at any time; badges follow (security.md 10).
        let granted = Permissions.granted()
        if granted != core.grantedPermissions {
            core.grantedPermissions = granted
            broadcastChange(previous: core.config)
            onEvent(.permissionsChanged)
        }
    }

    private func persistDevices() {
        do {
            try HostStore.save(core.registry)
        } catch {
            log.error("saving devices failed: \(error.localizedDescription, privacy: .public)")
        }
        onEvent(.devicesChanged)
    }
}

/// One NWConnection and its DeckCore session.
final class ConnectionDriver {
    let nw: NWConnection
    private let core: HostCore
    private let runner: ActionRunner
    private let log: Logger
    private(set) var session: HostConnection?
    let acceptedAt = HostServer.now
    /// Accepted as a VPN address (security.md 9): scripts stay off on this connection.
    let overVPN: Bool
    private var wasAuthenticated = false
    var onEvent: (HostOutput) -> Void = { _ in }
    /// Writes a fixed reply to a channel helper (`ClaudeChannelServer.send`); false = failed.
    var sendClaudeReply: (_ channelID: Int, _ text: String) -> Bool = { _, _ in false }
    /// After a reply or typed text was written to a helper: add it to the chat (5.16 "Chat view").
    var onSentToClaude: (_ channelID: Int, _ text: String, _ source: String) -> Void = { _, _, _ in }
    /// After each received frame was handled (push-to-talk follows the pressed keys).
    var onInput: () -> Void = {}
    var onClose: () -> Void = {}
    private var closed = false

    init(nw: NWConnection, core: HostCore, runner: ActionRunner, log: Logger, overVPN: Bool) {
        self.nw = nw
        self.overVPN = overVPN
        self.core = core
        self.runner = runner
        self.log = log
    }

    private var address: String {
        if case .hostPort(let host, _) = nw.endpoint { return "\(host)" }
        return "\(nw.endpoint)"
    }

    func start() {
        nw.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready: self.ready()
            case .failed, .cancelled: self.finish()
            default: break
            }
        }
        nw.start(queue: .main)
    }

    func cancel() {
        nw.cancel()
        finish()
    }

    private func ready() {
        guard let cb = channelBinding(nw) else {
            log.error("no TLS exporter for \(self.address, privacy: .public)")
            return cancel()
        }
        // The pre-auth deadline counts from accept, not from the end of the TLS handshake (K6).
        session = HostConnection(core: core, channelBinding: cb, address: address, now: acceptedAt,
                                 overVPN: overVPN)
        receive()
    }

    private func receive() {
        nw.receiveMessage { [weak self] content, context, _, error in
            guard let self, !self.closed else { return }
            if error != nil { return self.cancel() }
            let meta = context?.protocolMetadata(definition: NWProtocolWebSocket.definition)
                as? NWProtocolWebSocket.Metadata
            switch meta?.opcode {
            case .text?:
                self.perform(self.session?.receive(content ?? Data(), now: HostServer.now) ?? [])
                self.onInput()
            case .ping?, .pong?:
                break
            case .close?, nil:
                return self.cancel()
            default:
                // Binary frames are not part of the protocol (protocol.md 2).
                return self.cancel()
            }
            if !self.closed { self.receive() }
        }
    }

    func perform(_ outputs: [HostOutput]) {
        for output in outputs {
            switch output {
            case .send(let data):
                logIfRefusal(data)
                send(data)
            case .close:
                logClose(wasAuthenticated ? "closed" : "closed before auth")
                closeAfterPendingSends(nw)
                finish()
            case .runAction(let controlID, let inputID):
                run(controlID: controlID, inputID: inputID)
            case .runInput(let controlID, let event, let inputID):
                runInput(controlID: controlID, event: event, inputID: inputID)
            case .runDynamic(let run, let inputID):
                runner.runDynamic(run) { [weak self] ok in
                    guard let self, !ok else { return }
                    self.log.error("dynamic action failed")
                    self.perform(self.session?.actionFailed(inputID: inputID) ?? [])
                }
            case .claudeReply(let channelID, let text, let controlID, let inputID):
                guard let control = core.config.control(id: controlID), control.confirmOnMac else {
                    sendReply(channelID, text, controlID, inputID)
                    continue
                }
                // "Confirm on Mac" (K8): sent only after "Run"; a changed key or a lost device
                // mark in the meantime sends nothing (protocol.md 6.4, security.md 5.16).
                ConfirmPrompt.ask(title: control.title ?? "Reply to Claude") { [weak self] ok in
                    guard let self, ok, let session = self.session, session.canReplyToClaude,
                          self.core.config.control(id: controlID)?.action == control.action,
                          session.allowConfirmedSend(channelID: channelID, now: HostServer.now) else { return }
                    self.sendReply(channelID, text, controlID, inputID)
                }
            
            case .claudeCompose(let channelID, let text, let controlID, let messageID, let confirm):
                guard confirm else {
                    sendCompose(channelID, text, controlID, messageID)
                    continue
                }
                // "Confirm Typed Text on Mac" (K8, security.md 5.16 "Typed text"): the full text
                // is shown and goes only after "Send". A lost device mark, a changed key or a
                // changed target in the meantime sends nothing.
                let device = session?.deviceID.flatMap { core.registry.device(id: $0)?.name } ?? "A device"
                ConfirmPrompt.ask(title: "Send this to Claude?",
                                  message: "\(device) typed:\n\n\(text)",
                                  confirmTitle: "Send") { [weak self] ok in
                    guard let self, let session = self.session else { return }
                    guard ok else {
                        self.perform(session.composeResult(.failed(.cancelledOnMac), re: messageID))
                        return
                    }
                    guard session.mayStillSendCompose(controlID: controlID, channelID: channelID) else {
                        self.perform(session.composeResult(.failed(.targetChanged), re: messageID)
                                     + session.statesChanged())
                        return
                    }
                    // The shared 3 s limit is counted here, when the text really goes (5.16).
                    guard session.allowConfirmedSend(channelID: channelID, now: HostServer.now) else {
                        self.perform(session.composeResult(.failed(.rateLimited), re: messageID))
                        return
                    }
                    self.sendCompose(channelID, text, controlID, messageID)
                }
            case .releaseAction(let controlID):
                runner.release(controlID: controlID)
            case .pairingPending, .pairingAbandoned, .authenticated, .promptAnswered, .claudeTargetChanged:
                if case .authenticated = output { wasAuthenticated = true }
                onEvent(output)
            }
        }
    }

    /// Only "sent" or "failed" and the controlID are logged, never the text or folder
    /// (security.md 5.16). Success means the helper got it; channels have no ack.
    private func sendReply(_ channelID: Int, _ text: String, _ controlID: String, _ inputID: Int?) {
        if sendClaudeReply(channelID, text) {
            log.notice("claude.reply sent: \(controlID, privacy: .public)")
            onSentToClaude(channelID, text, session?.chatSource ?? "iPad")
        } else {
            log.error("claude.reply failed: \(controlID, privacy: .public)")
            perform(session?.actionFailed(inputID: inputID) ?? [])
        }
    }

    /// Typed text: like `sendReply`, only "sent"/"failed" and the controlID are logged, never the
    /// text (security.md 5.16 "Typed text", section 11). The remote always gets a result.
    private func sendCompose(_ channelID: Int, _ text: String, _ controlID: String?, _ messageID: Int?) {
        let ok = sendClaudeReply(channelID, text)
        // Typed from a session's detail: no key to name.
        let from = controlID ?? "session detail"
        if ok {
            log.notice("claude.compose sent: \(from, privacy: .public)")
            onSentToClaude(channelID, text, session?.chatSource ?? "iPad")
        } else {
            log.error("claude.compose failed: \(from, privacy: .public)")
        }
        perform(session?.composeResult(ok ? .sent : .failed(.notSent), re: messageID) ?? [])
    }

    /// Every host-side close is logged with the source address (security.md 11: limits, refusals).
    func logClose(_ reason: String) {
        log.notice("\(reason, privacy: .public): \(self.address, privacy: .public)")
    }

    private static let errorType = Data(#""type":"error""#.utf8)

    /// Refusals are logged with the source address, never with secrets (security.md 11).
    private func logIfRefusal(_ data: Data) {
        // Most frames are snapshots, patches and icons: no decode for those. `WireCoding.encode`
        // writes compact JSON, so every `error` envelope has these bytes.
        guard data.range(of: Self.errorType) != nil else { return }
        guard case .error(let e)? = try? WireCoding.decode(data).message else { return }
        let logged: [ErrorCode] = [.authFailed, .pairingRejected, .pairingClosed, .busy, .rateLimited,
                                   .versionUnsupported]
        guard logged.contains(e.code) else { return }
        log.notice("refused \(self.address, privacy: .public): \(e.code.rawValue, privacy: .public)")
    }

    private func send(_ data: Data) {
        let meta = NWProtocolWebSocket.Metadata(opcode: .text)
        let context = NWConnection.ContentContext(identifier: "deckos", metadata: [meta])
        nw.send(content: data, contentContext: context, isComplete: true, completion: .idempotent)
    }

    private func run(controlID: String, inputID: Int?) {
        guard let control = core.config.control(id: controlID) else { return }
        let core = self.core
        let overVPN = self.overVPN
        // Checked again after "Run" on the Mac (K8): a new Claude session also needs the device
        // mark still on, as a reply does (security.md 5.16, 5.18).
        let current: (String) -> ControlConfig? = { [weak self] id in
            guard let control = core.config.control(id: id), core.isRunnable(control, overVPN: overVPN) else {
                return nil
            }
            if control.action?.needsClaudeReplyDevice == true, self?.session?.canReplyToClaude != true { return nil }
            return control
        }
        runner.run(control, current: current) { [weak self] ok in
            guard let self, !ok else { return }
            self.log.error("action failed for control \(controlID, privacy: .public)")
            self.perform(self.session?.actionFailed(inputID: inputID) ?? [])
        }
    }

    private func runInput(controlID: String, event: InputEvent, inputID: Int?) {
        guard let control = core.config.control(id: controlID) else { return }
        runner.runInput(control, event: event) { [weak self] ok in
            guard let self, !ok else { return }
            self.log.error("input failed for control \(controlID, privacy: .public)")
            self.perform(self.session?.actionFailed(inputID: inputID) ?? [])
        }
    }

    private func finish() {
        guard !closed else { return }
        closed = true
        if let session {
            if case .pairing(let id) = session.phase { onEvent(.pairingAbandoned(deviceID: id)) }
            // Pressed keys get `cancel` (K7). Actions fire on `down` and a fader's value is
            // applied as it moves; only a held note has something to end.
            // A held MIDI note ends too (security.md 5.13).
            for controlID in session.transportClosed().sorted() { runner.release(controlID: controlID) }
        }
        // A Logic fader this connection still touched is let go (security.md K7).
        let logic = core.takeLogicOutput()
        if !logic.isEmpty { _ = runner.sendMessages?(logic) }
        // FL Studio pads it still held end too (security.md K7, 5.13).
        let pads = core.takeFLPadOutput()
        if !pads.isEmpty { _ = runner.sendMessages?(pads) }
        onClose()
    }
}

/// `cb` = TLS-Exporter("EXPORTER-deckos-v1", no context, 32) (security.md 4.2 step 4).
/// Requires TLS 1.3, which both sides enforce.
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

/// Sends a WebSocket close frame after the frames already queued (e.g. an `error`), then
/// cancels the connection.
func closeAfterPendingSends(_ nw: NWConnection) {
    let meta = NWProtocolWebSocket.Metadata(opcode: .close)
    meta.closeCode = .protocolCode(.normalClosure)
    let context = NWConnection.ContentContext(identifier: "close", metadata: [meta])
    nw.send(content: nil, contentContext: context, isComplete: true,
            completion: .contentProcessed { _ in nw.cancel() })
    // A peer that stops reading must not keep the socket open (the driver is already gone).
    DispatchQueue.main.asyncAfter(deadline: .now() + 5) { nw.cancel() }
}
