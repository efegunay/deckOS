import Foundation

/// Final Cut Pro's default command set (security.md 5.22). The remote chooses a slot,
/// never a key code, modifier, application target, or repeat count.
public enum FinalCutKey: String, CaseIterable, Sendable {
    case blade, undo, trimStart, trimEnd, delete, selectClip, snapping, disableClip
    case setIn, setOut, marker, loop, previousMarker, nextMarker
    case zoomIn, zoomOut, zoomToFit
    case previousEdit, nextEdit, reverse, stop, play, forward, previousFrame, nextFrame, backTen, forwardTen
    case forwardHalfSpeed, reverseHalfSpeed
    case focusBrowser, focusTimeline, previousBrowserClip, nextBrowserClip, goToBeginning
    case selectClipRange, clearRange, append, playSelection, skimming
    case selectLeftEdge, selectRightEdge, selectBothEdges, nudgeLeft, nudgeRight

    public var title: String {
        switch self {
        case .blade: "Blade"
        case .undo: "Undo"
        case .trimStart: "Trim Start"
        case .trimEnd: "Trim End"
        case .delete: "Delete"
        case .selectClip: "Select Clip"
        case .snapping: "Snapping"
        case .disableClip: "Disable Clip"
        case .setIn: "Set In"
        case .setOut: "Set Out"
        case .marker: "Add Marker"
        case .loop: "Loop"
        case .previousMarker: "Previous Marker"
        case .nextMarker: "Next Marker"
        case .zoomIn: "Zoom In"
        case .zoomOut: "Zoom Out"
        case .zoomToFit: "Zoom to Fit"
        case .previousEdit: "Previous Edit"
        case .nextEdit: "Next Edit"
        case .reverse: "Play Reverse"
        case .stop: "Stop"
        case .play: "Play/Pause"
        case .forward: "Play Forward"
        case .previousFrame: "Previous Frame"
        case .nextFrame: "Next Frame"
        case .backTen: "Back 10 Frames"
        case .forwardTen: "Forward 10 Frames"
        case .forwardHalfSpeed: "Play Forward at Half Speed"
        case .reverseHalfSpeed: "Play Reverse at Half Speed"
        case .focusBrowser: "Browser"
        case .focusTimeline: "Timeline"
        case .previousBrowserClip: "Previous Browser Clip"
        case .nextBrowserClip: "Next Browser Clip"
        case .goToBeginning: "Go to Beginning"
        case .selectClipRange: "Select Clip Range"
        case .clearRange: "Clear Ranges"
        case .append: "Append to Timeline"
        case .playSelection: "Play Selection"
        case .skimming: "Toggle Skimming"
        case .selectLeftEdge: "Select Left Edge"
        case .selectRightEdge: "Select Right Edge"
        case .selectBothEdges: "Select Both Edges"
        case .nudgeLeft: "Nudge Left 1 Frame"
        case .nudgeRight: "Nudge Right 1 Frame"
        }
    }

    public var shortcut: KeyboardShortcut {
        let binding: (Int, Set<KeyboardShortcut.Modifier>) = switch self {
        case .blade: (11, [.command])
        case .undo: (6, [.command])
        case .trimStart: (33, [.option])
        case .trimEnd: (30, [.option])
        case .delete: (51, [])
        case .selectClip: (8, [])
        case .snapping: (45, [])
        case .disableClip: (9, [])
        case .setIn: (34, [])
        case .setOut: (31, [])
        case .marker: (46, [])
        case .loop: (37, [.command])
        case .previousMarker: (41, [.control])
        case .nextMarker: (39, [.control])
        case .zoomIn: (24, [.command])
        case .zoomOut: (27, [.command])
        case .zoomToFit: (6, [.shift])
        case .previousEdit: (41, [])
        case .nextEdit: (39, [])
        case .reverse: (38, [])
        case .stop: (40, [])
        case .play: (49, [])
        case .forward: (37, [])
        case .previousFrame: (123, [])
        case .nextFrame: (124, [])
        case .backTen: (123, [.shift])
        case .forwardTen: (124, [.shift])
        case .forwardHalfSpeed: (37, [.option])
        case .reverseHalfSpeed: (38, [.option])
        case .focusBrowser: (18, [.command])
        case .focusTimeline: (19, [.command])
        case .previousBrowserClip: (126, [])
        case .nextBrowserClip: (125, [])
        case .goToBeginning: (115, [.function])
        case .selectClipRange: (7, [])
        case .clearRange: (7, [.option])
        case .append: (14, [])
        case .playSelection: (44, [])
        case .skimming: (1, [])
        case .selectLeftEdge: (33, [])
        case .selectRightEdge: (30, [])
        case .selectBothEdges: (42, [])
        case .nudgeLeft: (43, [])
        case .nudgeRight: (47, [])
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

/// Converts horizontal drags on the bottom jog strip into bounded, discrete key presses.
/// Base drags jump 10 frames per detent; dragging upward expands the strip 1:1 and enters
/// single-frame fine precision once `precisionScale` reaches `finePrecisionThreshold`.
/// Dragging below the start point keeps the base height without shifting the anchor.
public struct FinalCutJogStrip: Sendable {
    public static let finePrecisionThreshold = 1.5
    private static let baseDetent = 12.0
    private static let rateLimit = 1.0 / 15
    private var lastX: Double
    private var sampleTime: Double
    private var sentTime: Double?
    private var travel = 0.0

    public init(x: Double, now: Double) {
        lastX = x
        sampleTime = now
    }

    public static func isFineMode(precisionScale: Double) -> Bool {
        precisionScale.isFinite && precisionScale >= finePrecisionThreshold
    }

    public mutating func move(x: Double, now: Double, precisionScale: Double) -> FinalCutKey? {
        guard x.isFinite, now.isFinite, precisionScale.isFinite, precisionScale >= 1.0,
              now > sampleTime else { return nil }
        let dx = x - lastX
        lastX = x
        sampleTime = now
        travel += dx
        let detent = Self.baseDetent * precisionScale
        guard abs(travel) >= detent,
              sentTime.map({ now - $0 >= Self.rateLimit }) ?? true else { return nil }
        let forward = travel > 0
        travel.formTruncatingRemainder(dividingBy: detent)
        sentTime = now
        if Self.isFineMode(precisionScale: precisionScale) {
            return forward ? .nextFrame : .previousFrame
        }
        return forward ? .forwardTen : .backTen
    }

    /// Computes strip height in a fixed coordinate space (smaller `y` is higher on screen).
    public static func expandedHeight(baseHeight: Double, maxHeight: Double,
                                      startY: Double, currentY: Double) -> Double {
        guard baseHeight.isFinite, maxHeight.isFinite, startY.isFinite, currentY.isFinite else {
            return max(0, baseHeight)
        }
        let upperBound = max(baseHeight, maxHeight)
        let upward = max(0, startY - currentY)
        return min(upperBound, baseHeight + upward)
    }

    public static func precisionScale(height: Double, baseHeight: Double) -> Double {
        guard height.isFinite, baseHeight.isFinite, baseHeight > 0 else { return 1.0 }
        return max(1.0, height / baseHeight)
    }
}

/// Converts upward drag from a forward/reverse shuttle button into Final Cut Pro's J / K / L
/// shuttle speeds (`1...6` for 1x..32x) and stops playback on release (security.md 5.22).
public struct FinalCutShuttle: Sendable {
    public enum Direction: Int, Sendable {
        case reverse = -1
        case forward = 1

        var key: FinalCutKey {
            self == .forward ? .forward : .reverse
        }

        var halfSpeedKey: FinalCutKey {
            self == .forward ? .forwardHalfSpeed : .reverseHalfSpeed
        }
    }

    public static let maxLevel = 6
    private static let stepHeight = 26.0
    private static let halfSpeedDrop = 18.0
    private static let hysteresis = 6.0
    private static let rateLimit = 1.0 / 15

    public let direction: Direction
    public let anchorY: Double
    public private(set) var level = 0
    public private(set) var isHalfSpeed = false
    private let supportsHalfSpeed: Bool
    private let allowHalfSpeedSelection: Bool
    private var sentTime: Double?

    public init(direction: Direction, anchorY: Double, supportsHalfSpeed: Bool = false,
                allowHalfSpeedSelection: Bool = false) {
        self.direction = direction
        self.anchorY = anchorY
        self.supportsHalfSpeed = supportsHalfSpeed
        self.allowHalfSpeedSelection = allowHalfSpeedSelection
    }

    public static func speedMultiplier(forLevel level: Int) -> Int {
        let clamped = min(abs(level), maxLevel)
        guard clamped > 0 else { return 0 }
        return 1 << (clamped - 1)
    }

    public mutating func move(y: Double, now: Double) -> [FinalCutKey] {
        guard y.isFinite, anchorY.isFinite, now.isFinite else { return [] }
        let wantsHalfSpeed = allowHalfSpeedSelection && supportsHalfSpeed && (y - anchorY) >= Self.halfSpeedDrop
        if wantsHalfSpeed {
            guard !isHalfSpeed || level != 1 else { return [] }
            if level != 0, let sentTime, now - sentTime < Self.rateLimit {
                return []
            }
            isHalfSpeed = true
            level = 1
            sentTime = now
            return [direction.halfSpeedKey]
        }

        let target = targetLevel(forUpward: max(0, anchorY - y))
        if isHalfSpeed {
            if (y - anchorY) >= Self.halfSpeedDrop - Self.hysteresis && target == 1 {
                return []
            }
            if let sentTime, now - sentTime < Self.rateLimit {
                return []
            }
            isHalfSpeed = false
            level = target
            sentTime = now
            return Array(repeating: direction.key, count: target)
        }

        guard target != level else { return [] }
        if level != 0, let sentTime, now - sentTime < Self.rateLimit {
            return []
        }
        let keys = transitionKeys(to: target)
        level = target
        sentTime = now
        return keys
    }

    public mutating func stop() -> [FinalCutKey] {
        guard level != 0 else { return [] }
        level = 0
        isHalfSpeed = false
        return [.stop]
    }

    private func targetLevel(forUpward upward: Double) -> Int {
        let raw = min(Self.maxLevel, 1 + Int(upward / Self.stepHeight))
        if level > 0, raw < level {
            var kept = level
            while kept > raw {
                let threshold = Double(kept - 1) * Self.stepHeight
                if upward >= threshold - Self.hysteresis {
                    return kept
                }
                kept -= 1
            }
        }
        return raw
    }

    private func transitionKeys(to target: Int) -> [FinalCutKey] {
        let key = direction.key
        if level == 0 {
            return Array(repeating: key, count: target)
        }
        if target > level {
            return Array(repeating: key, count: target - level)
        }
        // Start from half speed in the same direction, then double it with each ordinary tap.
        let reset: FinalCutKey = supportsHalfSpeed ? direction.halfSpeedKey : .stop
        return [reset] + Array(repeating: key, count: target)
    }
}
