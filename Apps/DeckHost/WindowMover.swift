import AppKit
import ApplicationServices
import DeckCore

/// Moves an app's windows to another display with the Accessibility API (security.md 5.1).
/// Only standard, not minimized, not full-screen windows of that one app are touched.
enum WindowMover {
    /// Returns true if at least one window moved.
    static func move(pid: pid_t, to target: DisplayInfo, displays: [DisplayInfo]) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let app = AXUIElementCreateApplication(pid)
        var moved = false
        for window in windows(of: app) {
            guard let frame = frame(of: window) else { continue }
            let source = WindowPlacement.displayIndex(of: frame, in: displays.map(\.frame)).map { displays[$0].frame }
            let new = WindowPlacement.moved(frame, from: source, to: target.frame)
            // Position, size, position again: a window may refuse a size that does not fit
            // where it still is.
            set(window, position: new)
            set(window, size: new)
            set(window, position: new)
            moved = true
        }
        return moved
    }

    /// True once the app has a window that `move` would touch (used after launching it).
    static func hasMovableWindow(pid: pid_t) -> Bool {
        !windows(of: AXUIElementCreateApplication(pid)).isEmpty
    }

    private static func windows(of app: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let list = value as? [AXUIElement] else { return [] }
        return list.filter { w in
            string(w, kAXSubroleAttribute) == (kAXStandardWindowSubrole as String)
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

    private static func set(_ window: AXUIElement, position r: Rect) {
        var point = CGPoint(x: r.x, y: r.y)
        guard let value = AXValueCreate(.cgPoint, &point) else { return }
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
    }

    private static func set(_ window: AXUIElement, size r: Rect) {
        var size = CGSize(width: r.width, height: r.height)
        guard let value = AXValueCreate(.cgSize, &size) else { return }
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value)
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
