import DeckCore
import LocalAuthentication
import SwiftUI
import UIKit

/// iPad remote: pair by QR, then draw the host's grid and send key presses (protocol.md 6-7).
@main
struct DeckRemoteApp: App {
    @State private var controller = RemoteController()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView(controller: controller)
                .onAppear { controller.resume() }
                .onChange(of: scenePhase) { _, phase in
                    // Background or lock closes the connection; foreground reconnects. A short
                    // inactive spell (Control Center, a notification, the app switcher gesture)
                    // keeps it and only hides the card (protocol.md 8, 7.7).
                    switch phase {
                    case .active: controller.resume()
                    case .inactive: controller.inactive()
                    case .background: controller.pause()
                    @unknown default: controller.pause()
                    }
                }
        }
    }
}

@Observable
final class RemoteController {
    var record: PairingRecord? = RemoteKeychain.loadPairing()
    var status = ""
    var pairingCode: String?
    var view: RemoteViewState? {
        didSet {
            // A group tab opens on its page seen last (protocol.md 7.3 "Tabs"); kept on the device.
            if let id = view?.layout.currentPageID, let group = PageTabs.group(of: id),
               tabPages[group.id] != id {
                tabPages[group.id] = id
                UserDefaults.standard.set(tabPages, forKey: Self.tabPagesKey)
            }
        }
    }
    /// For each group tab (AI, Audio, Deck), the page of it seen last on this device.
    private(set) var tabPages: [String: String] = {
        let stored = UserDefaults.standard.dictionary(forKey: RemoteController.tabPagesKey)
        var pages = stored as? [String: String] ?? [:]
        // The AI page kept before the Audio and Deck groups.
        if pages[PageTabs.aiTabID] == nil, let ai = UserDefaults.standard.string(forKey: "deckLastAIPage") {
            pages[PageTabs.aiTabID] = ai
        }
        return pages
    }()
    private static let tabPagesKey = "deckTabPages"
    var connected = false
    var error: String?
    /// Icons by hash for the controls that name one (protocol.md 7.4).
    var icons: [String: UIImage] = [:]
    /// The last page shown that is not a menu: drawn under the app and audio menu sheet
    /// (`MenuSheet`, protocol.md 7.5).
    private(set) var backdropPageID: String?
    /// The last page change went to a later page in the configuration's order (slide direction).
    private(set) var pageForward = true
    /// Claude Code permission prompts from the Mac (protocol.md 7.7). Memory only: never
    /// written to disk, cache or log, no notification; emptied when the app leaves the
    /// foreground or the connection drops (the Mac shows open ones again on reconnect).
    private(set) var prompts = PromptQueue()
    /// The app is inactive (Control Center, app switcher): the card is covered, not dropped, so
    /// it is back at once if the user returns without going to the background (protocol.md 7.7).
    private(set) var promptsCovered = false
    /// Bumped when a key is pressed while the Mac is not connected: the banner shakes and a
    /// different sound plays, so a lost press is never silent (protocol.md 8).
    private(set) var missedPresses = 0

    private var connection: RemoteConnection?
    /// Closes cards whose time ran out while any is shown.
    private var promptTimer: Timer?
    /// Keys held down and faders being dragged (with their last value), so they can be
    /// released when a prompt card covers the deck (protocol.md 7.7, K7, 6.4).
    private var heldKeys: Set<String> = []
    private var draggedFaders: [String: Double] = [:]
    private let iconCache = IconCache()
    /// Hashes not in the disk cache, so view updates (fader drags) do not read the disk again.
    private var notOnDisk: Set<String> = []
    /// Uptime of the last touch sent to the Mac, so a page change that follows it is not
    /// taken for an automatic one (DeckSounds.pageChanged).
    private var lastTouchAt: Double = -.infinity
    /// The first view after a (re)connect starts on the Mac's page for a new connection; that
    /// change is not an automatic page and plays no sound.
    private var awaitingFirstView = true

    #if DEBUG
    /// Showing `DemoDeck`'s sample pages: no connection is made.
    private var demo = false

    init() {
        guard DemoDeck.requested, let body = DemoDeck.snapshot() else { return }
        demo = true
        record = PairingRecord(hostID: "demo", fingerprint: "", hostName: "Efe's MacBook Pro",
                               deviceID: "demo", address: nil)
        view = RemoteViewState(snapshot: body)
        connected = true
    }
    #endif

    func resume() {
        if promptsCovered {
            promptsCovered = false
            prompts.uncovered(now: Self.uptime)
        }
        #if DEBUG
        if demo { return }
        #endif
        guard connection == nil, let record else { return }
        do {
            guard let signer = try RemoteKeychain.deviceSigner(createIfMissing: false) else {
                return forget()
            }
            start(RemoteConnection(target: .paired(record), signer: signer, address: record.address))
        } catch {
            self.error = "Could not read the device key."
        }
    }

    /// Inactive but still on screen: keep the connection, cover the card and let go of anything
    /// held, since no touch can end it now (6.4, K7).
    func inactive() {
        promptsCovered = true
        releaseHeldControls()
    }

    func pause() {
        promptsCovered = false
        connection?.stop()
        connection = nil
        // Prompts are hidden before the app switcher takes its snapshot (protocol.md 7.7).
        // stop() sends no `.disconnected`: a send waiting for its result ends here, and the
        // chat is dropped with the connection (security.md 5.16 "Chat view").
        connectionLost()
    }

    private func connectionLost() {
        connected = false
        clearPrompts()
        composeLost()
        chat = .empty
    }

    /// From the QR scanner or the paste field.
    func pair(uri: String) {
        error = nil
        let invite: PairingInvite
        do {
            invite = try PairingInvite.parse(uri.trimmingCharacters(in: .whitespacesAndNewlines))
        } catch {
            self.error = "This is not a deckOS pairing code."
            return
        }
        // The Mac enforces expiry; this only gives a clearer message (30 s for clock skew).
        guard Double(invite.expires) + 30 > Date().timeIntervalSince1970 else {
            error = "The code has expired. Make a new code on the Mac."
            return
        }
        do {
            guard let signer = try RemoteKeychain.deviceSigner(createIfMissing: true) else { return }
            pause()
            // `a` in the QR: the Mac's VPN address, if VPN access is on there (protocol.md 10).
            let address = PairingInvite.address(in: uri.trimmingCharacters(in: .whitespacesAndNewlines))
            start(RemoteConnection(target: .pair(invite), signer: signer, address: address))
        } catch {
            self.error = "Could not create the device key."
        }
    }

    /// "Remote access" sheet: the Mac's Tailscale IP or MagicDNS name, or empty to clear.
    /// Returns false if the text is not a host name or IP.
    func setRemoteAddress(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty || RemoteHostAddress.isValid(trimmed), var r = record else { return false }
        r.address = trimmed.isEmpty ? nil : trimmed
        do {
            try RemoteKeychain.savePairing(r)
        } catch {
            self.error = "Could not save the address."
            return true
        }
        record = r
        // Reconnect with the new address.
        pause()
        resume()
        return true
    }

    func forget() {
        pause()
        RemoteKeychain.forget()
        record = nil
        view = nil
        backdropPageID = nil
        pairingCode = nil
    }

    /// `velocity`: an FL Studio pad (FLPadView), which also plays without the key click: FL Studio sounds.
    func press(_ controlID: String, _ event: KeyEvent, t: Double? = nil, velocity: Double? = nil, pad: Bool = false) {
        if event == .down {
            // The card blocks the deck: no new presses under it.
            guard prompts.current == nil else { return }
            // A stacked tile's late `down` (t set) is not a new tap: no "not sent" sound for it.
            guard connected else { return t == nil ? missedPress() : () }
            heldKeys.insert(controlID)
            lastTouchAt = Self.uptime
            lastControlAt = Self.uptime
            if !pad { DeckSounds.click() }
        } else {
            // Released or cancelled already (prompt card, stack turned): nothing more to send.
            guard heldKeys.remove(controlID) != nil else { return }
        }
        connection?.press(controlID: controlID, event: event, t: t, velocity: velocity)
    }

    /// Holds or lets go of FL Studio's spectrum (the EQ header, protocol.md 7.5). Not a tap: no
    /// sound, not in `heldKeys`, so page swipes and the prompt card do not wait on it or cancel it.
    func holdSpectrum(_ controlID: String, _ on: Bool) {
        guard connected else { return }
        connection?.press(controlID: controlID, event: on ? .down : .up)
    }

    /// A button inside a Now Playing card (protocol.md 6.1): one `down` with a fixed `part`;
    /// the Mac never records it as held, so no `up` follows.
    func mediaPress(_ controlID: String, _ part: MediaPart, t: Double? = nil) {
        guard prompts.current == nil else { return }
        guard connected else { return t == nil ? missedPress() : () }
        lastTouchAt = Self.uptime
        lastControlAt = Self.uptime
        DeckSounds.click()
        connection?.press(controlID: controlID, event: .down, part: part, t: t)
    }

    /// Nothing is queued while disconnected (K7); say so instead of a click.
    func missedPress() {
        missedPresses += 1
        DeckSounds.notSent()
    }

    // MARK: Smart stacks (protocol.md 7.6 "Stack")

    /// Which tile of each stack is in front. iPad-only: turning sends nothing to the Mac.
    private(set) var stacks = SmartStacks()
    private var stackTimer: Timer?
    /// A finger is on a stacked tile: the deck's own page swipe stays off, the stack decides.
    private var touchingStack = false

    func stackTouch(_ active: Bool) { touchingStack = active }

    /// Vertical swipe: `step` 1 shows the next tile, -1 the previous.
    func turnStack(_ key: SmartStacks.StackKey, _ step: Int) {
        if stacks.turn(key, step, now: Self.uptime) { cancelHiddenStackKeys() }
        scheduleStackTimer()
    }

    /// A press or card button on a stacked tile, sent once the touch is classified, with the
    /// touch's start time.
    func stackPress(_ key: SmartStacks.StackKey, _ controlID: String, _ event: KeyEvent, t: Double) {
        stacks.touched(key, now: Self.uptime)
        press(controlID, event, t: t)
        scheduleStackTimer()
    }

    func stackPart(_ key: SmartStacks.StackKey, _ controlID: String, _ part: MediaPart, t: Double) {
        stacks.touched(key, now: Self.uptime)
        mediaPress(controlID, part, t: t)
        scheduleStackTimer()
    }

    /// A held key that left the screen because its stack turned gets `cancel` (6.4, K7).
    private func cancelHiddenStackKeys() {
        let front = Set(stacks.stacks.values.map(\.front))
        let stacked = Set(stacks.stacks.values.flatMap(\.members))
        for id in heldKeys.sorted() where stacked.contains(id) && !front.contains(id) {
            press(id, .cancel)
        }
    }

    /// Wakes at the next delayed automatic turn (15 s after the last touch on that stack).
    private func scheduleStackTimer() {
        stackTimer?.invalidate()
        stackTimer = nil
        guard let due = stacks.nextDue else { return }
        let t = Timer(timeInterval: max(0.05, due - Self.uptime), repeats: false) { [weak self] _ in
            guard let self else { return }
            if self.stacks.tick(now: Self.uptime) { self.cancelHiddenStackKeys() }
            self.scheduleStackTimer()
        }
        RunLoop.main.add(t, forMode: .common)
        stackTimer = t
    }

    /// Uptime of the last key, card button, fader or rotary event (not page requests).
    private var lastControlAt: Double = -.infinity

    /// A finger is on a key or fader, or just turned a rotary or pressed a card button: a drag
    /// that started there is not a page swipe.
    var isTouchingControl: Bool {
        !heldKeys.isEmpty || !draggedFaders.isEmpty || touchingStack || pageSwipeBlocked
            || Self.uptime - lastControlAt < 0.5
    }

    /// A window or drag surface with its own horizontal gestures is active (`FLDetailView`, `FinalCutView`).
    var pageSwipeBlocked = false {
        didSet {
            if pageSwipeBlocked || oldValue {
                lastControlAt = Self.uptime
            }
        }
    }

    // MARK: Page pin (protocol.md 7.3 "Pinning")

    private static let pinKey = "deckPagePinned"
    /// "Stay on this page": the Mac stops moving this iPad by itself (automatic pages, idle
    /// return). Kept on this iPad and sent again after every connect; swipes and keys still work.
    private(set) var pagePinned = UserDefaults.standard.bool(forKey: RemoteController.pinKey)
    /// The connected Mac understands the pin (older hosts do not; the button is hidden).
    private(set) var pagePinAvailable = false

    func setPagePinned(_ on: Bool) {
        pagePinned = on
        UserDefaults.standard.set(on, forKey: Self.pinKey)
        sendPin()
    }

    private func sendPin() {
        guard connected, pagePinAvailable else { return }
        connection?.requestPage(PageRequestBody(pin: pagePinned))
    }

    /// Swipe or page dot (protocol.md 7.3): only a request; the Mac picks the page and answers
    /// with `page.show`. Not under the permission card.
    func requestPage(_ body: PageRequestBody) {
        guard prompts.current == nil else { return }
        lastTouchAt = Self.uptime
        // A swipe moves by tab (protocol.md 7.3 "Tabs"): while pages share a tab, ask for the
        // neighbouring tab's page by ID instead of the host's next/previous.
        if let direction = body.direction, let view {
            let layout = view.layout
            let tabs = PageTabs.tabs(for: view.tabs)
            if !PageTabs.isOnePagePerTab(tabs) {
                // At the ends, or on a menu page, there is no neighbour: nothing to ask for.
                if let target = PageTabs.neighbour(of: layout.currentPageID, direction: direction,
                                                   in: tabs, remembered: { self.tabPages[$0] }) {
                    connection?.requestPage(PageRequestBody(pageID: target))
                }
                return
            }
        }
        connection?.requestPage(body)
    }

    /// A tab or page dot: the tab's page, a group tab's remembered one (protocol.md 7.3 "Tabs").
    func requestTab(_ tab: PageTab) {
        requestPage(PageRequestBody(pageID: PageTabs.page(for: tab, remembered: tabPages[tab.id])))
    }

    // MARK: Fader and rotary (protocol.md 6.2, 6.3)

    /// At most 30 `change`/`delta` messages per second per control; in between, the latest
    /// fader value or the summed rotary steps wait for the next slot.
    private static let minInterval = 1.0 / Double(Limits.continuousEventsPerSecondPerControl)
    private var lastSent: [String: Double] = [:]
    private var pendingFader: [String: Double] = [:]
    private var pendingDelta: [String: Int] = [:]
    private var flushScheduled: Set<String> = []

    func fader(_ controlID: String, _ phase: FaderPhase, _ value: Double) {
        lastTouchAt = Self.uptime
        lastControlAt = Self.uptime
        if phase == .end {
            // A drag the card already ended was sent its `end`; the host ignores a second one.
            guard draggedFaders.removeValue(forKey: controlID) != nil else { return }
        } else {
            guard prompts.current == nil else { return }
            draggedFaders[controlID] = value
        }
        switch phase {
        case .begin, .end:
            // Always sent; `end` carries the final value (6.2).
            pendingFader[controlID] = nil
            lastSent[controlID] = ProcessInfo.processInfo.systemUptime
            connection?.fader(controlID: controlID, phase: phase, value: value)
        case .change:
            pendingFader[controlID] = value
            throttle(controlID)
        }
    }

    func rotary(_ controlID: String, _ delta: Int) {
        guard delta != 0, prompts.current == nil else { return }
        lastTouchAt = Self.uptime
        lastControlAt = Self.uptime
        pendingDelta[controlID, default: 0] += delta
        throttle(controlID)
    }

    private func throttle(_ controlID: String) {
        let now = ProcessInfo.processInfo.systemUptime
        let wait = (lastSent[controlID] ?? -1) + Self.minInterval - now
        if wait <= 0 { return flushContinuous(controlID) }
        guard flushScheduled.insert(controlID).inserted else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            self?.flushScheduled.remove(controlID)
            self?.flushContinuous(controlID)
        }
    }

    private func flushContinuous(_ controlID: String) {
        var sent = false
        if let value = pendingFader.removeValue(forKey: controlID) {
            connection?.fader(controlID: controlID, phase: .change, value: value)
            sent = true
        }
        if let delta = pendingDelta.removeValue(forKey: controlID), delta != 0 {
            let range = Limits.rotaryDeltaRange
            let clamped = min(range.upperBound, max(range.lowerBound, delta))
            connection?.rotary(controlID: controlID, delta: clamped)
            // Steps over the per-message limit go in the next slot.
            if clamped != delta { pendingDelta[controlID] = delta - clamped; throttleLater(controlID) }
            sent = true
        }
        if sent { lastSent[controlID] = ProcessInfo.processInfo.systemUptime }
    }

    private func throttleLater(_ controlID: String) {
        guard flushScheduled.insert(controlID).inserted else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.minInterval) { [weak self] in
            self?.flushScheduled.remove(controlID)
            self?.flushContinuous(controlID)
        }
    }

    /// Keys name one icon; a Now Playing card its cover and app icon; `mac.topApps` bars their
    /// apps' icons (protocol.md 7.4, 7.6).
    private static func iconHashes(_ state: ControlState) -> [String] {
        [state.iconHash, state.media?.artworkHash, state.media?.appIconHash].compactMap { $0 }
            + (state.bars ?? []).compactMap(\.iconHash)
    }

    /// Takes icons from the cache, and asks the Mac for the rest, current page first. The
    /// session keeps to one open request and skips hashes the Mac did not have (protocol.md 7.4).
    private func fetchIcons() {
        guard let view else { return }
        let current = view.layout.currentPage
        let currentIDs = Set(current?.controls.map(\.controlID) ?? [])
        var first: [String] = [], rest: [String] = []
        // Keep in memory only icons some control names now, so covers do not pile up.
        let named = Set(view.states.values.flatMap { Self.iconHashes($0) })
        if icons.keys.contains(where: { !named.contains($0) }) {
            icons = icons.filter { named.contains($0.key) }
            iconCache.keepInMemory(named)
        }
        for (id, state) in view.states {
            for hash in Self.iconHashes(state) where icons[hash] == nil {
                if !notOnDisk.contains(hash), let image = iconCache.image(hash) {
                    icons[hash] = image
                    continue
                }
                notOnDisk.insert(hash)
                if currentIDs.contains(id) {
                    first.append(hash)
                } else {
                    rest.append(hash)
                }
            }
        }
        let wanted = first.sorted() + rest.sorted()
        if !wanted.isEmpty { connection?.requestIcons(wanted) }
    }

    // MARK: Claude Code permission prompts (protocol.md 7.7)

    private static var uptime: Double { ProcessInfo.processInfo.systemUptime }
    /// A page change this soon after a touch is the user's own (a page key or a menu).
    private static let ownPageChangeWindow = 2.0

    /// "Allow" (only when the card offers it and its 0.5 s delay has passed) or "Deny". The
    /// card closes at once; nothing is sent while disconnected (K7).
    func answerPrompt(allow: Bool) {
        let now = Self.uptime
        guard !promptsCovered, let item = prompts.current else { return }
        if allow { guard prompts.allowEnabled(now: now) else { return } }
        connection?.answerPrompt(promptID: item.body.promptID, allow: allow)
        prompts.remove(item.body.promptID, now: now)
        updatePromptTimer()
    }

    private func showPrompt(_ body: PromptShowBody) {
        let wasEmpty = prompts.current == nil
        let shownBefore = prompts.current?.body.promptID
        guard prompts.show(body, now: Self.uptime) else { return }
        if wasEmpty { releaseHeldControls() }
        // Only a card that just came on screen sounds, not one queued behind it or sent again.
        if prompts.current?.body.promptID != shownBefore { DeckSounds.prompt() }
        updatePromptTimer()
    }

    /// The card opens over the deck: held keys get `cancel` and dragged faders `end`
    /// (protocol.md 7.7, 6.4, K7).
    private func releaseHeldControls() {
        for id in heldKeys.sorted() { connection?.press(controlID: id, event: .cancel) }
        heldKeys.removeAll()
        for (id, value) in draggedFaders.sorted(by: { $0.key < $1.key }) {
            pendingFader[id] = nil
            connection?.fader(controlID: id, phase: .end, value: value)
        }
        draggedFaders.removeAll()
        pendingDelta.removeAll()
    }

    private func clearPrompts() {
        prompts.removeAll()
        updatePromptTimer()
    }

    private func updatePromptTimer() {
        if prompts.current == nil {
            promptTimer?.invalidate()
            promptTimer = nil
        } else if promptTimer == nil {
            let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
                guard let self else { return }
                var queue = self.prompts
                queue.tick(now: Self.uptime)
                if queue != self.prompts { self.prompts = queue }
                if self.prompts.current == nil { self.updatePromptTimer() }
            }
            RunLoop.main.add(t, forMode: .common)
            promptTimer = t
        }
    }

    // MARK: Typed text to Claude (protocol.md 7.8, security.md 5.16 "Typed text")

    enum ComposeStatus: Equatable {
        case editing
        /// Face ID or the passcode is being asked.
        case checking
        /// Sent; waiting for the Mac (it may be waiting for "Send" on the Mac).
        case sending
        case sent(String)
        case failed(String)

        var busy: Bool { self == .checking || self == .sending }
    }

    /// The `claude.compose` key whose sheet is open.
    private(set) var composeControlID: String?
    /// The sheet was opened by "Write" in a session's detail (no key; protocol.md 7.8).
    private(set) var composeFromSession = false
    var composeOpen: Bool { composeControlID != nil || composeFromSession }
    /// The Mac takes "Write" from a session's detail (protocol.md 7.8).
    var supportsSessionCompose: Bool { connected && connection?.supportsSessionCompose == true }
    private(set) var composeStatus = ComposeStatus.editing
    /// Kept while a permission card covers the sheet or the sheet is closed by mistake.
    var composeDraft = ""
    /// The target session's prompts and answers (protocol.md 7.9). Memory only; cleared when
    /// the connection goes (security.md 5.16 "Chat view").
    private(set) var chat = ClaudeChatBody.empty
    private var composeTimer: Timer?
    /// Longer than the Mac's 30 s confirmation (K8).
    static let composeTimeout: TimeInterval = 45

    func openCompose(_ controlID: String) {
        guard prompts.current == nil else { return }
        lastTouchAt = Self.uptime
        DeckSounds.click()
        if composeControlID != controlID, !composeStatus.busy { composeStatus = .editing }
        composeFromSession = false
        composeControlID = controlID
    }

    /// "Write" in a Claude session's detail: asks the Mac to make that session the target (it
    /// checks the helper), then opens the sheet; the chat and the label follow the Mac's answer.
    func openSessionCompose(channelID: Int) {
        guard prompts.current == nil, !composeStatus.busy else { return }
        lastTouchAt = Self.uptime
        DeckSounds.click()
        composeControlID = nil
        composeFromSession = true
        guard connected, connection?.supportsSessionCompose == true else {
            composeStatus = .failed(connected ? "Update deckOS on the Mac to type to Claude."
                                    : "Not connected to the Mac.")
            return
        }
        composeStatus = .editing
        if connection?.selectSession(channelID: channelID) != true {
            composeStatus = .failed("Could not choose this session. Try again.")
        }
    }

    /// The text changed after a result: back to editing (never while a send is in flight).
    func composeEdited() {
        guard !composeStatus.busy, composeStatus != .editing, !composeDraft.isEmpty else { return }
        composeStatus = .editing
    }

    func closeCompose() {
        composeControlID = nil
        composeFromSession = false
        if composeStatus.busy {
            connection?.abandonCompose()
            composeTimer?.invalidate()
            composeStatus = .editing
        }
    }

    /// Asks for Face ID (or the device passcode) before every send: someone holding an
    /// unlocked device cannot type to Claude (security.md 5.16 "Typed text"). Without a
    /// passcode on the device nothing is sent.
    func sendCompose() {
        let text = composeDraft
        guard composeOpen, !composeStatus.busy else { return }
        let controlID = composeControlID
        guard ClaudeReplyText.isValid(text) else {
            composeStatus = .failed("This text cannot be sent: emoji, tabs or invisible characters, "
                                    + "more than 500 characters or 6 lines.")
            return
        }
        guard connected, connection?.supportsCompose == true else {
            composeStatus = .failed(connected ? "Update deckOS on the Mac to type to Claude." : "Not connected to the Mac.")
            return
        }
        composeStatus = .checking
        let context = LAContext()
        context.localizedFallbackTitle = "Use Passcode"
        context.evaluatePolicy(.deviceOwnerAuthentication,
                               localizedReason: "Send the text you typed to Claude on your Mac") { ok, error in
            DispatchQueue.main.async { [weak self] in
                self?.authenticated(ok, error, controlID: controlID, text: text)
            }
        }
    }

    private func authenticated(_ ok: Bool, _ error: Error?, controlID: String?, text: String) {
        guard composeStatus == .checking, composeOpen, composeControlID == controlID else { return }
        guard ok else {
            let noPasscode = (error as? LAError)?.code == .passcodeNotSet
            composeStatus = noPasscode ? .failed("Set a passcode on this device to type to Claude.") : .editing
            return
        }
        // The text may have changed while Face ID was up: send only what was checked.
        guard composeDraft == text, connection?.compose(controlID: controlID, text: text) == true else {
            composeStatus = .failed("Not sent. Try again.")
            return
        }
        composeStatus = .sending
        composeTimer?.invalidate()
        composeTimer = Timer.scheduledTimer(withTimeInterval: Self.composeTimeout, repeats: false) { [weak self] _ in
            guard let self, self.composeStatus == .sending else { return }
            self.connection?.abandonCompose()
            self.composeStatus = .failed("No answer from the Mac. It may not have been sent.")
        }
    }

    private func composeAnswered(_ result: ClaudeComposeResultBody) {
        guard composeStatus == .sending else { return }
        composeTimer?.invalidate()
        if result.ok {
            let target = composeControlID.flatMap { view?.states[$0]?.subtitle } ?? chat.target
            composeStatus = .sent(target.isEmpty ? "Sent" : "Sent \(target)")
            composeDraft = ""
            DeckSounds.click()
            return
        }
        DeckSounds.notSent()
        composeStatus = .failed(Self.describe(result.failure))
    }

    private func composeLost() {
        guard composeStatus.busy else { return }
        composeTimer?.invalidate()
        composeStatus = .failed("Connection lost. It may not have been sent.")
    }

    static func describe(_ failure: ClaudeComposeFailure?) -> String {
        switch failure {
        case .notAllowed?: return "Not allowed. Turn on Can Type to Claude for this device in the Mac's Settings."
        case .noSession?: return "No open Claude session. Start Claude Code with claude-deck."
        case .targetChanged?: return "The target session changed. Check it above and send again."
        case .invalidText?: return "The Mac refused this text (emoji or invisible characters)."
        case .rateLimited?: return "Too fast. Wait 3 seconds and send again."
        case .cancelledOnMac?: return "Cancelled on the Mac."
        case .notSent?, nil: return "Not sent. Try again."
        }
    }

    private func start(_ c: RemoteConnection) {
        connection = c
        awaitingFirstView = true
        c.onEvent = { [weak self] in self?.handle($0) }
        c.start()
    }

    private func handle(_ event: RemoteConnection.Event) {
        switch event {
        case .status(let s):
            status = s
            if s == "Connected" {
                let wasConnected = connected
                connected = true
                pairingCode = nil
                pagePinAvailable = connection?.supportsPagePin ?? false
                // A new connection starts unpinned on the Mac: say it again (7.3 "Pinning").
                if !wasConnected, pagePinned { sendPin() }
            }
            if s == RemoteConnection.actionFailedStatus {
                // A failed action is a passing notice; go back to "connected" after 3 s.
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                    guard let self, self.status == s, self.connected else { return }
                    self.status = "Connected"
                }
            }
        case .pairingCode(let code):
            pairingCode = code
        case .paired(let r):
            do {
                try RemoteKeychain.savePairing(r)
                record = r
            } catch {
                self.error = "Could not save the pairing."
            }
        case .view(let v):
            // A page change with no touch just before it came from the Mac's automatic pages.
            if !awaitingFirstView, let old = view?.layout.currentPageID, old != v.layout.currentPageID,
               Self.uptime - lastTouchAt > Self.ownPageChangeWindow {
                DeckSounds.pageChanged()
            }
            awaitingFirstView = false
            if let page = v.layout.currentPage,
               page.hidden != true {
                // By the tabs' order, not config.json's: grouped pages (Codex last in the file) slide
                // the way the tab bar is drawn and the swipe went (protocol.md 7.3 "Tabs"). App pages
                // come last, also one whose tab just went (7.3 "App tab").
                let pages = v.layout.pages.filter { $0.app != true } + v.layout.pages.filter { $0.app == true }
                if let old = backdropPageID, old != page.pageID,
                   let forward = PageTabs.isForward(from: old, to: page.pageID,
                                                    in: PageTabs.tabs(for: pages)) {
                    pageForward = forward
                }
                backdropPageID = page.pageID
            }
            view = v
            if stacks.update(v, now: Self.uptime) { cancelHiddenStackKeys() }
            scheduleStackTimer()
            fetchIcons()
        case .icon(let hash, let png):
            if let image = iconCache.store(hash, png: png) {
                icons[hash] = image
                notOnDisk.remove(hash)
            }
        case .iconsIdle:
            // Once per batch, not per icon: it lists the whole cache directory.
            iconCache.trim()
            fetchIcons()
        case .promptShow(let body):
            showPrompt(body)
        case .promptClear(let body):
            prompts.remove(body.promptID, now: Self.uptime)
            updatePromptTimer()
        case .composeResult(let body):
            composeAnswered(body)
        case .chat(let body):
            chat = body
        case .selectFailed:
            if composeFromSession, !composeStatus.busy {
                composeStatus = .failed(Self.describe(.notAllowed))
            }
        case .disconnected:
            status = "Can't connect to Mac"
            connectionLost()
        case .failed(let message):
            connectionLost()
            pairingCode = nil
            connection = nil
            error = message
        }
    }
}

struct ContentView: View {
    let controller: RemoteController
    @State private var scanning = false
    /// The camera opened once by itself for an unpaired app (first run); later only by the button.
    @State private var autoScanned = false
    @State private var pasted = ""
    @State private var showingSettings = false
    /// Last touch anywhere on the deck, for the night clock.
    @State private var lastTouch = Date()
    /// Whether the drag that started at `start` may become a page swipe: false when it began on
    /// a key, fader or rotary (that touch already went to the Mac). Keyed by the start point,
    /// so a drag SwiftUI cancelled without `onEnded` cannot leave a stale answer.
    @State private var swipe: (start: CGPoint, allowed: Bool)?
    /// All pages at once, from a long press on the page dots or the iPhone tab bar.
    @State private var showingOverview = false
    /// The page asks for the one-line header to give its content the height (the FL Studio EQ curve).
    @State private var compactHeader = false
    @AppStorage(DeckAppearance.storageKey) private var appearance = DeckAppearance.dark.rawValue
    @Environment(\.verticalSizeClass) private var heightClass
    @Environment(\.horizontalSizeClass) private var widthClass

    /// Side margin: tight on an iPhone and in a narrow iPad window, roomy on a full iPad.
    private var sideMargin: CGFloat { DeckStyle.isPhone || widthClass == .compact ? 12 : 32 }

    /// An iPhone held upright: the page is a scrolling column with its own header.
    private var phonePortrait: Bool { DeckStyle.isPhone && heightClass != .compact }
    /// An iPhone held sideways.
    private var phoneSideways: Bool { DeckStyle.isPhone && heightClass == .compact }

    var body: some View {
        ZStack {
            Wallpaper()
            if let code = controller.pairingCode {
                pairingCodeView(code)
            } else if controller.record != nil {
                VStack(spacing: DeckStyle.isPhone ? 8 : 16) {
                    // The iPhone in portrait has the page title inside its scrolling column, but
                    // keeps this bar (and Settings) while there is no page or no connection.
                    // iPhone sideways: this bar sits in the top inset below instead.
                    if (!phonePortrait || controller.view == nil || !controller.connected) && !phoneSideways {
                        DeckTopBar(controller: controller, large: !DeckStyle.isPhone && !compactHeader,
                                   onSettings: { showingSettings = true }, onOverview: openOverview)
                            // Keep the header (GroupSwitch, More menu) above any overflow from DeckGrid.
                            .zIndex(1)
                    }
                    DeckGrid(controller: controller, onSettings: { showingSettings = true },
                             onOverview: openOverview)
                        // Cells have a fixed size; text grows with Dynamic Type up to a point.
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .onPreferenceChange(CompactPageHeaderKey.self) { compactHeader = $0 }
                }
                // Horizontal swipe asks the Mac for the next/previous page (protocol.md 7.3).
                .contentShape(Rectangle())
                .simultaneousGesture(pageSwipe)
                // iPad: the pages as a tab bar at the top, like iPadOS 18 apps (HIG: Tab bars).
                // A tab only asks the Mac for the page (page.request, protocol.md 7.3). Outside
                // the swipe above, so scrolling a long tab bar never turns the page.
                .safeAreaInset(edge: .top, spacing: 12) {
                    if !DeckStyle.isPhone, let view = controller.view {
                        PageTabBar(tabs: PageTabs.tabs(for: view.tabs), currentPageID: view.layout.currentPageID,
                                   app: AppTabLook(view, icons: controller.icons),
                                   onSelect: { controller.requestTab($0) })
                            .equatable()
                            .padding(.horizontal, sideMargin)
                    } else if phoneSideways {
                        // iPhone sideways: the tab icons sit in the title bar, not under the deck,
                        // so the short rows keep their height (protocol.md 7.3 "Tabs"); outside the
                        // swipe like the iPad's tabs.
                        DeckTopBar(controller: controller, tabs: true,
                                   onSettings: { showingSettings = true }, onOverview: openOverview)
                    }
                }
                // iPhone: an icon-only tab bar under the deck, outside the swipe too, so scrolling
                // a long bar never turns the page.
                .safeAreaInset(edge: .bottom, spacing: 8) {
                    if phonePortrait, let view = controller.view {
                        PhoneTabBar(view: view, app: AppTabLook(view, icons: controller.icons),
                                    onSelect: { controller.requestTab($0) },
                                    onOverview: openOverview)
                            .equatable()
                    }
                }
                .padding(.horizontal, phonePortrait ? 0 : sideMargin)
                .padding(.top, DeckStyle.isPhone ? 0 : 6)
                .padding(.bottom, DeckStyle.isPhone ? 4 : 8)
                if showingOverview {
                    PageOverview(controller: controller) {
                        withAnimation(.easeOut(duration: 0.2)) { showingOverview = false }
                    }
                    .accessibilityAddTraits(.isModal)
                }
                // Over every page, blocking the keys below (protocol.md 7.7).
                PromptOverlay(controller: controller)
                NightClockOverlay(allowed: controller.prompts.current == nil && !showingSettings
                                      && !showingOverview,
                                  lastTouch: $lastTouch)
            } else {
                pairingPrompt.padding(32)
            }
        }
        // Follows the iPad or the choice in Settings (HIG: Dark Mode); the wallpaper changes with it.
        .preferredColorScheme((DeckAppearance(rawValue: appearance) ?? .dark).colorScheme)
        // Any touch counts, without taking it from the key under the finger.
        .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in
            // A few seconds of precision is enough; fewer view updates while a fader moves.
            if Date().timeIntervalSince(lastTouch) > 5 { lastTouch = Date() }
        })
        .onChange(of: controller.connected) { _, connected in
            ScreenAwake.update(connected: connected)
            // A lost connection closes the overview: its pages may be out of date.
            if !connected { showingOverview = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in
            ScreenAwake.update(connected: controller.connected)
        }
        .onAppear { ScreenAwake.update(connected: controller.connected) }
        .alert(controller.error ?? "", isPresented: Binding(
            get: { controller.error != nil }, set: { if !$0 { controller.error = nil } })) {
            Button("OK") { controller.error = nil }
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView(controller: controller) { showingSettings = false }
        }
        .sheet(isPresented: $scanning) {
            QRScannerView { text in
                scanning = false
                controller.pair(uri: text)
            }
            .ignoresSafeArea()
        }
    }

    /// All pages at once (`PageOverview`), from the "…" menu or a long press on the dots.
    private func openOverview() {
        withAnimation(.easeOut(duration: 0.2)) { showingOverview = true }
    }

    /// Left swipe = next page, right swipe = previous, like the Home Screen. Starts off keys and
    /// faders (empty cells, gaps, tiles without an action, the dots) and on `tap` keys whose touch
    /// became a swipe before anything was sent (protocol.md 6.1 "Tap").
    private var pageSwipe: some Gesture {
        DragGesture(minimumDistance: 30)
            .onChanged { value in
                if swipe?.start != value.startLocation {
                    swipe = (value.startLocation, !controller.isTouchingControl)
                } else if controller.isTouchingControl, swipe?.allowed == true {
                    swipe = (value.startLocation, false)
                }
            }
            .onEnded { value in
                defer { swipe = nil }
                guard !controller.isTouchingControl,
                      let swipe, swipe.start == value.startLocation, swipe.allowed else { return }
                let dx = value.translation.width, dy = value.translation.height
                guard abs(dx) > 80, abs(dx) > 2 * abs(dy) else { return }
                controller.requestPage(PageRequestBody(direction: dx < 0 ? .next : .previous))
            }
    }

    private func pairingCodeView(_ code: String) -> some View {
        VStack(spacing: 20) {
            Text("Check this code on the Mac and press Add")
                .font(.title2.weight(.semibold))
                .foregroundStyle(DeckStyle.text)
                .multilineTextAlignment(.center)
            Text("\(String(code.prefix(3))) \(String(code.suffix(3)))")
                .font(.system(size: 64, weight: .bold, design: .monospaced))
                .foregroundStyle(DeckStyle.text)
                .accessibilityLabel(code.map(String.init).joined(separator: " "))
                .padding(.horizontal, 32)
                .padding(.vertical, 16)
                .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous)
                    .fill(DeckStyle.surface))
        }
    }

    private var pairingPrompt: some View {
        // Scrolls only when it does not fit: iPhone in landscape, large text, or the keyboard up.
        ViewThatFits(in: .vertical) {
            pairingContent
            ScrollView { pairingContent.padding(.vertical, 16) }
        }
        // Not paired: go straight to the camera once, so the first run needs no extra tap.
        .onAppear {
            guard !autoScanned, controller.pairingCode == nil,
                  UIImagePickerController.isSourceTypeAvailable(.camera) else { return }
            autoScanned = true
            scanning = true
        }
    }

    private var pairingContent: some View {
        VStack(spacing: 22) {
            Image(systemName: "qrcode.viewfinder")
                .font(.system(size: 64, weight: .light))
                .foregroundStyle(DeckStyle.accent)
                .accessibilityHidden(true)
            Text("""
                Scan the code that deckOS shows on the Mac: in the setup window, or under “Pair Device…” \
                in the deckOS menu.
                """)
                .font(.title3)
                .foregroundStyle(DeckStyle.text)
                .multilineTextAlignment(.center)
            Button {
                scanning = true
            } label: {
                Label("Scan Code", systemImage: "camera")
                    .font(.headline)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            // For the simulator and testing: the same link the QR holds.
            HStack {
                TextField("or paste the deckos:// link", text: $pasted)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button("Pair") { controller.pair(uri: pasted); pasted = "" }
                    .disabled(pasted.isEmpty)
            }
            .frame(maxWidth: 520)
        }
    }
}

/// The page header outside the iPhone's portrait column: on the iPad a large title like a
/// navigation bar's, on an iPhone in landscape one inline line to keep the height for the deck.
/// The Mac with its connection state sits under (or after) the title, the "…" menu on the right.
/// The page name stays the screen's header for VoiceOver.
struct DeckTopBar: View {
    let controller: RemoteController
    /// Large title (iPad); inline otherwise.
    var large = false
    /// iPhone sideways: the page tabs as small icons in this bar (`PhoneTabBar`, compact).
    var tabs = false
    let onSettings: () -> Void
    let onOverview: () -> Void

    var body: some View {
        let layout = controller.view?.layout
        let title = layout?.currentPage?.title ?? ""
        // Serif on the Claude page, monospaced on the Codex page (7.6 "Page themes").
        let design = layout.flatMap { PageTheme(pageID: $0.currentPageID) }?.fontDesign ?? .default
        // On a group tab the switch stands in for the title (protocol.md 7.3 "Tabs").
        let groupTab = layout?.groupTab
        let status = StatusLine(hostName: controller.record?.hostName ?? "Mac", status: controller.status,
                                connected: controller.connected, pinned: controller.pagePinned)
        Group {
            if large {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let groupTab, let layout {
                            GroupSwitch(tab: groupTab, layout: layout) {
                                controller.requestPage(PageRequestBody(pageID: $0))
                            }
                            .frame(maxWidth: groupTab.pageIDs.count > 2 ? 380 : 300)
                            .padding(.bottom, 4)
                        } else if !title.isEmpty {
                            Text(title)
                                .font(.largeTitle.weight(.bold))
                                .fontDesign(design)
                                .foregroundStyle(DeckStyle.text)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .accessibilityAddTraits(.isHeader)
                        }
                        status
                    }
                    Spacer(minLength: 8)
                    DeckMenuButton(controller: controller, onSettings: onSettings, onOverview: onOverview)
                }
            } else {
                HStack(spacing: 10) {
                    if let groupTab, let layout {
                        GroupSwitch(tab: groupTab, layout: layout) {
                            controller.requestPage(PageRequestBody(pageID: $0))
                        }
                        .frame(maxWidth: groupTab.pageIDs.count > 2 ? 290 : 220)
                        .layoutPriority(1)
                    } else if !title.isEmpty {
                        Text(title)
                            .font(.title3.weight(.bold))
                            .fontDesign(design)
                            .foregroundStyle(DeckStyle.text)
                            .lineLimit(1)
                            .accessibilityAddTraits(.isHeader)
                    }
                    status
                    Spacer(minLength: 8)
                    if tabs, let view = controller.view {
                        PhoneTabBar(view: view, app: AppTabLook(view, icons: controller.icons), compact: true,
                                    onSelect: { controller.requestTab($0) }, onOverview: onOverview)
                            .equatable()
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: 360, alignment: .trailing)
                    }
                    DeckMenuButton(controller: controller, onSettings: onSettings, onOverview: onOverview)
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// The one "…" button of every page header, like a navigation bar's More menu (HIG: Menus):
/// stay on this page, all pages, Settings. Replaces the separate pin and gear buttons.
struct DeckMenuButton: View {
    let controller: RemoteController
    let onSettings: () -> Void
    let onOverview: () -> Void

    var body: some View {
        Menu {
            if controller.pagePinAvailable && controller.connected {
                // Stay on this page: the Mac's automatic pages and idle return stop (7.3).
                Toggle(isOn: Binding(get: { controller.pagePinned },
                                     set: { controller.setPagePinned($0) })) {
                    Label("Stay on This Page", systemImage: "pin")
                }
                .accessibilityHint("The Mac does not move this device to another page by itself")
            }
            if controller.connected, controller.view != nil {
                Button(action: onOverview) {
                    Label("All Pages", systemImage: "square.grid.2x2")
                }
            }
            Divider()
            Button(action: onSettings) {
                Label("Settings", systemImage: "gearshape")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(DeckStyle.text)
                .frame(width: 34, height: 34)
                .background(Circle().fill(DeckStyle.well))
                // HIG: at least a 44 × 44 pt target.
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("More")
    }
}

/// The last tab while it is an app's (protocol.md 7.3 "App tab"): which page, the app's name and icon.
struct AppTabLook: Equatable {
    let pageID: String
    let name: String
    let icon: UIImage?
    let isFinalCut: Bool

    init?(_ view: RemoteViewState, icons: [String: UIImage]) {
        guard let page = view.tabs.last, page.app == true else { return nil }
        let state = view.appTab(page)
        pageID = page.pageID
        isFinalCut = FinalCutView.isFinalCut(page)
        name = state?.title ?? (isFinalCut ? FinalCut.appName : AppTab.title)
        icon = state?.iconHash.flatMap { icons[$0] }
    }

    func owns(_ tab: PageTab) -> Bool { tab.pageIDs == [pageID] }
}

/// iPad: the pages as a floating tab bar at the top centre, like iPadOS 18 (HIG: Tab bars). The
/// current page is highlighted; a tap asks the Mac for that page (`page.request`, protocol.md
/// 7.3), which decides and answers with `page.show`. Menu pages have no tab (7.5). Too many tabs
/// for the width scroll sideways. One tab per page, Claude and Codex together as "AI", and one for
/// the page of the Mac app in front (protocol.md 7.3 "Tabs", "App tab").
/// `Equatable`: a page with live meters updates about 20 times a second, its tabs do not.
struct PageTabBar: View, Equatable {
    let tabs: [PageTab]
    let currentPageID: String
    let app: AppTabLook?
    let onSelect: (PageTab) -> Void

    static func == (a: Self, b: Self) -> Bool {
        a.tabs == b.tabs && a.currentPageID == b.currentPageID && a.app == b.app
    }

    var body: some View {
        if tabs.count > 1 {
            ViewThatFits(in: .horizontal) {
                row
                ScrollView(.horizontal) { row }
                    .scrollIndicators(.hidden)
            }
            .frame(maxWidth: .infinity)
            .animation(.easeInOut(duration: 0.2), value: currentPageID)
            .animation(.easeInOut(duration: 0.2), value: tabs.map(\.id))
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
    }

    /// A long app name is cut, so it never pushes the pages out of the bar.
    private func title(_ tab: PageTab) -> String {
        guard let app, app.owns(tab) else { return tab.title.isEmpty ? "Page" : tab.title }
        let name = app.name
        return name.count > 14 ? name.prefix(13).trimmingCharacters(in: .whitespaces) + "\u{2026}" : name
    }

    private var row: some View {
        HStack(spacing: 2) {
            ForEach(tabs, id: \.id) { tab in
                let selected = tab.pageIDs.contains(currentPageID)
                let isApp = app?.owns(tab) == true
                Button { onSelect(tab) } label: {
                    Group {
                        // An app's tab is its icon alone; until that has loaded, its name.
                        if isApp, let icon = app?.icon {
                            Image(uiImage: icon)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 26, height: 26)
                        } else if isApp, app?.isFinalCut == true {
                            Image(systemName: "clapperboard.fill")
                                .frame(width: 26, height: 26)
                        } else {
                            Text(title(tab))
                                .font(.subheadline.weight(selected ? .semibold : .medium))
                                .foregroundStyle(selected ? DeckStyle.text : DeckStyle.secondaryText)
                                .lineLimit(1)
                        }
                    }
                        .padding(.horizontal, 16)
                        // HIG: at least a 44 pt tall target.
                        .frame(minHeight: 44)
                        .background(Capsule().fill(selected ? DeckStyle.well : .clear)
                            .padding(.vertical, 4))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isApp ? app?.name ?? AppTab.title : title(tab))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
        .background(.regularMaterial, in: Capsule())
    }
}

/// The switch at the top of a group tab ("Claude | Codex | Antigravity", "Audio | Music",
/// "Deck | Apps") when two or more of its pages are there (protocol.md 7.3 "Tabs"), like a
/// segmented control (HIG: Segmented controls). A tap asks the Mac for that page.
struct GroupSwitch: View {
    let tab: PageTab
    let layout: DeckCore.Layout
    let onSelect: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let pages = tab.pageIDs.compactMap { id in layout.pages.first { $0.pageID == id } }
        HStack(spacing: 2) {
            ForEach(pages, id: \.pageID) { page in
                let selected = page.pageID == layout.currentPageID
                Button { onSelect(page.pageID) } label: {
                    Text(page.title.isEmpty ? "Page" : page.title)
                        .font(.subheadline.weight(.semibold))
                        .fontDesign(PageTheme(pageID: page.pageID)?.fontDesign ?? .default)
                        .foregroundStyle(selected ? DeckStyle.text : DeckStyle.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(selected ? Color(uiColor: .systemGray3) : .clear))
                        // HIG: the touch area reaches 44 pt; the drawn segment stays 32 pt.
                        .padding(.vertical, -6)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                        .padding(.vertical, -6)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(DeckStyle.well))
        // HIG: a 44 pt target around the 36 pt control.
        .frame(minHeight: 44)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: layout.currentPageID)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tab.title)
    }
}

/// The Mac's name and the connection state, with a coloured dot.
struct StatusLine: View {
    let hostName: String
    let status: String
    let connected: Bool
    /// The page is pinned (Stay on This Page): a small pin after the name.
    let pinned: Bool

    private var failed: Bool { status == RemoteConnection.actionFailedStatus }

    private var dot: Color {
        if failed { return DeckStyle.danger }
        if connected { return DeckStyle.ok }
        return status.isEmpty || status.hasSuffix("…") ? DeckStyle.warn : DeckStyle.danger
    }

    var body: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(dot)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(hostName)
                .lineLimit(1)
            if pinned && connected {
                Image(systemName: "pin.fill")
                    .font(.caption)
                    .foregroundStyle(DeckStyle.accent)
                    .accessibilityLabel("Stays on this page")
            }
            if !status.isEmpty {
                Text("· \(status)")
                    .foregroundStyle(failed ? DeckStyle.danger : DeckStyle.secondaryText)
                    .lineLimit(1)
            }
        }
        .font(.subheadline)
        .foregroundStyle(DeckStyle.secondaryText)
        .animation(.easeInOut(duration: 0.2), value: status)
        .accessibilityElement(children: .combine)
    }
}

/// Draws the current page. Keys send `down` on touch and `up` on release; the remote never
/// knows what a key does (security.md K1).
struct DeckGrid: View {
    let controller: RemoteController
    /// Opens Settings from the iPhone's page header (portrait has no top bar).
    let onSettings: () -> Void
    /// Opens all pages at once, from the header's "…" menu.
    let onOverview: () -> Void
    /// A page with its own layout for this screen and orientation is drawn from it (protocol.md
    /// 7.1 "Layout variants"). Otherwise an iPhone in portrait draws the page as a scrolling column
    /// (`PhoneLayout`); a narrow iPad window (compact width, regular height) reflows it into four
    /// columns; everything else, an iPhone in landscape (compact height) included, draws the Mac's
    /// grid as it is (protocol.md 7.1 "Compact remotes").
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.verticalSizeClass) private var heightClass
    /// The session row whose detail sheet is open (protocol.md 7.6 `TileRow.info`).
    @State private var sessionDetail: SessionDetailItem?
    /// "Write" was tapped in a session's detail: the sheet opens once the detail is gone.
    @State private var sessionWrite: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The last page change was inside one tab (Claude | Codex, Mixer | Music, Deck | Apps).
    @State private var lastChangeInTab = false

    /// True when `a` and `b` are pages of the same tab group (PageTabs.groups): the switch under
    /// the title moves between them, so only the cards change.
    private static func inOneTab(_ a: String, _ b: String?) -> Bool {
        guard let b, a != b, let group = PageTabs.group(of: a) else { return false }
        return group.pageIDs.contains(b)
    }

    /// Next page: in from the trailing edge, the old one out the leading edge; back the other way.
    /// Inside one tab a crossfade, like a segmented control's content (HIG: Segmented controls).
    /// `page` is the page wanted, `shown` the one on screen: while they differ the old page gets
    /// the transition it leaves with; once they match, the new page keeps the same kind.
    private func pageTransition(page: String, shown: String) -> AnyTransition {
        let inTab = page != shown ? Self.inOneTab(page, shown) : lastChangeInTab
        if reduceMotion || inTab { return .opacity }
        let forward = controller.pageForward
        return .asymmetric(insertion: .move(edge: forward ? .trailing : .leading),
                           removal: .move(edge: forward ? .leading : .trailing))
    }

    /// The page drawn now; follows the current page with a slide (see `body`).
    @State private var shownPageID: String?
    /// "Done" was pressed on the menu sheet; cleared when the Mac shows another page.
    @State private var closingMenu = false
    /// "Back" was not answered (no connection, or 2 s passed): the menu is drawn as a grid.
    @State private var menuStuck = false
    /// The menu the sheet shows, kept while it slides out after the Mac has left it.
    @State private var sheetMenu: PageLayout?

    var body: some View {
        if let view = controller.view,
           let current = view.layout.currentPage {
            // An app or audio menu opens as a sheet over the page it came from (protocol.md 7.5).
            // If "Back" was not sent or the Mac does not answer, the grid shows the menu itself, so
            // its keys stay reachable.
            let backdrop = MenuSheet.isMenu(current) && !menuStuck
                ? controller.backdropPageID.flatMap { id in view.layout.pages.first { $0.pageID == id } }
                : nil
            let page = backdrop ?? current
            // The page on screen follows `page` one update later, inside withAnimation: the old
            // page first redraws with the new slide direction, then leaves (onChange below).
            let shown = shownPageID.flatMap { id in view.layout.pages.first { $0.pageID == id } } ?? page
            ZStack {
                Group {
                    if let slots = MixerSlots.of(shown) {
                        // Channel strips instead of the grid (7.5).
                        withPhoneHeader { FLMixerView(controller: controller, view: view, slots: slots) }
                    } else if FinalCutView.isFinalCut(shown) {
                        withPhoneHeader { FinalCutView(controller: controller, view: view) }
                    } else if MeetingView.isMeeting(shown) {
                        // Five large meeting keys (security.md 5.20).
                        withPhoneHeader { MeetingView(controller: controller, view: view, page: shown) }
                    } else if AudioMixerView.isAudioPage(shown) {
                        // Each app's volume, mute and output together, in every layout (7.5).
                        withPhoneHeader { AudioMixerView(controller: controller, view: view, page: shown) }
                    } else if DeckStyle.isPhone && heightClass != .compact {
                        if shown.slots(in: .phonePortrait) != nil {
                            phoneGrid(view, shown)
                        } else {
                            phoneColumn(view, shown)
                        }
                    } else {
                        grid(view, shown)
                    }
                }
                // A new page slides in from the side it lies on, like the Home Screen's pages;
                // a crossfade with Reduce Motion (HIG: Motion).
                .id(shown.pageID)
                // Claude and Codex pages in their own colours (protocol.md 7.6 "Page themes").
                .environment(\.pageTheme, PageTheme(pageID: shown.pageID))
                .transition(pageTransition(page: page.pageID, shown: shown.pageID))
            }
            .clipped()
            .onChange(of: page.pageID, initial: true) { _, id in
                guard shownPageID != nil else { return shownPageID = id }
                lastChangeInTab = Self.inOneTab(id, shownPageID)
                withAnimation(reduceMotion || lastChangeInTab ? .easeInOut(duration: 0.2)
                              : .smooth(duration: 0.35)) {
                    shownPageID = id
                }
            }
                .opacity(controller.connected ? 1 : 0.4)
                .overlay {
                    // A touch on the grey deck is not lost in silence: the banner shakes and a
                    // "not sent" sound plays; nothing is queued (protocol.md 8, K7).
                    if !controller.connected {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { controller.missedPress() }
                    }
                }
                .overlay(alignment: .top) {
                    if !controller.connected {
                        Label(controller.status, systemImage: "wifi.exclamationmark")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DeckStyle.text)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(.regularMaterial, in: Capsule())
                            .shadow(color: .black.opacity(0.1), radius: 8, y: 2)
                            .keyframeAnimator(initialValue: 0.0,
                                              trigger: reduceMotion ? 0 : controller.missedPresses) { label, x in
                                label.offset(x: x)
                            } keyframes: { _ in
                                KeyframeTrack {
                                    LinearKeyframe(-12.0, duration: 0.07)
                                    LinearKeyframe(10.0, duration: 0.07)
                                    LinearKeyframe(-7.0, duration: 0.07)
                                    LinearKeyframe(4.0, duration: 0.07)
                                    LinearKeyframe(0.0, duration: 0.07)
                                }
                            }
                            .padding(.top, 8)
                            .allowsHitTesting(false)
                    }
                }
                .sheet(item: $sessionDetail, onDismiss: {
                    // The detail is gone: only now can the "Write…" sheet be presented.
                    if let channel = sessionWrite {
                        sessionWrite = nil
                        controller.openSessionCompose(channelID: channel)
                    }
                }) { item in
                    SessionDetailSheet(item: item,
                                       canWrite: controller.supportsSessionCompose) { channel in
                        sessionWrite = channel
                        sessionDetail = nil
                    }
                }
                .overlay {
                    // The "Write…" sheet (protocol.md 7.8); a permission card goes over it.
                    Color.clear.allowsHitTesting(false).sheet(isPresented: Binding(
                        get: { controller.composeOpen && controller.prompts.current == nil },
                        // Hidden for a permission card is not "closed": the sheet comes back after it.
                        set: { shown in if !shown, controller.prompts.current == nil { controller.closeCompose() } })) {
                        ComposeSheet(controller: controller)
                    }
                }
                .background {
                    // A permission card must not wait under the menu sheet either (protocol.md 7.7).
                    Color.clear.sheet(isPresented: Binding(
                        get: { backdrop != nil && !closingMenu && controller.prompts.current == nil },
                        set: { shown in if !shown { closeMenu() } })) {
                        if let menu = currentMenu ?? sheetMenu {
                            MenuSheet(controller: controller, page: menu, onDone: closeMenu)
                        }
                    }
                }
                // A permission card must not wait under the sheet (protocol.md 7.7).
                .onChange(of: controller.prompts.current?.body.promptID) { _, id in
                    if id != nil {
                        sessionWrite = nil
                        sessionDetail = nil
                    }
                }
                .onChange(of: view.layout.currentPageID, initial: true) {
                    closingMenu = false
                    menuStuck = false
                    if let menu = currentMenu { sheetMenu = menu }
                }
        } else {
            VStack(spacing: 12) {
                ProgressView()
                Text(controller.status).foregroundStyle(DeckStyle.secondaryText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// The menu page shown now, if it is one of the host's app or audio menus.
    private var currentMenu: PageLayout? {
        guard let view = controller.view,
              let page = view.layout.currentPage,
              MenuSheet.isMenu(page) else { return nil }
        return page
    }

    /// "Done" or a swipe down: the menu's own "‹ Back" key, so the Mac leaves the menu as from the
    /// grid (protocol.md 7.5; `page.request` is ignored on a menu, 7.3). Nothing when the Mac has
    /// already left it (after "Quit") or a permission card covers the deck.
    private func closeMenu() {
        guard !closingMenu, controller.prompts.current == nil, let menu = currentMenu,
              let back = MenuSheet.backControl(menu) else { return }
        closingMenu = true
        guard controller.connected else {
            menuStuck = true
            return controller.missedPress()
        }
        controller.press(back.controlID, .down)
        controller.press(back.controlID, .up)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            if closingMenu, currentMenu?.pageID == menu.pageID { menuStuck = true }
        }
    }

    /// `forced`: the iPhone portrait grid, which knows its variant before the size is known.
    private func grid(_ view: RemoteViewState, _ page: PageLayout, forced: LayoutVariant? = nil) -> some View {
        GeometryReader { geo in
            let stacks = controller.stacks
            let stackOf = stackMap(page)
            let narrowPad = !DeckStyle.isPhone && widthClass == .compact && heightClass != .compact
            // A narrow iPad window keeps the four-column reflow; otherwise the page's own layout
            // for this screen, if the Mac sent one (protocol.md 7.1 "Layout variants").
            let portrait: Bool = DeckStyle.isPhone ? heightClass != .compact : geo.size.height > geo.size.width
            let auto: LayoutVariant? = narrowPad ? nil
                : LayoutVariant.current(isPhone: DeckStyle.isPhone, portrait: portrait)
            let variant: LayoutVariant? = forced ?? auto
            let custom = variant.flatMap { v in page.slots(in: v).map { (slots: $0, grid: v.grid) } }
            // An empty slot of a dynamic page is not drawn (protocol.md 7.5), nor a control the
            // page's own layout hides.
            let drawn = page.controls.filter { c in
                view.states[c.controlID]?.hidden != true
                    && (custom == nil || custom?.slots[c.controlID] != nil)
                    && stackOf[c.controlID].map { stacks.stacks[$0]?.members.first == c.controlID } ?? true
            }
            let placement = Placement(controls: drawn, grid: view.layout.grid,
                                      compact: custom == nil && narrowPad, custom: custom)
            let spacing = DeckStyle.keySpacing
            let cols = CGFloat(placement.columns), rows = CGFloat(placement.rows)
            // Fill the screen like a widget grid, so no band of empty space is left; only an
            // extreme shape is capped (a key far wider or taller than square reads as a bar).
            let fitW = (geo.size.width - spacing * (cols - 1)) / cols
            let fitH = (geo.size.height - spacing * (rows - 1)) / rows
            let cellW = max(1, min(fitW, fitH * 1.8))
            let cellH = max(1, min(fitH, cellW * 1.6))
            ZStack(alignment: .topLeading) {
                // A control the reflow could not place (a broken layout) is left out, not overlapped.
                let dock = variant == .phonePortrait && custom != nil
                    ? dockRow(page, view, drawn: drawn, placement: placement) : nil
                let inDock = Set(dock?.ids ?? [])
                ForEach(drawn.filter { placement.slot($0) != nil && !inDock.contains($0.controlID) },
                        id: \.controlID) { control in
                    let slot = placement.slot(control) ?? GridSlot(col: 0, row: 0)
                    drawnControl(control, slot, view, page, stackOf)
                        .frame(width: span(slot.colSpan, cellW, spacing),
                               height: span(slot.rowSpan, cellH, spacing))
                        .offset(x: CGFloat(slot.col) * (cellW + spacing),
                                y: CGFloat(slot.row) * (cellH + spacing))
                }
                // The Dock: every key of its row, evenly spaced across the width (see dockRow).
                if let dock {
                    let total = span(Int(cols), cellW, spacing)
                    let n = CGFloat(dock.ids.count)
                    let keyW = min(cellW, (total - spacing * (n - 1)) / n)
                    HStack(spacing: 0) {
                        ForEach(dock.ids, id: \.self) { id in
                            if let control = page.controls.first(where: { $0.controlID == id }) {
                                drawnControl(control, GridSlot(col: 0, row: dock.row), view, page, stackOf)
                                    .frame(width: keyW, height: cellH)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }
                    .frame(width: total, height: cellH)
                    .offset(y: CGFloat(dock.row) * (cellH + spacing))
                }
            }
            .frame(width: span(Int(cols), cellW, spacing), height: span(Int(rows), cellH, spacing),
                   alignment: .topLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: placement.compact || forced != nil ? .top : .center)
        }
    }

    /// iPhone portrait, the first page only (Home): its Dock is the Mac grid's bottom row, which
    /// has 5 columns, and the iPhone's has 4, so the page's layout puts 4 Dock keys in its own
    /// bottom row and hides the rest. Those keys are drawn together, evenly spaced, like the
    /// iPhone's Dock (protocol.md 7.1 "Dock row"). Only one-cell plain keys (no tiles, no stack
    /// members); keys hidden by the page's state are not drawn. Display only (K1).
    private func dockRow(_ page: PageLayout, _ view: RemoteViewState, drawn: [ControlLayout],
                         placement: Placement) -> (row: Int, ids: [String])? {
        guard view.layout.pages.first(where: { $0.hidden != true })?.pageID == page.pageID else { return nil }
        let stacked = Set(page.controls.filter { $0.stack != nil }.map(\.controlID))
        func oneKey(_ c: ControlLayout) -> Bool {
            let s = view.states[c.controlID]
            return c.kind == .key && c.colSpan == 1 && c.rowSpan == 1 && !stacked.contains(c.controlID)
                && s?.hidden != true && s?.subtitle == nil && s?.isCard != true
                && s?.rows == nil && s?.rings == nil
        }
        let baseRow = view.layout.grid.rows - 1
        let phoneRow = LayoutVariant.phonePortrait.grid.rows - 1
        let hidden = page.controls.filter {
            $0.row == baseRow && $0.slot(in: .phonePortrait) == .hidden && oneKey($0)
        }
        let shown = drawn.filter { $0.row == baseRow && oneKey($0) }
        guard !hidden.isEmpty, !shown.isEmpty,
              shown.allSatisfy({ c in
                  placement.slot(c).map { $0.row == phoneRow && $0.colSpan == 1 } ?? false
              }),
              // Nothing else in that row.
              !drawn.contains(where: { c in
                  !shown.contains { $0.controlID == c.controlID }
                      && placement.slot(c).map { $0.row + $0.rowSpan > phoneRow } ?? false
              }) else { return nil }
        let all = (shown + hidden).sorted { $0.col < $1.col }
        return all.count <= 6 ? (phoneRow, all.map(\.controlID)) : nil
    }

    /// A stack is drawn once, where its first member is (protocol.md 7.6 "Stack").
    private func stackMap(_ page: PageLayout) -> [String: SmartStacks.StackKey] {
        Dictionary(controller.stacks.stacks.filter { $0.key.pageID == page.pageID }
            .flatMap { key, stack in stack.members.map { ($0, key) } }, uniquingKeysWith: { a, _ in a })
    }

    /// A control, or the smart stack it leads, at its place.
    @ViewBuilder
    private func drawnControl(_ control: ControlLayout, _ slot: GridSlot, _ view: RemoteViewState,
                              _ page: PageLayout, _ stackOf: [String: SmartStacks.StackKey],
                              inColumn: Bool = false) -> some View {
        if let key = stackOf[control.controlID], let stack = controller.stacks.stacks[key] {
            SmartStackView(stack: stack,
                           pressable: { isPressable(view.states[$0]) },
                           partsEnabled: { partsEnabled(view.states[$0]) },
                           onRowInfo: showDetail,
                           content: { id in
                               if let member = page.controls.first(where: { $0.controlID == id }) {
                                   controlView(member, slot, view, inColumn: inColumn)
                               }
                           },
                           controller: controller, key: key)
        } else {
            controlView(control, slot, view, inColumn: inColumn)
        }
    }

    /// The Audio page and the FL Studio Mixer draw themselves; on an iPhone in portrait under the
    /// same large header as the other pages.
    @ViewBuilder
    private func withPhoneHeader<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if DeckStyle.isPhone && heightClass != .compact {
            VStack(alignment: .leading, spacing: PhoneMetrics.gap) {
                if controller.connected {
                    PhoneHeader(controller: controller, onSettings: onSettings, onOverview: onOverview)
                }
                content()
            }
            .padding(.horizontal, PhoneMetrics.margin)
        } else {
            content()
        }
    }

    /// The iPhone's portrait page from the page's own 4 × 6 layout (protocol.md 7.1 "Layout
    /// variants"): the same header as the column, then a fixed grid that fills the screen.
    private func phoneGrid(_ view: RemoteViewState, _ page: PageLayout) -> some View {
        VStack(alignment: .leading, spacing: PhoneMetrics.gap) {
            if controller.connected {
                PhoneHeader(controller: controller, onSettings: onSettings, onOverview: onOverview)
            }
            grid(view, page, forced: .phonePortrait)
        }
        .padding(.horizontal, PhoneMetrics.margin)
        .padding(.bottom, 12)
    }

    /// The iPhone's portrait page, like the iOS Home Screen: a large title, then a scrolling
    /// column of widget cards and rows of app-style icons (`PhoneLayout`, protocol.md 7.1).
    private func phoneColumn(_ view: RemoteViewState, _ page: PageLayout) -> some View {
        let stackOf = stackMap(page)
        let stacks = controller.stacks
        // An empty slot of a dynamic page is not drawn (protocol.md 7.5).
        let drawn = page.controls.filter { c in
            view.states[c.controlID]?.hidden != true
                && stackOf[c.controlID].map { stacks.stacks[$0]?.members.first == c.controlID } ?? true
        }
        let byID = Dictionary(drawn.map { ($0.controlID, $0) }, uniquingKeysWith: { a, _ in a })
        let blocks = PhoneLayout.blocks(drawn.map { c in
            let s = view.states[c.controlID]
            let card = s?.isCard == true
            return PhoneLayout.Item(controlID: c.controlID, kind: c.kind,
                                    slot: GridSlot(col: c.col, row: c.row, colSpan: c.colSpan, rowSpan: c.rowSpan),
                                    isIcon: stackOf[c.controlID] == nil && !card && s?.subtitle == nil,
                                    prefersFull: stackOf[c.controlID] != nil || card || s?.rows != nil
                                        || s?.rings != nil)
        }, horizontalFaders: true)
        // A page of keys only (Apps, Deck) gets three large icons per row instead of four.
        let iconsOnly = blocks.allSatisfy { if case .icons = $0 { return true } else { return false } }
        return ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: PhoneMetrics.gap) {
                // Disconnected, the top bar above takes over (its gear stays tappable).
                if controller.connected {
                    PhoneHeader(controller: controller, onSettings: onSettings, onOverview: onOverview)
                }
                ForEach(blocks, id: \.id) { block in
                    phoneBlock(block, byID, view, page, stackOf, iconsOnly: iconsOnly)
                }
            }
            .padding(.horizontal, PhoneMetrics.margin)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        // A new page starts at the top (DeckGrid slides it in).
        .id(page.pageID)
    }

    @ViewBuilder
    private func phoneBlock(_ block: PhoneLayout.Block, _ byID: [String: ControlLayout],
                            _ view: RemoteViewState, _ page: PageLayout,
                            _ stackOf: [String: SmartStacks.StackKey], iconsOnly: Bool) -> some View {
        switch block {
        case .icons(let ids):
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8),
                                     count: iconsOnly ? 3 : PhoneLayout.iconColumns),
                      spacing: 18) {
                ForEach(ids.compactMap { byID[$0] }, id: \.controlID) { control in
                    // Every key in the scrolling column classifies its touch first (6.1 "Tap"):
                    // a scroll that starts on it sends nothing, a hold still sends `down`.
                    controlView(control, GridSlot(col: 0, row: 0), view, inColumn: true,
                                iconMax: iconsOnly ? PhoneMetrics.largeIcon : PhoneMetrics.icon)
                        .frame(height: iconsOnly ? PhoneMetrics.largeIconCell : PhoneMetrics.iconCell)
                }
            }
            .padding(.vertical, 4)
        case .card(let id, let rows):
            if let control = byID[id] {
                drawnControl(control, GridSlot(col: 0, row: 0, colSpan: 4, rowSpan: rows), view, page, stackOf,
                             inColumn: true)
                    .frame(height: control.kind == .fader ? PhoneMetrics.faderBar
                           // A Now Playing card of its own (not in a stack) is drawn as the tall player.
                           : view.states[id]?.media != nil && stackOf[id] == nil && rows >= 3
                           ? PhoneMetrics.player : PhoneMetrics.fullHeight(rows))
            }
        case .pair(let a, let b, let rows):
            HStack(spacing: PhoneMetrics.gap) {
                ForEach([a, b].compactMap { $0.flatMap { byID[$0] } }, id: \.controlID) { control in
                    drawnControl(control, GridSlot(col: 0, row: 0, colSpan: 2, rowSpan: rows), view, page, stackOf,
                                 inColumn: true)
                        .frame(maxWidth: .infinity)
                }
                // A lone half card keeps its half width.
                if b == nil { Color.clear.frame(maxWidth: .infinity) }
            }
            .frame(height: PhoneMetrics.halfHeight(rows))
        }
    }

    /// Opens a session row's detail on the iPad; nothing goes to the Mac (7.6 `TileRow.info`, K1).
    private func showDetail(_ row: TileRow) {
        sessionDetail = SessionDetailItem(row: row)
    }

    /// A stacked key or plain tile that may run; cards take no body press (protocol.md 7.6).
    private func isPressable(_ s: ControlState?) -> Bool {
        guard controller.connected, let s, s.enabled == true else { return false }
        return !s.isCard
    }

    /// A stacked Now Playing card's buttons work as outside a stack.
    private func partsEnabled(_ s: ControlState?) -> Bool {
        guard controller.connected, let media = s?.media else { return false }
        return media.controls != false
    }

    /// One control as drawn in the grid (also the members of a smart stack).
    @ViewBuilder
    private func controlView(_ control: ControlLayout, _ slot: GridSlot,
                             _ view: RemoteViewState, inColumn: Bool = false,
                             iconMax: CGFloat = PhoneMetrics.icon) -> some View {
        let state = view.states[control.controlID]
        let enabled = controller.connected && (state?.enabled ?? false)
        let icon = state?.iconHash.flatMap { controller.icons[$0] }
        switch control.kind {
        case .key:
            if let media = state?.media {
                // Now Playing card (protocol.md 7.6).
                NowPlayingCard(media: media,
                               artwork: media.artworkHash.flatMap { controller.icons[$0] },
                               appIcon: media.appIconHash.flatMap { controller.icons[$0] },
                               enabled: controller.connected && media.controls != false,
                               connected: controller.connected,
                               onPart: { controller.mediaPress(control.controlID, $0) })
            } else if let clock = state?.clock {
                // Lock Screen clock (protocol.md 7.6).
                ClockTileView(clock: clock, connected: controller.connected)
            } else if let calendar = state?.calendar {
                // Calendar card (protocol.md 7.6).
                CalendarCardView(calendar: calendar, connected: controller.connected)
            } else if let weather = state?.weather {
                // Weather card (protocol.md 7.6).
                WeatherCardView(weather: weather, colSpan: slot.colSpan, rowSpan: slot.rowSpan,
                                connected: controller.connected)
            } else if state?.compose != nil, let subtitle = state?.subtitle {
                // A "Write…" key opens the sheet; nothing goes to the Mac on the press (7.8).
                TileView(title: state?.title ?? "", subtitle: subtitle, value: nil, series: nil, mark: nil,
                         note: nil, rows: nil, tint: nil, bars: nil, rings: nil, icons: [:],
                         badge: state?.badge, enabled: controller.connected,
                         connected: controller.connected, tap: true,
                         onDown: { _ in controller.openCompose(control.controlID) },
                         onUp: {}, onCancel: {})
            } else if let subtitle = state?.subtitle {
                // A dashboard tile (protocol.md 7.6).
                TileView(title: state?.title ?? "", subtitle: subtitle, value: state?.value,
                         series: state?.series, mark: state?.mark, note: state?.note, rows: state?.rows,
                         tint: state?.tint, bars: state?.bars, rings: state?.rings,
                         icons: state?.bars == nil ? [:] : controller.icons,
                         badge: state?.badge, enabled: enabled,
                         connected: controller.connected, tap: inColumn || control.tap == true,
                         onDown: { controller.press(control.controlID, .down, t: $0) },
                         onUp: { controller.press(control.controlID, .up) },
                         onCancel: { controller.press(control.controlID, .cancel) },
                         // Rows open the detail only on a tile without an action (7.6 `TileRow.info`).
                         onRowInfo: enabled ? nil : showDetail)
                    .modifier(StateTheme(raw: state?.theme))
            } else {
                KeyView(title: state?.title ?? "", badge: state?.badge, icon: icon,
                        enabled: enabled, tap: inColumn || control.tap == true,
                        onDown: { controller.press(control.controlID, .down, t: $0) },
                        onUp: { controller.press(control.controlID, .up) },
                        onCancel: { controller.press(control.controlID, .cancel) },
                        active: state?.active == true, maxIcon: iconMax)
            }
        case .fader:
            FaderView(title: state?.title ?? "", badge: state?.badge, icon: icon,
                      value: state?.value, enabled: enabled,
                      onChange: { controller.fader(control.controlID, $0, $1) },
                      horizontal: inColumn)
        case .rotary:
            RotaryView(title: state?.title ?? "", badge: state?.badge, value: state?.value,
                       enabled: enabled,
                       onTurn: { controller.rotary(control.controlID, $0) })
        }
    }
}

/// Sizes of the iPhone's portrait column (`DeckGrid.phoneColumn`).
enum PhoneMetrics {
    static let margin: CGFloat = 16
    static let gap: CGFloat = 12
    /// An app-style key, four to a row: the icon and one line of title.
    static let icon: CGFloat = 64
    static let iconCell: CGFloat = 92
    /// Three to a row, on a page of keys only.
    static let largeIcon: CGFloat = 84
    static let largeIconCell: CGFloat = 116
    /// A fader drawn as a full-width bar.
    static let faderBar: CGFloat = 64
    /// The Now Playing card as the iPhone's own player (cover on top).
    static let player: CGFloat = 520

    /// A full-width card by height class (1...3).
    static func fullHeight(_ rows: Int) -> CGFloat {
        switch rows {
        case ...1: return 124
        case 2: return 210
        default: return 300
        }
    }

    /// Two cards side by side by height class (1...2): room for a title, a ring and two lines.
    static func halfHeight(_ rows: Int) -> CGFloat { rows <= 1 ? 156 : 196 }
}

/// The iPhone page's header, like a large navigation title: the page name, the Mac with its
/// connection state under it, and the "…" menu on the right.
struct PhoneHeader: View {
    let controller: RemoteController
    let onSettings: () -> Void
    let onOverview: () -> Void

    var body: some View {
        let layout = controller.view?.layout
        let title = layout?.currentPage?.title ?? ""
        // Serif on the Claude page, monospaced on the Codex page (7.6 "Page themes").
        // A group tab: its title ("AI", "Audio", "Deck") over the switch (protocol.md 7.3 "Tabs").
        let groupTab = layout?.groupTab
        let group = groupTab != nil
        let design: Font.Design = group ? .default
            : layout.flatMap { PageTheme(pageID: $0.currentPageID) }?.fontDesign ?? .default
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 4) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(groupTab?.title ?? (title.isEmpty ? " " : title))
                        .font(.largeTitle.weight(.bold))
                        .fontDesign(design)
                        .foregroundStyle(DeckStyle.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                    StatusLine(hostName: controller.record?.hostName ?? "Mac", status: controller.status,
                               connected: controller.connected, pinned: controller.pagePinned)
                }
                Spacer(minLength: 8)
                DeckMenuButton(controller: controller, onSettings: onSettings, onOverview: onOverview)
            }
            if let groupTab, let layout {
                GroupSwitch(tab: groupTab, layout: layout) { controller.requestPage(PageRequestBody(pageID: $0)) }
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.top, 4)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Where the grid draws each control: the Mac's own slots, or on a compact width the four-column
/// reflow (protocol.md 7.1 "Compact remotes"). Touches still name the same controls (K1).
struct Placement {
    let compact: Bool
    let columns: Int
    let rows: Int
    private let slots: [String: GridSlot]
    private let useSlots: Bool

    /// `custom`: the page's own layout for this screen (protocol.md 7.1 "Layout variants"), drawn
    /// in its own grid instead of the Mac's.
    init(controls: [ControlLayout], grid: DeckCore.Grid, compact: Bool,
         custom: (slots: [String: GridSlot], grid: DeckCore.Grid)? = nil) {
        if let custom {
            self.compact = false
            columns = max(custom.grid.columns, 1)
            rows = max(custom.grid.rows, 1)
            slots = custom.slots
            useSlots = true
        } else if compact && grid.columns > CompactGrid.defaultColumns {
            // Only when the Mac's grid is wider than the phone's columns; a narrow grid stays as it is.
            let result = CompactGrid.reflow(controls.map(CompactGrid.Item.init))
            self.compact = true
            columns = result.columns
            rows = max(result.rows, 1)
            slots = result.slots
            useSlots = true
        } else {
            self.compact = false
            columns = max(grid.columns, 1)
            rows = max(grid.rows, 1)
            slots = [:]
            useSlots = false
        }
    }

    /// Nil on a compact grid for a control the reflow could not place, and on a page's own
    /// layout for a control it does not show.
    func slot(_ control: ControlLayout) -> GridSlot? {
        if useSlots { return slots[control.controlID] }
        return GridSlot(col: control.col, row: control.row, colSpan: control.colSpan, rowSpan: control.rowSpan)
    }
}

/// iPhone: the tabs as a floating, centred glass capsule of icons under the deck, like iOS 26's tab
/// bar (HIG: Tab bars), with no titles so it stays small; VoiceOver reads each tab's title. One
/// filled SF Symbol per tab (`PageTabSymbols`), the current tab highlighted, a red badge on the tab
/// whose "Needs You" tile has sessions waiting. A tap asks the Mac for that tab's page
/// (`page.request`, protocol.md 7.3), which decides and answers with `page.show`; a long press
/// shows every page (`PageOverview`). Too many tabs for the width scroll sideways.
/// The page of the Mac app in front is the last tab, with the app's own icon (7.3 "App tab").
/// `Equatable`, like `PageTabBar`: live meters on the page do not draw it again.
struct PhoneTabBar: View, Equatable {
    private let tabs: [PageTab]
    private let currentPageID: String
    /// By tab ID.
    private let badges: [String: Int]
    private let app: AppTabLook?
    /// iPhone sideways: smaller icons in the top bar instead of a capsule under the deck.
    private let compact: Bool
    private let onSelect: (PageTab) -> Void
    private let onOverview: () -> Void

    init(view: RemoteViewState, app: AppTabLook?, compact: Bool = false, onSelect: @escaping (PageTab) -> Void,
         onOverview: @escaping () -> Void) {
        let tabs = PageTabs.tabs(for: view.tabs)
        self.tabs = tabs
        currentPageID = view.layout.currentPageID
        badges = Dictionary(uniqueKeysWithValues: tabs.map {
            ($0.id, PageTabSymbols.badge(for: $0, layout: view.layout, states: view.states))
        })
        self.app = app
        self.compact = compact
        self.onSelect = onSelect
        self.onOverview = onOverview
    }

    static func == (a: Self, b: Self) -> Bool {
        a.tabs == b.tabs && a.currentPageID == b.currentPageID && a.badges == b.badges && a.app == b.app
            && a.compact == b.compact
    }

    var body: some View {
        if tabs.count > 1 {
            ViewThatFits(in: .horizontal) {
                row
                ScrollView(.horizontal) { row }
                    .scrollIndicators(.hidden)
                    .clipShape(Capsule())
            }
            .compositingGroup()
            .shadow(color: .black.opacity(compact ? 0 : 0.18), radius: 12, y: 4)
            .frame(maxWidth: compact ? nil : .infinity)
            // Above the tabs' own taps, so a held tab opens the overview instead of its page.
            .highPriorityGesture(LongPressGesture(minimumDuration: 0.4).onEnded { _ in onOverview() })
            .animation(.easeInOut(duration: 0.2), value: currentPageID)
        }
    }

    private var row: some View {
        HStack(spacing: 2) {
            ForEach(tabs, id: \.id) { tab in tabItem(tab) }
        }
        .padding(compact ? 2 : 4)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    // In small parts: as one expression older compilers give up on it.
    private func tabItem(_ tab: PageTab) -> some View {
        let selected: Bool = tab.pageIDs.contains(currentPageID)
        let badge: Int = badges[tab.id] ?? 0
        let look: AppTabLook? = app.flatMap { $0.owns(tab) ? $0 : nil }
        let name: String = look?.name ?? (tab.title.isEmpty ? "Page" : tab.title)
        let waiting: String = badge > 0 ? "\(badge) waiting" : ""
        // HIG: a 44 pt target; compact 48 x 36 pt so the capsule fits the 44 pt title bar.
        let width: CGFloat = compact ? 48 : 56
        let height: CGFloat = compact ? 36 : 44
        let fill: Color = selected ? DeckStyle.well : .clear
        return tabIcon(tab, look: look, selected: selected)
            .frame(width: width, height: height)
            .background(Capsule().fill(fill))
            .overlay(alignment: .topTrailing) { badgeLabel(badge) }
            .contentShape(Capsule())
            // A tap gesture, not a Button, like the page dots: the bar's long press above
            // then wins cleanly and a held tab does not also open its page.
            .onTapGesture { onSelect(tab) }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onSelect(tab) }
            .accessibilityAction(named: "All Pages") { onOverview() }
            .accessibilityLabel(name)
            .accessibilityValue(waiting)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private func tabIcon(_ tab: PageTab, look: AppTabLook?, selected: Bool) -> some View {
        if let icon = look?.icon {
            let side: CGFloat = compact ? 22 : 28
            Image(uiImage: icon)
                .resizable()
                .scaledToFit()
                .frame(width: side, height: side)
        } else {
            let symbol: String = look == nil ? PageTabSymbols.symbol(for: tab) : "app.fill"
            let size: CGFloat = compact ? 15 : 20
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(selected ? DeckStyle.accent : DeckStyle.text)
        }
    }

    @ViewBuilder
    private func badgeLabel(_ badge: Int) -> some View {
        if badge > 0 {
            let x: CGFloat = compact ? -4 : -6
            let y: CGFloat = compact ? -2 : 0
            Text("\(badge)")
                .font(.caption2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .frame(minWidth: 18, minHeight: 18)
                .background(Capsule().fill(DeckStyle.danger))
                .offset(x: x, y: y)
        }
    }
}

/// The Mac, remote access and "forget this Mac", out of the way of the deck. Forgetting asks
/// first; it only removes the pairing from this iPad.
struct SettingsView: View {
    let controller: RemoteController
    let onDone: () -> Void
    @State private var confirmForget = false
    @AppStorage(DeckSounds.enabledKey) private var soundsEnabled = true
    @AppStorage(DeckAppearance.storageKey) private var appearance = DeckAppearance.dark.rawValue

    var body: some View {
        NavigationStack {
            Form {
                Section("Mac") {
                    LabeledContent("Name", value: controller.record?.hostName ?? "")
                    LabeledContent("Status", value: controller.status)
                }
                Section {
                    NavigationLink {
                        RemoteAddressView(address: controller.record?.address ?? "") {
                            controller.setRemoteAddress($0)
                        }
                    } label: {
                        LabeledContent("Remote Access", value: controller.record?.address ?? "Off")
                    }
                }
                Section {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(DeckAppearance.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                } footer: {
                    Text("Automatic follows this device's light or dark mode. Default is Dark.")
                }
                Section {
                    Toggle("Sounds", isOn: $soundsEnabled)
                } footer: {
                    if DeckStyle.isPhone {
                        Text("""
                            A click when you press a key, and a short sound for a Claude permission card and an \
                            automatic page switch; silent while the iPhone is muted.
                            """)
                    } else {
                        Text("""
                            A click when you press a key, and a short sound for a Claude permission card and an \
                            automatic page switch. It stands in for haptics, since the iPad has no haptic motor; \
                            silent while the iPad is muted.
                            """)
                    }
                }
                Section {
                    Button("Forget This Mac", role: .destructive) { confirmForget = true }
                } footer: {
                    Text("""
                        The pairing is deleted from this device only. Remove the Mac's record in deckOS \
                        Settings → Devices on the Mac.
                        """)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: onDone) }
            }
            .confirmationDialog("Forget this Mac?", isPresented: $confirmForget, titleVisibility: .visible) {
                Button("Forget", role: .destructive) {
                    onDone()
                    controller.forget()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("To connect again, you need to scan a new code on the Mac.")
            }
        }
    }
}

/// Address for remote access over the user's own VPN, e.g. Tailscale (security.md 9). The
/// iPad tries it when Bonjour finds nothing; the Mac must have "Allow access over VPN" on.
struct RemoteAddressView: View {
    /// Seeded once from the saved address; edits stay here until Save.
    @State private var address: String
    let onSave: (String) -> Bool
    @State private var invalid = false
    @Environment(\.dismiss) private var dismiss

    init(address: String, onSave: @escaping (String) -> Bool) {
        _address = State(initialValue: address)
        self.onSave = onSave
    }

    var body: some View {
        Form {
            Section {
                TextField("100.x.y.z or mac.tailnet.ts.net", text: $address)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
            } footer: {
                Text("""
                    To connect to the Mac over your own VPN (e.g. Tailscale) when away from home. On the Mac, \
                    turn on “Allow Access over VPN” in deckOS Settings → Devices; you see the address below \
                    it. Left empty, only the local network is used. Scripts on the Mac do not run over remote \
                    connections.
                    """)
            }
            if invalid {
                Text("Enter only an IP or domain name (no http:// or port).").foregroundStyle(.red)
            }
        }
        .navigationTitle("Remote Access")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    invalid = !onSave(address)
                    if !invalid { dismiss() }
                }
            }
        }
    }
}

private func span(_ n: Int, _ cell: CGFloat, _ spacing: CGFloat) -> CGFloat {
    cell * CGFloat(n) + spacing * CGFloat(n - 1)
}

/// The Audio page with no apps: like ContentUnavailableView, centred in the free cells.
struct AudioEmptyView: View {
    let mixrOff: Bool

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: mixrOff ? "speaker.slash" : "speaker.wave.2")
                .font(.system(size: 40, weight: .regular))
                .foregroundStyle(DeckStyle.secondaryText)
                .accessibilityHidden(true)
            Text(mixrOff ? "Mixr Is Off" : "No Apps Playing")
                .font(.title3.weight(.semibold))
                .foregroundStyle(DeckStyle.text)
            Text(mixrOff ? "Open Mixr on the Mac to set each app's volume and output."
                         : "Apps that play sound on the Mac appear here.")
                .font(.subheadline)
                .foregroundStyle(DeckStyle.secondaryText)
                .multilineTextAlignment(.center)
        }
        .lineLimit(3)
        .minimumScaleFactor(0.8)
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private extension DeckCore.Layout {
    var currentPage: PageLayout? { pages.first { $0.pageID == currentPageID } }

    var groupTab: PageTab? {
        let tabs = PageTabs.tabs(for: pages)
        return PageTabs.index(of: currentPageID, in: tabs).map { tabs[$0] }.flatMap { $0.isGroup ? $0 : nil }
    }
}

private extension ControlState {
    /// Draws as a card (Now Playing, clock, calendar, weather; protocol.md 7.6).
    var isCard: Bool { media != nil || clock != nil || calendar != nil || weather != nil }
}

/// A page that needs its height (the FL Studio EQ curve) asks for the one-line page header on iPad.
struct CompactPageHeaderKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}
