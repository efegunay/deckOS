import Foundation

/// Bookkeeping for long-running actions on the host (Apple Shortcuts, "confirm on Mac"
/// prompts): a control whose action is still running ignores new presses, and at most
/// `maxConcurrent` run at once (security.md K8). Not thread-safe: use from one queue.
public struct RunningActions: Equatable, Sendable {
    /// K8: at most 4 script-like actions at once.
    public static let defaultMaxConcurrent = 4
    /// K8: a script-like action runs at most 30 s, then it is stopped.
    public static let timeoutSeconds: Double = 30

    public let maxConcurrent: Int
    public private(set) var running: Set<String> = []

    public init(maxConcurrent: Int = RunningActions.defaultMaxConcurrent) {
        self.maxConcurrent = maxConcurrent
    }

    /// Marks `controlID` as running. False (and nothing changes) if it already runs or the
    /// limit is reached; the press is then ignored.
    public mutating func begin(_ controlID: String) -> Bool {
        guard !running.contains(controlID), running.count < maxConcurrent else { return false }
        running.insert(controlID)
        return true
    }

    public mutating func end(_ controlID: String) {
        running.remove(controlID)
    }

    public func isRunning(_ controlID: String) -> Bool { running.contains(controlID) }
}
