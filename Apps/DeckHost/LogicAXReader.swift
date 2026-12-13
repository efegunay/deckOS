import ApplicationServices
import AppKit
import DeckCore

/// A bounded, read-only view of Logic's Mixer (security.md 5.13).
final class LogicAXReader {
    private let queue = DispatchQueue(label: "com.efegunay.deckos.host.logic-ax", qos: .utility)

    /// DeckHost schedules only one scan at a time. The start time lets it reject a dB sample
    /// taken around a local fader move, even if the scan finishes after the move.
    func read(pid: pid_t, completion: @escaping (LogicAXSnapshot?, Double) -> Void) {
        queue.async {
            let started = ProcessInfo.processInfo.systemUptime
            let result = Self.snapshot(pid: pid, started: started)
            DispatchQueue.main.async { completion(result, started) }
        }
    }

    private static func snapshot(pid: pid_t, started: Double) -> LogicAXSnapshot? {
        guard AXIsProcessTrusted(), let process = NSRunningApplication(processIdentifier: pid),
              !process.isTerminated, LogicPro.bundleIDs.contains(process.bundleIdentifier ?? "") else { return nil }

        let scan = Scan(deadline: started + 0.75)
        let app = AXUIElementCreateApplication(pid)
        let windowList = scan.elements(app, kAXWindowsAttribute, limit: 16)
            .filter { (scan.value($0, kAXMinimizedAttribute) as? Bool) != true }
        let main = scan.element(app, kAXMainWindowAttribute)
        let windows = windowList.sorted { lhs, rhs in
            guard let main else { return false }
            return CFEqual(lhs, main) && !CFEqual(rhs, main)
        }

        guard let (window, mixer) = scan.find(in: windows, depth: 12, matching: {
            $0.role == "AXLayoutArea" && $0.isNamed("Mixer")
        }) else { return nil }
        let strips = scan.strips(in: mixer)
        guard !scan.exhausted else { return nil }

        let otherWindows = windows.filter { !CFEqual($0, window) }
        let transport = scan.transport(in: window) ??
            scan.detachedTransport(for: window, otherWindows: otherWindows)
        return LogicAXSnapshot(strips: strips, tempo: transport?.tempo, signature: transport?.signature)
    }

    private struct Fields {
        let role: String?
        let title: String?
        let description: String?

        func isNamed(_ name: String) -> Bool { title == name || description == name }
        var isSwitch: Bool { role == kAXButtonRole || role == kAXCheckBoxRole || role == "AXSwitch" }
    }

    private final class Scan {
        let deadline: Double
        private var calls = 0
        private(set) var exhausted = false

        init(deadline: Double) { self.deadline = deadline }

        /// Bounds all cross-process calls, including on a repeating or unusually wide tree.
        private func canRead(_ node: AXUIElement) -> Bool {
            guard calls < 3_000, ProcessInfo.processInfo.systemUptime < deadline else {
                exhausted = true
                return false
            }
            calls += 1
            // The timeout is per element. Setting it on the application does not
            // cover its children, and a process-wide setting would affect other features.
            return AXUIElementSetMessagingTimeout(node, 0.5) == .success
        }

        func value(_ node: AXUIElement, _ attribute: String) -> CFTypeRef? {
            guard canRead(node) else { return nil }
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(node, attribute as CFString, &value) == .success else { return nil }
            return value
        }

        func element(_ node: AXUIElement, _ attribute: String) -> AXUIElement? {
            guard let value = value(node, attribute), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
            return (value as! AXUIElement)
        }

        func elements(_ node: AXUIElement, _ attribute: String, limit: Int) -> [AXUIElement] {
            guard canRead(node) else { return [] }
            var list: CFArray?
            guard AXUIElementCopyAttributeValues(node, attribute as CFString, 0, limit, &list) == .success,
                  let list else { return [] }
            return (list as? [AXUIElement]) ?? []
        }

        private func children(_ node: AXUIElement, limit: Int = 96) -> [AXUIElement] {
            elements(node, kAXChildrenAttribute, limit: limit)
        }

        private func text(_ value: CFTypeRef?) -> String? {
            guard let value, CFGetTypeID(value) == CFStringGetTypeID() else { return nil }
            let string = value as! CFString
            guard CFStringGetLength(string) <= 512 else { return nil }
            return string as String
        }

        private func fields(_ node: AXUIElement) -> Fields {
            let attributes = [kAXRoleAttribute, kAXTitleAttribute, kAXDescriptionAttribute]
            var values: CFArray?
            guard canRead(node),
                  AXUIElementCopyMultipleAttributeValues(node, attributes as CFArray, [], &values) == .success,
                  let list = values as? [AnyObject], list.count == attributes.count else {
                return Fields(role: nil, title: nil, description: nil)
            }
            return Fields(role: text(list[0]), title: text(list[1]), description: text(list[2]))
        }

        /// Search the top levels of the window first, rather than the contents of every editor.
        func find(in roots: [AXUIElement], depth: Int, matching: (Fields) -> Bool)
            -> (root: AXUIElement, node: AXUIElement)? {
            var level = roots.map { ($0, $0) }
            for levelNumber in 0...depth {
                var next: [(AXUIElement, AXUIElement)] = []
                for (root, node) in level {
                    let info = fields(node)
                    if exhausted { return nil }
                    if matching(info) { return (root, node) }
                    if levelNumber < depth, next.count < 384 {
                        next += children(node, limit: min(96, 384 - next.count)).map { (root, $0) }
                    }
                }
                level = next
            }
            return nil
        }

        func strips(in mixer: AXUIElement) -> [LogicAXStrip] {
            // Keep the Mixer's child order. Enter only layout wrappers and never descend
            // into a strip's plug-in editors, menus or controls after reading it.
            var stack = children(mixer, limit: LogicAccessibility.maxStrips).reversed()
                .map { ($0, 1) }
            var strips: [LogicAXStrip] = []
            while let (node, depth) = stack.popLast(), !exhausted, strips.count < LogicAccessibility.maxStrips {
                let info = fields(node)
                if info.role == "AXLayoutItem",
                   text(value(node, kAXRoleDescriptionAttribute)) == "channel strip group" {
                    strips.append(strip(node, description: info.description))
                } else if depth < 6, info.role == "AXLayoutArea" || info.role == "AXLayoutItem"
                            || info.role == kAXGroupRole || info.role == kAXScrollAreaRole {
                    stack += children(node, limit: LogicAccessibility.maxStrips).reversed().map { ($0, depth + 1) }
                }
            }
            return strips
        }

        private func strip(_ node: AXUIElement, description: String?) -> LogicAXStrip {
            var name: String?
            var level: String?
            var levelField: String?
            var bounce = false
            var dim = false
            var stack = children(node, limit: 64).reversed().map { ($0, 1) }
            var visited = 0
            while let (child, depth) = stack.popLast(), !exhausted, visited < 64 {
                visited += 1
                let info = fields(child)
                if info.role == kAXTextFieldRole, info.isNamed("name") {
                    name = text(value(child, kAXValueAttribute))
                } else if info.role == kAXSliderRole, info.isNamed("volume fader") {
                    level = text(value(child, kAXValueDescriptionAttribute))
                } else if info.role == kAXTextFieldRole, let title = info.title,
                          title.hasPrefix("volume fader level, ") {
                    levelField = String(title.dropFirst("volume fader level, ".count))
                } else if info.isSwitch {
                    bounce = bounce || info.isNamed("bounce")
                    dim = dim || info.isNamed("dim")
                } else if depth < 3, info.role == kAXGroupRole || info.role == "AXLayoutItem" {
                    stack += children(child, limit: 64).reversed().map { ($0, depth + 1) }
                }
            }
            return LogicAXStrip(kind: dim ? .master : bounce ? .output : .track,
                                name: name ?? description ?? "", level: level ?? levelField)
        }

        func transport(in window: AXUIElement) -> (tempo: Double?, signature: String?)? {
            guard let toolbar = find(in: [window], depth: 3, matching: {
                $0.role == kAXToolbarRole && $0.isNamed("Control Bar")
            })?.node, let display = find(in: [toolbar], depth: 4, matching: {
                $0.role == kAXGroupRole && $0.isNamed("Transport Display")
            })?.node else { return nil }
            var tempo: Double?
            var signature: String?
            for node in children(display, limit: 32) {
                let info = fields(node)
                if info.role == kAXSliderRole, info.isNamed("Tempo") {
                    let raw = value(node, kAXValueAttribute)
                    if let raw, CFGetTypeID(raw) == CFNumberGetTypeID() {
                        tempo = (raw as? NSNumber)?.doubleValue
                    }
                } else if info.role == kAXPopUpButtonRole, info.isNamed("Time Signature") {
                    signature = text(value(node, kAXValueAttribute))
                }
            }
            return (tempo, signature)
        }

        /// A detached Mixer has no control bar. Match its project document if the UI identifies
        /// it; otherwise require exactly one visible window with a transport.
        func detachedTransport(for mixerWindow: AXUIElement, otherWindows: [AXUIElement])
            -> (tempo: Double?, signature: String?)? {
            let project = text(value(mixerWindow, kAXDocumentAttribute))
            var candidate: (tempo: Double?, signature: String?)?
            for window in otherWindows {
                if let project, !project.isEmpty,
                   text(value(window, kAXDocumentAttribute)) != project { continue }
                guard let transport = transport(in: window) else { continue }
                guard candidate == nil else { return nil }
                candidate = transport
            }
            return exhausted ? nil : candidate
        }
    }
}
