import Foundation

/// Final Cut Pro's default command set (security.md 5.21). The remote chooses a slot,
/// never a key code, modifier, application target, or repeat count.
public enum FinalCutKey: String, CaseIterable, Sendable {
    case blade, undo, setIn, setOut, marker, loop, previousMarker, nextMarker
    case previousEdit, nextEdit, reverse, play, forward, previousFrame, nextFrame, backTen, forwardTen

    public var title: String {
        switch self {
        case .blade: "Blade"
        case .undo: "Undo"
        case .setIn: "Set In"
        case .setOut: "Set Out"
        case .marker: "Add Marker"
        case .loop: "Loop"
        case .previousMarker: "Previous Marker"
        case .nextMarker: "Next Marker"
        case .previousEdit: "Previous Edit"
        case .nextEdit: "Next Edit"
        case .reverse: "Play Reverse"
        case .play: "Play/Pause"
        case .forward: "Play Forward"
        case .previousFrame: "Previous Frame"
        case .nextFrame: "Next Frame"
        case .backTen: "Back 10 Frames"
        case .forwardTen: "Forward 10 Frames"
        }
    }

    public var shortcut: KeyboardShortcut {
        let binding: (Int, Set<KeyboardShortcut.Modifier>) = switch self {
        case .blade: (11, [.command])
        case .undo: (6, [.command])
        case .setIn: (34, [])
        case .setOut: (31, [])
        case .marker: (46, [])
        case .loop: (37, [.command])
        case .previousMarker: (41, [.control])
        case .nextMarker: (39, [.control])
        case .previousEdit: (41, [])
        case .nextEdit: (39, [])
        case .reverse: (38, [])
        case .play: (49, [])
        case .forward: (37, [])
        case .previousFrame: (123, [])
        case .nextFrame: (124, [])
        case .backTen: (123, [.shift])
        case .forwardTen: (124, [.shift])
        }
        return KeyboardShortcut(keyCode: binding.0, modifiers: binding.1)
    }
}

public enum FinalCut {
    public static let appName = "Final Cut Pro"
    public static let bundleIDs = ["com.apple.FinalCut", "com.apple.FinalCutApp"]
}

extension HostCore {
    func finalCutControl(_ key: FinalCutKey) -> DynamicControl {
        let permitted = grantedPermissions.contains(.accessibility)
        let front = frontmostBundleID.map(FinalCut.bundleIDs.contains) ?? false
        let enabled = permitted && front && supportedActions.contains(.keyboardShortcut)
        let badge = !permitted ? "Permission needed" : !front ? "Open Final Cut Pro on the Mac" : nil
        return DynamicControl(state: ControlState(title: key.title, badge: badge, enabled: enabled),
                              behavior: .finalCut(key))
    }
}

/// Converts one turn of the iPad's jog control into bounded, discrete key presses.
public struct FinalCutJog {
    private static let detent = Double.pi / 30
    private var angle: Double
    private var sampleTime: Double
    private var sentTime: Double?
    private var travel = 0.0

    public init(angle: Double, now: Double) {
        self.angle = angle
        sampleTime = now
    }

    public mutating func move(angle: Double, now: Double) -> FinalCutKey? {
        guard angle.isFinite, now.isFinite, now > sampleTime else { return nil }
        var delta = angle - self.angle
        if delta > .pi { delta -= 2 * .pi }
        if delta < -.pi { delta += 2 * .pi }
        let speed = abs(delta) / max(0.008, now - sampleTime)
        self.angle = angle
        sampleTime = now
        travel += delta
        guard abs(travel) >= Self.detent,
              sentTime.map({ now - $0 >= 1.0 / 15 }) ?? true else { return nil }
        let forward = travel > 0
        travel.formTruncatingRemainder(dividingBy: Self.detent)
        sentTime = now
        if speed > 18 { return forward ? .forwardTen : .backTen }
        return forward ? .nextFrame : .previousFrame
    }
}
