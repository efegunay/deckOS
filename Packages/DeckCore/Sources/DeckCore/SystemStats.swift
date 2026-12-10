import Foundation

// Mac stats tiles (protocol.md 7.6, security.md 5.8): CPU, GPU, memory and network, read on
// the Mac with public system calls (GPU from the IOKit registry). Numbers only reach the iPad.

/// Colour of a tile's chart (protocol.md 7.6 `tint`); a remote draws an unknown value orange.
public enum TileTint: String, Codable, Sendable, CaseIterable {
    case green, blue, orange, pink, purple

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = TileTint(rawValue: raw) ?? .orange
    }
}

/// CPU tick counters summed over all cores (`host_processor_info`).
public struct CPUTicks: Equatable, Sendable {
    public var user: UInt64
    public var system: UInt64
    public var idle: UInt64
    public var nice: UInt64

    public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }

    /// Busy share and user/system shares since `earlier`, each 0...1; nil if no ticks passed
    /// or a counter went back (wrapped or reset).
    public func usage(since earlier: CPUTicks) -> (busy: Double, user: Double, system: Double)? {
        guard user >= earlier.user, system >= earlier.system, idle >= earlier.idle, nice >= earlier.nice else {
            return nil
        }
        let u = Double(user - earlier.user + nice - earlier.nice)
        let s = Double(system - earlier.system)
        let total = u + s + Double(idle - earlier.idle)
        guard total > 0 else { return nil }
        return ((u + s) / total, u / total, s / total)
    }
}

/// Bytes in and out over all interfaces but loopback, 64-bit counters.
public struct NetworkBytes: Equatable, Sendable {
    public var received: UInt64
    public var sent: UInt64

    public init(received: UInt64, sent: UInt64) {
        self.received = received
        self.sent = sent
    }

    /// Bytes per second since `earlier`, `seconds` apart; nil if a counter went back
    /// (interface removed, counters reset) or no time passed.
    public func rate(since earlier: NetworkBytes, seconds: Double) -> (down: Double, up: Double)? {
        guard seconds > 0, received >= earlier.received, sent >= earlier.sent else { return nil }
        return (Double(received - earlier.received) / seconds, Double(sent - earlier.sent) / seconds)
    }
}

/// The last two minutes of Mac stats, sampled every `interval` seconds by DeckHost.
public struct SystemStats: Equatable, Sendable {
    public static let interval: Double = 2
    /// 60 samples, two minutes (protocol.md 7.6 `series`).
    public static let window = ControlState.maxSeries

    public private(set) var cpu: [Double] = []
    public private(set) var cpuUser: Double?
    public private(set) var cpuSystem: Double?
    /// Empty until a GPU utilisation was read.
    public private(set) var gpu: [Double] = []
    /// The GPU driver was asked and reported no utilisation.
    public private(set) var gpuMissing = false
    public private(set) var memoryUsed: [Double] = []
    public private(set) var memoryTotal: Double?
    /// Bytes per second.
    public private(set) var down: [Double] = []
    public private(set) var up: [Double] = []

    public init() {}

    private static func push(_ value: Double, to list: inout [Double]) {
        list.append(value)
        if list.count > window { list.removeFirst(list.count - window) }
    }

    public mutating func addCPU(busy: Double, user: Double, system: Double) {
        guard busy.isFinite else { return }
        Self.push(min(max(busy, 0), 1), to: &cpu)
        cpuUser = min(max(user, 0), 1)
        cpuSystem = min(max(system, 0), 1)
    }

    /// `percent` as the driver reports it, 0...100.
    public mutating func addGPU(percent: Double) {
        guard percent.isFinite else { return }
        Self.push(min(max(percent, 0), 100) / 100, to: &gpu)
        gpuMissing = false
    }

    /// The GPU was asked and reported nothing (security.md 5.8).
    public mutating func gpuNotReported() {
        if gpu.isEmpty { gpuMissing = true }
    }

    public mutating func addMemory(used: Double, total: Double) {
        guard used.isFinite, total.isFinite, total > 0 else { return }
        memoryTotal = total
        Self.push(min(max(used, 0), total), to: &memoryUsed)
    }

    public mutating func addNetwork(down: Double, up: Double) {
        guard down.isFinite, up.isFinite else { return }
        Self.push(max(down, 0), to: &self.down)
        Self.push(max(up, 0), to: &self.up)
    }

    // MARK: Tiles

    /// What a `mac.*` tile shows (protocol.md 7.6 table).
    public func state(for source: DashboardSource, title: String) -> ControlState {
        switch source {
        case .macCPU:
            guard let last = cpu.last else { return waiting(title) }
            let detail = [cpuUser.map { "Kullanıcı \(Self.percent($0))" },
                          cpuSystem.map { "Sistem \(Self.percent($0))" }].compactMap { $0 }
            return ControlState(title: title, subtitle: Self.percent(last) + "\n" + detail.joined(separator: " · "),
                                series: chartable(cpu), tint: .green)
        case .macGPU:
            guard let last = gpu.last else {
                guard gpuMissing else { return waiting(title) }
                return ControlState(title: title, subtitle: "Veri yok\nBu Mac GPU kullanımı bildirmiyor")
            }
            return ControlState(title: title, subtitle: Self.percent(last) + "\nKullanım",
                                series: chartable(gpu), tint: .green)
        case .macMemory:
            guard let last = memoryUsed.last, let total = memoryTotal else { return waiting(title) }
            return ControlState(title: title, subtitle: "\(Self.memory(last))\n\(Self.memory(total)) içinden",
                                series: chartable(memoryUsed.map { $0 / total }), tint: .blue)
        case .macNetwork:
            guard let d = down.last, let u = up.last else { return waiting(title) }
            // Scaled to the busiest moment of the window, like the Stocks chart.
            let peak = max(down.max() ?? 0, 1)
            return ControlState(title: title, subtitle: "↓ \(Self.rate(d))\n↑ \(Self.rate(u))",
                                series: chartable(down.map { $0 / peak }), tint: .orange)
        default:
            return waiting(title)
        }
    }

    private func waiting(_ title: String) -> ControlState {
        ControlState(title: title, subtitle: "Veri bekleniyor")
    }

    /// A chart needs two points; values rounded to 3 decimals so tiny changes stay small.
    private func chartable(_ values: [Double]) -> [Double]? {
        guard values.count > 1 else { return nil }
        return values.map { (min(max($0, 0), 1) * 1000).rounded() / 1000 }
    }

    /// "%14".
    static func percent(_ share: Double) -> String { "%\(Int((share * 100).rounded()))" }

    /// "21,2 GB": binary gigabytes, as Activity Monitor shows memory (a 64 GiB Mac reads
    /// "64,0 GB"); Turkish comma.
    static func memory(_ bytes: Double) -> String {
        let gb = bytes / 1_073_741_824
        let text = gb >= 100 ? String(Int(gb.rounded())) : String(format: "%.1f", gb)
        return text.replacingOccurrences(of: ".", with: ",") + " GB"
    }

    /// "850 B/s", "245 KB/s", "7,9 MB/s", "1,2 GB/s".
    static func rate(_ bytesPerSecond: Double) -> String {
        func one(_ v: Double) -> String { String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",") }
        let v = max(bytesPerSecond, 0)
        if v < 1_000 { return "\(Int(v.rounded())) B/s" }
        if v < 1_000_000 { return "\(Int((v / 1_000).rounded())) KB/s" }
        if v < 1_000_000_000 { return one(v / 1_000_000) + " MB/s" }
        return one(v / 1_000_000_000) + " GB/s"
    }
}
