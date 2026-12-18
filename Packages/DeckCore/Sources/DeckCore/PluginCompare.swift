import Foundation

// Shared by every plug-in template (integrations-design.md "Plug-in templates"): compare and undo kept on the
// remote. The plug-in's own A/B and undo are not reachable through FL Studio's API, so the remote keeps copies of
// the template's 0...1 values and sends them back through the page's own controls (security.md K1: the host still
// decides which parameter each control is). Nothing here talks to the host.

/// One value the remote changed: the key's value before and after.
public struct PluginChange<Key: Hashable & Sendable>: Equatable, Sendable {
    public var key: Key
    public var old: Double
    public var new: Double

    public init(key: Key, old: Double, new: Double) {
        self.key = key
        self.old = old
        self.new = new
    }
}

/// Undo and redo of the changes made from this remote. Changes made on the Mac are not in it.
public struct PluginHistory<Key: Hashable & Sendable>: Equatable, Sendable {
    public static var limit: Int { 50 }
    public private(set) var undoStack: [[PluginChange<Key>]] = []
    public private(set) var redoStack: [[PluginChange<Key>]] = []

    public init() {}

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    /// One step: a drag, a pick, or an A/B switch (several keys at once). Unchanged values are dropped.
    public mutating func record(_ changes: [PluginChange<Key>]) {
        let real = changes.filter { abs($0.old - $0.new) > PluginSnapshot<Key>.tolerance }
        guard !real.isEmpty else { return }
        undoStack.append(real)
        if undoStack.count > Self.limit { undoStack.removeFirst(undoStack.count - Self.limit) }
        redoStack = []
    }

    /// The values to send to undo the last step, or nil.
    public mutating func undo() -> [Key: Double]? {
        guard let step = undoStack.popLast() else { return nil }
        redoStack.append(step)
        // Last change first, so a key changed twice ends at its first old value.
        var out: [Key: Double] = [:]
        for change in step.reversed() { out[change.key] = change.old }
        return out
    }

    /// The values to send to redo the last undone step, or nil.
    public mutating func redo() -> [Key: Double]? {
        guard let step = redoStack.popLast() else { return nil }
        undoStack.append(step)
        var out: [Key: Double] = [:]
        for change in step { out[change.key] = change.new }
        return out
    }

    public mutating func clear() {
        undoStack = []
        redoStack = []
    }
}

/// A copy of a template's values, by key.
public struct PluginSnapshot<Key: Hashable & Sendable>: Equatable, Sendable {
    /// Below this a 0...1 value counts as unchanged (a 14-bit step is 1/16383).
    public static var tolerance: Double { 0.5 / 16383 }

    public var values: [Key: Double]

    public init(_ values: [Key: Double]) { self.values = values }

    /// What to send so that `current` becomes this snapshot: only keys that differ. Keys the snapshot does not
    /// have are left as they are.
    public func writes(from current: [Key: Double]) -> [Key: Double] {
        values.filter { key, v in
            guard let now = current[key] else { return true }
            return abs(now - v) > Self.tolerance
        }
    }
}

/// A compare slot.
public enum PluginABSlot: Int, Hashable, Sendable { case a, b }

/// Two snapshots, A and B, like a plug-in's own compare. The active one follows the live values; switching
/// stores them in it and sends the other.
public struct PluginAB<Key: Hashable & Sendable>: Equatable, Sendable {
    public private(set) var active: PluginABSlot = .a
    public private(set) var stored: [PluginABSlot: PluginSnapshot<Key>] = [:]

    public init() {}

    /// Switch to `slot`. Returns what to send (empty when already there). The first switch to an empty slot
    /// copies the current values into it, so nothing changes until the user edits it.
    public mutating func switchTo(_ slot: PluginABSlot, current: [Key: Double]) -> [Key: Double] {
        guard slot != active else { return [:] }
        stored[active] = PluginSnapshot(current)
        active = slot
        guard let target = stored[slot] else {
            stored[slot] = PluginSnapshot(current)
            return [:]
        }
        return target.writes(from: current)
    }

    /// Copy the active slot's live values into the other one.
    public mutating func copyToOther(current: [Key: Double]) {
        stored[active == .a ? .b : .a] = PluginSnapshot(current)
    }

    /// The other slot holds something different from the live values.
    public func otherDiffers(current: [Key: Double]) -> Bool {
        guard let other = stored[active == .a ? .b : .a] else { return false }
        return !other.writes(from: current).isEmpty
    }
}

/// Musical note of a frequency (A4 = 440 Hz), for any frequency parameter (EQ bands, synth filters).
public enum PluginNote {
    static let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    /// "G7 -20¢": nearest note and how far off it is in cents (omitted when 0).
    public static func name(hz: Double) -> String {
        guard hz.isFinite, hz > 0 else { return "" }
        let midi = 69 + 12 * log2(hz / 440)
        let nearest = midi.rounded()
        let cents = Int(((midi - nearest) * 100).rounded())
        let n = Int(nearest)
        let name = names[((n % 12) + 12) % 12] + "\(Int((Double(n) / 12).rounded(.down)) - 1)"
        guard cents != 0 else { return name }
        return name + (cents > 0 ? " +\(cents)¢" : " −\(-cents)¢")
    }

    /// The nearest note's frequency.
    public static func snapped(hz: Double) -> Double {
        guard hz.isFinite, hz > 0 else { return hz }
        let midi = (69 + 12 * log2(hz / 440)).rounded()
        return 440 * pow(2, (midi - 69) / 12)
    }
}

/// A value field dragged sideways (any template's value field): the further the finger moves off the field, the
/// finer the change, like scrubbing a video on iOS.
public enum PluginScrub {
    /// Dragging across the whole field moves this much of 0...1.
    public static let span = 0.5
    /// The finest the drag gets.
    public static let finest = 0.1

    /// How much 0...1 moves for `dx` points across a field `width` wide, with the finger `offField` points above
    /// or below it.
    public static func delta(dx: Double, width: Double, offField: Double) -> Double {
        guard width > 0 else { return 0 }
        let fine = max(finest, 1 / (1 + abs(offField) / 60))
        return dx / width * span * fine
    }
}
