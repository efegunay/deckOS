import AppKit
import DeckCore
import Foundation

/// Keeps DeckCore's `DesktopState` in step with the Mac: regular (Dock) apps and connected
/// displays (protocol.md 7.5, security.md 5.1). Main queue only.
final class DesktopMonitor {
    /// Called on the main queue after the apps or displays changed.
    var onChange: (DesktopState) -> Void = { _ in }
    private var state = DesktopState()
    private var observers: [NSObjectProtocol] = []

    func start() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.refresh()
            })
        }
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                self?.refresh()
            })
        refresh()
    }

    private func refresh() {
        let new = DesktopState(apps: Self.apps(), displays: Self.displays())
        guard new != state else { return }
        state = new
        onChange(new)
    }

    /// Apps with a Dock icon, in launch order; DeckHost itself is a menu bar app and not listed.
    static func apps() -> [RunningApp] {
        let own = ProcessInfo.processInfo.processIdentifier
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !$0.isTerminated && $0.processIdentifier != own }
            .map { app in
                RunningApp(pid: app.processIdentifier, bundleID: app.bundleIdentifier,
                           name: app.localizedName ?? app.bundleIdentifier ?? "pid \(app.processIdentifier)")
            }
    }

    /// Connected displays left to right, usable area in Accessibility coordinates. A closed
    /// MacBook lid removes the built-in display from this list.
    static func displays() -> [DisplayInfo] {
        let screens = NSScreen.screens
        guard let primary = screens.first else { return [] }
        let primaryHeight = Double(primary.frame.height)
        return screens.compactMap { screen -> DisplayInfo? in
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            guard let number = screen.deviceDescription[key] as? NSNumber else { return nil }
            let id = CGDirectDisplayID(number.uint32Value)
            let f = screen.visibleFrame
            let frame = WindowPlacement.axRect(
                fromScreen: Rect(x: f.origin.x, y: f.origin.y, width: f.width, height: f.height),
                primaryHeight: primaryHeight)
            return DisplayInfo(id: id, name: screen.localizedName, isBuiltin: CGDisplayIsBuiltin(id) != 0,
                               frame: frame)
        }
        .sorted { $0.frame.x < $1.frame.x }
    }
}
