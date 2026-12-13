import AppKit
import ApplicationServices
import DeckCore

/// Finds a call in Zoom, Teams, Meet or a Discord voice channel and presses its keys through Accessibility (security.md 5.20).
///
/// Labels and window titles are untrusted: they only go through DeckCore's `Meeting` tables, and only
/// `MeetingCall` (the app id and booleans) leaves this file. Like `WindowMover`, every Accessibility call
/// runs on one background queue with a short timeout per element and a budget per scan, so a hung
/// meeting app never stalls the main queue or another key.
final class MeetingMonitor {
    /// The call found by the last scan, on the main queue; nil when none.
    var onChange: ((MeetingCall?) -> Void)?

    static let messagingTimeout: Float = 0.3
    /// Longest time one scan may take (seconds).
    static let budget: TimeInterval = 0.4
    /// Elements visited per window at most, and how deep.
    static let maxNodes = 4000
    static let maxDepth = 60
    /// Roles whose title or description is read: buttons and menu items, nothing else.
    static let roles: Set<String> = [
        kAXButtonRole, kAXMenuItemRole, kAXCheckBoxRole, kAXRadioButtonRole, kAXMenuButtonRole,
        kAXPopUpButtonRole, "AXToggle",
    ]

    private let queue = DispatchQueue(label: "com.efegunay.deckos.host.meeting", qos: .userInitiated)
    private var timer: Timer?
    /// Main queue only.
    private var scanning = false
    private(set) var call: MeetingCall?
    /// Presses run one after another, each finished (a fallback shortcut posted, plus `settle`)
    /// before the next reads the state, so a toggle never acts on a state the previous press is
    /// still changing (security.md 5.20). Main queue only.
    private var pressing = false
    private var waitingPresses: [() -> Void] = []
    static let settle: TimeInterval = 0.3
    /// A press that has not finished by then (a shortcut the action runner dropped) frees the
    /// queue anyway, so one lost callback never blocks every meeting key or a talk hold's mute.
    static let pressTimeout: TimeInterval = 5
    /// Presses waiting beyond this are refused: late toggles must not fire seconds later.
    static let maxWaiting = 4

    /// Chromium apps already asked to expose their web pages (`AXManualAccessibility`); queue only.
    private var opened: Set<pid_t> = []

    /// Scans every second while `enabled` (a meeting page exists) and Accessibility is granted.
    func setEnabled(_ enabled: Bool) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard enabled != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard enabled else { return publish(nil) }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.scan() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        scan()
    }

    private func publish(_ new: MeetingCall?) {
        guard new != call else { return }
        call = new
        onChange?(new)
    }

    private func scan() {
        guard !scanning else { return }
        // Permission revoked: forget the call rather than keep showing a stale one.
        guard AXIsProcessTrusted() else { return publish(nil) }
        scanning = true
        let candidates = Self.candidates()
        queue.async { [weak self] in
            guard let self else { return }
            let found = self.find(in: candidates)
            DispatchQueue.main.async {
                self.scanning = false
                // A scan that finished after the page was removed publishes nothing.
                self.publish(self.timer == nil ? nil : found?.call)
            }
        }
    }

    /// Presses `key` in the call's app: its own button or menu item, read again right now so a share
    /// that just ended is never started (security.md 5.20). Without one, `fallback` gets the fixed
    /// shortcut, which brings the app to the front first; never for share, because the app could
    /// stop sharing while it comes forward and the same shortcut would then start a share.
    func press(_ key: MeetingKey,
               fallback: @escaping (KeyboardShortcut, @escaping () -> Void) -> Void,
               completion: @escaping (Bool) -> Void) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard waitingPresses.count < Self.maxWaiting else { return completion(false) }
        waitingPresses.append { [weak self] in
            var finished = false
            let finish: (Bool) -> Void = { ok in
                guard !finished else { return }
                finished = true
                completion(ok)
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.settle) { self?.nextPress() }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.pressTimeout) { finish(false) }
            self?.pressNow(key, fallback: fallback, completion: finish)
        }
        if !pressing { nextPress() }
    }

    private func nextPress() {
        guard !waitingPresses.isEmpty else { pressing = false; return }
        pressing = true
        waitingPresses.removeFirst()()
    }

    private func pressNow(_ key: MeetingKey,
                          fallback: @escaping (KeyboardShortcut, @escaping () -> Void) -> Void,
                          completion: @escaping (Bool) -> Void) {
        guard AXIsProcessTrusted() else { return completion(false) }
        let candidates = Self.candidates()
        queue.async { [weak self] in
            guard let self, let found = self.find(in: candidates) else {
                return DispatchQueue.main.async { completion(false) }
            }
            let app = found.call.state.app
            var pressed = false
            if let i = Meeting.pressIndex(key, app: app, labels: found.labels.map(\.text),
                                          checked: found.labels.map(\.checked)) {
                pressed = AXUIElementPerformAction(found.labels[i].element, kAXPressAction as CFString) == .success
            }
            let shortcut = pressed || key == .share ? nil
                : Meeting.shortcut(key, app: app, bundleID: found.call.bundleID, sharing: found.call.state.sharing)
            DispatchQueue.main.async {
                if self.timer != nil { self.publish(found.call) }
                if pressed { return completion(true) }
                guard let shortcut else { return completion(false) }
                // Done only once the shortcut is posted (or given up), so the next press waits.
                fallback(shortcut) { completion(true) }
            }
        }
    }

    // MARK: Background queue

    private struct Label {
        let text: String
        let element: AXUIElement
        /// A switch's on/off value (`AXValue` of a checkbox); nil for other buttons.
        var checked: Bool? = nil
    }

    private struct Found {
        let call: MeetingCall
        let labels: [Label]
    }

    private struct Candidate {
        let pid: pid_t
        let bundleID: String
    }

    /// Running meeting apps and browsers: Zoom first, then Teams, browsers, and the Discord app last
    /// (`find` also defers Discord tabs in browsers).
    private static func candidates() -> [Candidate] {
        let ids = [Meeting.zoomBundleID] + Meeting.teamsBundleIDs + Meeting.browserBundleIDs.sorted()
            + Meeting.discordBundleIDs
        return ids.flatMap { id in
            NSRunningApplication.runningApplications(withBundleIdentifier: id)
                .filter { !$0.isTerminated }
                .map { Candidate(pid: $0.processIdentifier, bundleID: id) }
        }
    }

    private func find(in candidates: [Candidate]) -> Found? {
        // A pid that is gone may be reused by another app: that one is asked again.
        opened.formIntersection(candidates.map(\.pid))
        let deadline = Date().addingTimeInterval(Self.budget)
        // Discord windows (the app or a discord.com tab) are read only after every other meeting
        // window: Discord is open all day and its tree is large, so it must not use up the budget
        // before a Zoom, Teams or Meet call is seen (security.md 5.20).
        var discordWindows: [(Candidate, AXUIElement, AXUIElement)] = []
        for candidate in candidates {
            guard Date() < deadline else { break }
            let app = Self.element(AXUIElementCreateApplication(candidate.pid))
            if candidate.bundleID == Meeting.zoomBundleID {
                let labels = Self.menuLabels(app, until: deadline)
                if let state = Meeting.state(app: .zoom, labels: labels.map(\.text)) {
                    return Found(call: MeetingCall(bundleID: candidate.bundleID, state: state), labels: labels)
                }
                continue
            }
            for window in Self.windows(app) {
                guard Date() < deadline else { break }
                let title = Self.string(window, kAXTitleAttribute)
                guard let kind = Meeting.app(bundleID: candidate.bundleID, windowTitle: title) else { continue }
                if kind == .discord {
                    discordWindows.append((candidate, app, window))
                    continue
                }
                if let found = read(window, kind: kind, candidate: candidate, app: app, until: deadline) {
                    return found
                }
            }
        }
        for (candidate, app, window) in discordWindows {
            guard Date() < deadline else { break }
            if let found = read(window, kind: .discord, candidate: candidate, app: app, until: deadline) {
                return found
            }
        }
        return nil
    }

    /// One meeting window's call state and labels, if it is the call window.
    private func read(_ window: AXUIElement, kind: MeetingApp, candidate: Candidate, app: AXUIElement,
                      until deadline: Date) -> Found? {
        // Chromium (Chrome, Edge, Brave, Arc, Teams, Discord) shows its web content to Accessibility only
        // when asked; asked once per process, only after a meeting window was seen (any Discord
        // window counts: whether it is in a voice channel shows only in its web content).
        if !opened.contains(candidate.pid) {
            opened.insert(candidate.pid)
            AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }
        // Discord's member menus have "Mute" items for other people: buttons only there.
        let labels = Self.buttonLabels(window, until: deadline, menuItems: kind != .discord)
        guard let state = Meeting.callWindowState(app: kind, labels: labels.map(\.text),
                                                  checked: labels.map(\.checked)) else { return nil }
        return Found(call: MeetingCall(bundleID: candidate.bundleID, state: state), labels: labels)
    }

    /// Zoom: the items of every menu in its menu bar.
    private static func menuLabels(_ app: AXUIElement, until deadline: Date) -> [Label] {
        guard let bar = Self.elementAttribute(app, kAXMenuBarAttribute) else { return [] }
        var labels: [Label] = []
        for item in children(bar) {
            for menu in children(item) {
                for entry in children(menu) where Date() < deadline && labels.count < Meeting.maxLabels {
                    if let title = string(entry, kAXTitleAttribute), !title.isEmpty {
                        labels.append(Label(text: title, element: entry))
                    }
                }
            }
        }
        return labels
    }

    /// A window's buttons: title and description of each, depth first, bounded. A checkbox also gives
    /// its on/off value (Discord's Mute and Deafen switches, security.md 5.20).
    private static func buttonLabels(_ window: AXUIElement, until deadline: Date,
                                     menuItems: Bool = true) -> [Label] {
        var labels: [Label] = []
        var stack: [(AXUIElement, Int)] = [(window, 0)]
        var visited = 0
        while let (node, depth) = stack.popLast(), visited < maxNodes, labels.count < Meeting.maxLabels,
              Date() < deadline {
            visited += 1
            if let role = string(node, kAXRoleAttribute), roles.contains(role),
               menuItems || role != kAXMenuItemRole {
                let checked = role == kAXCheckBoxRole ? bool(node, kAXValueAttribute) : nil
                for attribute in [kAXDescriptionAttribute, kAXTitleAttribute] {
                    if let text = string(node, attribute), !text.isEmpty {
                        labels.append(Label(text: text, element: node, checked: checked))
                    }
                }
            }
            guard depth < maxDepth else { continue }
            for child in children(node).reversed() { stack.append((child, depth + 1)) }
        }
        return labels
    }

    private static func windows(_ app: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let list = value as? [AXUIElement] else { return [] }
        return list.prefix(32).map(element)
    }

    private static func children(_ node: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node, kAXChildrenAttribute as CFString, &value) == .success,
              let list = value as? [AXUIElement] else { return [] }
        return list.prefix(500).map(element)
    }

    private static func elementAttribute(_ node: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node, attribute as CFString, &value) == .success, let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return element(value as! AXUIElement)
    }

    /// Every element gets the short timeout; elements do not inherit it from the app's element.
    private static func element(_ element: AXUIElement) -> AXUIElement {
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        return element
    }

    /// A checkbox value: 0 off, 1 on; anything else (2 = mixed, not a number) is nil.
    private static func bool(_ element: AXUIElement, _ attribute: String) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let number = value as? NSNumber else { return nil }
        switch number.intValue {
        case 0: return false
        case 1: return true
        default: return nil
        }
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }
}
