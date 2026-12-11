import Foundation

// Smart stacks (protocol.md 7.6 "Yığın"): keys on one page that share a slot. The iPad shows one
// of them and turns the stack on a vertical swipe; the Mac only learns of presses (K1). Turning
// is iPad-only and sends nothing.

/// The rules of a stack and which member is in front.
public struct SmartStack: Equatable, Sendable {
    public static let minMembers = 2
    public static let maxMembers = 6
    public static let maxName = 32
    /// After the last touch on a stack, a newly raised tile waits this long (seconds).
    public static let touchGrace: Double = 15

    /// Member control IDs in config order.
    public let members: [String]
    public private(set) var front: String
    /// Members whose `raise` is `true`, as last seen.
    private var raised: Set<String>
    /// Uptime of the last swipe or press on this stack.
    private var lastTouch: Double = -.infinity
    /// A rising edge that came within the touch grace: show it at `due` if still raised.
    private var pending: (id: String, due: Double)?

    /// Front: the first raised member in config order, else the first member.
    public init(members: [String], raised: Set<String>) {
        self.members = members
        self.raised = raised
        front = members.first { raised.contains($0) } ?? members.first ?? ""
    }

    public static func == (a: SmartStack, b: SmartStack) -> Bool {
        a.members == b.members && a.front == b.front && a.raised == b.raised && a.lastTouch == b.lastTouch
            && a.pending?.id == b.pending?.id && a.pending?.due == b.pending?.due
    }

    public var index: Int { members.firstIndex(of: front) ?? 0 }

    /// When `tick` has something to do, if anything.
    public var nextDue: Double? { pending?.due }

    /// A swipe: `step` 1 is the next member, -1 the previous. No wrap, like iPadOS.
    /// Returns true if the front changed.
    @discardableResult
    public mutating func turn(_ step: Int, now: Double) -> Bool {
        lastTouch = now
        pending = nil
        let next = index + step
        guard members.indices.contains(next) else { return false }
        front = members[next]
        return true
    }

    /// A press on the front tile (only delays automatic turns).
    public mutating func touched(now: Double) {
        lastTouch = now
        if let p = pending { pending = (p.id, max(p.due, now + Self.touchGrace)) }
    }

    /// New `raise` values. Only a rising edge turns the stack; a member that stops being raised
    /// stays in front. Returns true if the front changed.
    @discardableResult
    public mutating func update(raised new: Set<String>, now: Double) -> Bool {
        let rising = members.first { new.contains($0) && !raised.contains($0) }
        raised = new
        if let p = pending, !new.contains(p.id) { pending = nil }
        guard let rising else { return false }
        if now - lastTouch >= Self.touchGrace {
            pending = nil
            let changed = front != rising
            front = rising
            return changed
        }
        // Two edges within the grace: the earlier member in config order wins, as at start.
        if let p = pending, (members.firstIndex(of: p.id) ?? .max) < (members.firstIndex(of: rising) ?? .max) {
            return false
        }
        pending = (rising, lastTouch + Self.touchGrace)
        return false
    }

    /// Applies a waiting rising edge once its time came. Returns true if the front changed.
    @discardableResult
    public mutating func tick(now: Double) -> Bool {
        guard let p = pending, now >= p.due else { return false }
        pending = nil
        guard raised.contains(p.id), front != p.id else { return false }
        front = p.id
        return true
    }

    /// Letters, digits and `-`, 1 to 32 characters.
    public static func isValidName(_ name: String) -> Bool {
        (1...maxName).contains(name.count)
            && name.unicodeScalars.allSatisfy {
                ($0.isASCII && CharacterSet.alphanumerics.contains($0)) || $0 == "-"
            }
    }

    /// Stacks of one page, name → members in order, keeping only stacks that follow the rules.
    /// The host refuses a config with a broken stack; a remote draws such controls unstacked.
    public static func groups(in controls: [ControlLayout]) -> [(name: String, members: [ControlLayout])] {
        var order: [String] = []
        var byName: [String: [ControlLayout]] = [:]
        for c in controls {
            guard let name = c.stack else { continue }
            if byName[name] == nil { order.append(name) }
            byName[name, default: []].append(c)
        }
        return order.compactMap { name in
            let members = byName[name]!
            return isValid(name: name, members: members, page: controls) ? (name, members) : nil
        }
    }

    /// The first stack name on the page that breaks a rule, if any (config validation).
    public static func invalidStack(in controls: [ControlLayout]) -> String? {
        var seen: [String] = []
        for c in controls {
            guard let name = c.stack, !seen.contains(name) else { continue }
            seen.append(name)
            let members = controls.filter { $0.stack == name }
            if !isValid(name: name, members: members, page: controls) { return name }
        }
        return nil
    }

    private static func isValid(name: String, members: [ControlLayout], page: [ControlLayout]) -> Bool {
        guard isValidName(name), (minMembers...maxMembers).contains(members.count),
              let first = members.first else { return false }
        for m in members {
            guard m.kind == .key, m.col == first.col, m.row == first.row,
                  m.colSpan == first.colSpan, m.rowSpan == first.rowSpan else { return false }
        }
        // No other control may cover any cell of the stack's slot.
        return !page.contains { c in
            c.stack != name && c.col < first.col + first.colSpan && first.col < c.col + c.colSpan
                && c.row < first.row + first.rowSpan && first.row < c.row + c.rowSpan
        }
    }
}

/// The stacks of every page in a remote's view, kept across state patches.
public struct SmartStacks: Equatable, Sendable {
    /// Key: page ID and stack name.
    public private(set) var stacks: [StackKey: SmartStack] = [:]
    private var epoch = ""
    private var layoutRevision = -1
    private var revision = Int.max

    public struct StackKey: Hashable, Sendable {
        public var pageID: String
        public var name: String
        public init(pageID: String, name: String) {
            self.pageID = pageID
            self.name = name
        }
    }

    public init() {}

    /// A new view from the connection. A snapshot (new epoch or layout, or the revision
    /// starting again at 1: patches and `page.show` always raise it, protocol.md 7.2) puts
    /// every stack's raised or first tile in front; a patch only applies rising edges.
    /// Returns true if any front changed.
    @discardableResult
    public mutating func update(_ view: RemoteViewState, now: Double) -> Bool {
        let fresh = view.epoch != epoch || view.layoutRevision != layoutRevision || view.revision <= revision
        epoch = view.epoch
        layoutRevision = view.layoutRevision
        revision = view.revision
        func raised(_ ids: [String]) -> Set<String> { Set(ids.filter { view.states[$0]?.raise == true }) }
        if fresh {
            let old = stacks
            stacks = [:]
            for page in view.layout.pages {
                for g in SmartStack.groups(in: page.controls) {
                    let ids = g.members.map(\.controlID)
                    stacks[StackKey(pageID: page.pageID, name: g.name)] =
                        SmartStack(members: ids, raised: raised(ids))
                }
            }
            return old != stacks
        }
        var changed = false
        for key in stacks.keys {
            if stacks[key]!.update(raised: raised(stacks[key]!.members), now: now) { changed = true }
        }
        return changed
    }

    public mutating func turn(_ key: StackKey, _ step: Int, now: Double) -> Bool {
        stacks[key]?.turn(step, now: now) ?? false
    }

    public mutating func touched(_ key: StackKey, now: Double) {
        stacks[key]?.touched(now: now)
    }

    @discardableResult
    public mutating func tick(now: Double) -> Bool {
        var changed = false
        for key in stacks.keys where stacks[key]!.tick(now: now) { changed = true }
        return changed
    }

    public var nextDue: Double? { stacks.values.compactMap(\.nextDue).min() }

    /// The stack a control belongs to on a page, if any.
    public func key(of controlID: String, pageID: String) -> StackKey? {
        stacks.first { $0.key.pageID == pageID && $0.value.members.contains(controlID) }?.key
    }
}

/// Classifies one touch on a stacked tile so a swipe never sends a press (protocol.md 7.6
/// "Yığın"): lifted after moving less than 10 pt = tap (`down` + `up`); held 0.3 s without
/// moving 10 pt = hold (`down`, then `up` on lift); moved 10 pt within 0.3 s = swipe, no input.
/// `down` carries the touch's start time, so long-press timing does not change.
public struct StackTouch: Equatable, Sendable {
    public static let slop: Double = 10
    public static let holdDelay: Double = 0.3

    public enum Direction: Equatable, Sendable { case up, down, left, right }

    public enum Output: Equatable, Sendable {
        case down(t: Double)
        case up
        case swipe(Direction)
    }

    private enum Phase: Equatable, Sendable { case pending, holding, swiping, ended }

    public let start: Double
    private var phase = Phase.pending

    public init(start: Double) { self.start = start }

    public var isHolding: Bool { phase == .holding }
    public var isSwipe: Bool { phase == .swiping }

    /// The finger moved; `dx`, `dy` from the touch start.
    public mutating func move(dx: Double, dy: Double, now: Double) -> [Output] {
        let out = tick(now: now)
        if phase == .pending, (dx * dx + dy * dy).squareRoot() > Self.slop { phase = .swiping }
        return out
    }

    /// Time passed with no move; the iPad calls this 0.3 s after the touch began.
    public mutating func tick(now: Double) -> [Output] {
        guard phase == .pending, now - start >= Self.holdDelay else { return [] }
        phase = .holding
        return [.down(t: start)]
    }

    /// The finger lifted.
    public mutating func end(dx: Double, dy: Double, now: Double) -> [Output] {
        // A fast flick may end before any move event.
        if phase == .pending, now - start < Self.holdDelay, (dx * dx + dy * dy).squareRoot() > Self.slop {
            phase = .swiping
        }
        defer { phase = .ended }
        switch phase {
        case .pending: return [.down(t: start), .up]
        case .holding: return [.up]
        case .swiping:
            if abs(dy) >= abs(dx) { return [.swipe(dy < 0 ? .up : .down)] }
            return [.swipe(dx < 0 ? .left : .right)]
        case .ended: return []
        }
    }
}
