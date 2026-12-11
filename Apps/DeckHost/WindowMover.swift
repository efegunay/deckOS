import AppKit
import ApplicationServices
import DeckCore

/// Moves an app's windows to another display with the Accessibility API (security.md 5.1).
/// Only standard, not minimized, not full-screen windows of that one app are touched.
///
/// Accessibility calls block until the target app answers, and a hung app answers late or never
/// (the default wait is about 6 s per call). So every call runs on one background queue, each
/// element waits at most `messagingTimeout`, a whole move stops after `budget`, and while one move
/// runs the next is refused instead of queued (security.md K8). The main queue, and with it every
/// other key, never waits for another app.
enum WindowMover {
    enum Outcome: Equatable {
        /// At least one window moved.
        case moved
        /// The app has no window that `run` would touch (yet).
        case noWindow
        /// Windows were found but none moved (refused, timed out or the budget ran out).
        case failed
        /// Another move still runs; nothing was tried.
        case busy
    }

    /// Longest wait for one Accessibility call to one app (seconds).
    static let messagingTimeout: Float = 0.5
    /// Longest time one move may take before the rest of its windows are skipped (seconds).
    static let budget: TimeInterval = 2

    private static let queue = DispatchQueue(label: "com.efegunay.deckos.host.windows", qos: .userInitiated)
    /// Main queue only.
    private static var busy = false

    /// Moves the app's windows to `target` on a background queue and calls `completion` on the
    /// main queue. Call from the main queue.
    static func run(pid: pid_t, to target: DisplayInfo, displays: [DisplayInfo],
                    completion: @escaping (Outcome) -> Void) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard AXIsProcessTrusted() else { return completion(.failed) }
        guard !busy else { return completion(.busy) }
        busy = true
        queue.async {
            let outcome = move(pid: pid, to: target, displays: displays)
            DispatchQueue.main.async {
                busy = false
                completion(outcome)
            }
        }
    }

    /// Background queue only.
    private static func move(pid: pid_t, to target: DisplayInfo, displays: [DisplayInfo]) -> Outcome {
        let deadline = Date().addingTimeInterval(budget)
        let app = element(AXUIElementCreateApplication(pid))
        let found = windows(of: app, until: deadline)
        guard !found.isEmpty else { return .noWindow }
        var moved = false
        for window in found {
            guard Date() < deadline else { break }
            guard let frame = frame(of: window) else { continue }
            let source = WindowPlacement.displayIndex(of: frame, in: displays.map(\.frame)).map { displays[$0].frame }
            let new = WindowPlacement.moved(frame, from: source, to: target.frame)
            // Position, size, position again: a window may refuse a size that does not fit
            // where it still is.
            guard set(window, position: new) else { continue }
            moved = true
            guard Date() < deadline else { break }
            _ = set(window, size: new)
            _ = set(window, position: new)
        }
        return moved ? .moved : .failed
    }

    /// Every element gets the short timeout; elements do not inherit it from the app's element.
    private static func element(_ element: AXUIElement) -> AXUIElement {
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        return element
    }

    /// Windows checked after `deadline` are left out, so finding them stays inside the budget.
    private static func windows(of app: AXUIElement, until deadline: Date) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let list = value as? [AXUIElement] else { return [] }
        return list.map(element).filter { w in
            Date() < deadline
                && string(w, kAXSubroleAttribute) == (kAXStandardWindowSubrole as String)
                && bool(w, kAXMinimizedAttribute) != true
                && bool(w, "AXFullScreen") != true
        }
    }

    private static func frame(of window: AXUIElement) -> Rect? {
        var p: CFTypeRef?, s: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &p) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &s) == .success,
              let pv = p, let sv = s, CFGetTypeID(pv) == AXValueGetTypeID(), CFGetTypeID(sv) == AXValueGetTypeID()
        else { return nil }
        var point = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(pv as! AXValue, .cgPoint, &point), AXValueGetValue(sv as! AXValue, .cgSize, &size)
        else { return nil }
        return Rect(x: point.x, y: point.y, width: size.width, height: size.height)
    }

    private static func set(_ window: AXUIElement, position r: Rect) -> Bool {
        var point = CGPoint(x: r.x, y: r.y)
        guard let value = AXValueCreate(.cgPoint, &point) else { return false }
        return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value) == .success
    }

    private static func set(_ window: AXUIElement, size r: Rect) -> Bool {
        var size = CGSize(width: r.width, height: r.height)
        guard let value = AXValueCreate(.cgSize, &size) else { return false }
        return AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value) == .success
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private static func bool(_ element: AXUIElement, _ attribute: String) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return (value as? NSNumber)?.boolValue
    }
}
