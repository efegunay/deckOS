import Foundation

// The `mac.topApps` tile (protocol.md 7.6, security.md 5.8 "İstisna, `mac.topApps`"): the regular
// apps that used the most CPU over the last 60 s, like Screen Time's "Most used". DeckHost reads
// per-process CPU time with public libproc calls; this file attributes it to apps, averages it
// and builds the tile. Paths and process ids stay on the Mac: the iPad gets a name, a share and
// an icon hash only.

/// One row of `ControlState.bars` (protocol.md 7.6): an app, its share of the Mac's total CPU
/// capacity and that share as text.
public struct TileBar: Codable, Equatable, Sendable {
    /// App display name, at most `maxLabel` characters.
    public var label: String
    /// Share of the Mac's total CPU capacity, all cores = 1; 0...1. Not scaled to the largest.
    public var value: Double
    /// The same share as text, `%7,1`; at most `maxText` characters.
    public var text: String
    /// The app's icon (protocol.md 7.4).
    public var iconHash: String?

    public static let maxLabel = 32
    public static let maxText = 12

    /// Limits applied here, so a remote clips what it decodes too (protocol.md 7.6).
    public init(label: String, value: Double, text: String, iconHash: String? = nil) {
        self.label = String(label.prefix(Self.maxLabel))
        self.value = value.isFinite ? min(max(value, 0), 1) : 0
        self.text = String(text.prefix(Self.maxText))
        self.iconHash = iconHash
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(label: try c.decode(String.self, forKey: .label),
                  value: try c.decode(Double.self, forKey: .value),
                  text: try c.decode(String.self, forKey: .text),
                  iconHash: try c.decodeIfPresent(String.self, forKey: .iconHash))
    }
}

/// A regular app (Dock-visible, `activationPolicy == .regular`) running on the Mac. Mac only.
public struct RegularApp: Equatable, Sendable {
    /// Groups the app's processes; never sent (security.md 5.8).
    public var id: String
    public var bundleID: String?
    /// Display name; cleaned and cut to `TileBar.maxLabel` when shown.
    public var name: String
    /// Folders of the app's bundle (as Launch Services and as the kernel names them, which can
    /// differ, e.g. for apps in a cryptex). A process whose executable is inside one belongs to it.
    public var roots: [String]

    public init(id: String, bundleID: String?, name: String, roots: [String]) {
        self.id = id
        self.bundleID = bundleID
        self.name = name
        self.roots = roots
    }
}

/// One process as DeckHost read it (`proc_pid_rusage`, `proc_pidpath`). Mac only.
public struct ProcessCPUSample: Equatable, Sendable {
    public var pid: Int32
    /// When the process started, seconds on the same monotonic clock as `TopAppsTracker.add`'s
    /// `now`. Tells a reused pid from the old process.
    public var started: Double
    /// User + system CPU time so far, seconds.
    public var cpuSeconds: Double
    /// Executable path, only to find its app (security.md 5.8).
    public var path: String

    public init(pid: Int32, started: Double, cpuSeconds: Double, path: String) {
        self.pid = pid
        self.started = started
        self.cpuSeconds = cpuSeconds
        self.path = path
    }
}

/// An app's average CPU over the window, as the tile shows it.
public struct TopAppUsage: Equatable, Sendable {
    /// For its icon only (protocol.md 7.4); never sent.
    public var bundleID: String?
    public var name: String
    /// Share of the Mac's total CPU capacity, 0...1.
    public var share: Double

    public init(bundleID: String?, name: String, share: Double) {
        self.bundleID = bundleID
        self.name = name
        self.share = share
    }
}

/// Per-app CPU over the last `window` seconds, fed every `interval` seconds by DeckHost.
public struct TopAppsTracker: Equatable, Sendable {
    public static let interval: Double = 5
    /// The average covers this many seconds (protocol.md 7.6: son 60 sn).
    public static let window: Double = 60
    /// At most this many bars (protocol.md 7.6).
    public static let maxApps = 5

    private struct Seen: Equatable, Sendable {
        var started: Double
        var cpu: Double
    }

    /// CPU seconds each app used between two samples.
    private struct Slice: Equatable, Sendable {
        var start: Double
        var end: Double
        var cpu: [String: Double]
    }

    private var seen: [Int32: Seen] = [:]
    private var lastTime: Double?
    private var slices: [Slice] = []
    private var apps: [String: RegularApp] = [:]
    private var cores = 1

    public init() {}

    /// True once one interval has passed since the first sample.
    public var hasData: Bool { !slices.isEmpty }

    /// Adds one sample.
    /// - Parameters:
    ///   - processes: every process that could be read (same user; failures are left out).
    ///   - apps: the regular apps running now.
    ///   - cores: logical CPU count; all cores together are a share of 1.
    ///   - now: monotonic seconds, the clock of `ProcessCPUSample.started`.
    public mutating func add(processes: [ProcessCPUSample], apps running: [RegularApp], cores: Int,
                             now: Double) {
        guard now.isFinite, cores > 0 else { return }
        if let last = lastTime, now <= last { return }  // the clock did not move on
        let owners = Self.owners(running)
        var next: [Int32: Seen] = [:]
        var used: [String: Double] = [:]
        for p in processes where p.cpuSeconds.isFinite && p.cpuSeconds >= 0 && p.started.isFinite {
            next[p.pid] = Seen(started: p.started, cpu: p.cpuSeconds)
            guard let last = lastTime else { continue }
            let delta: Double
            if let old = seen[p.pid], old.started == p.started {
                delta = p.cpuSeconds - old.cpu
            } else if p.started >= last {
                delta = p.cpuSeconds  // started since the last sample: all of its time is new
            } else {
                continue  // older but not read last time: its total is not this interval's
            }
            guard delta > 0, let app = Self.owner(of: p.path, in: owners) else { continue }
            used[app.id, default: 0] += delta
        }
        if let last = lastTime {
            // No app can use more than every core for the whole interval.
            let cap = (now - last) * Double(cores)
            slices.append(Slice(start: last, end: now, cpu: used.mapValues { min($0, cap) }))
        }
        slices.removeAll { $0.end <= now - Self.window }
        seen = next
        lastTime = now
        self.cores = cores
        // Names of apps that quit stay while their time is in the window.
        for app in running { apps[app.id] = app }
        let inWindow = Set(slices.flatMap(\.cpu.keys))
        let runningIDs = Set(running.map(\.id))
        apps = apps.filter { inWindow.contains($0.key) || runningIDs.contains($0.key) }
    }

    /// Apps with their average share over the window (time used / (window × cores)), largest
    /// first, at most `maxApps`; apps under %0,1 are left out. Before the window is full the
    /// average covers the time sampled so far.
    public var top: [TopAppUsage] {
        let span = slices.reduce(0) { $0 + ($1.end - $1.start) }
        guard span > 0 else { return [] }
        var total: [String: Double] = [:]
        for slice in slices {
            for (id, cpu) in slice.cpu { total[id, default: 0] += cpu }
        }
        let usage = total.compactMap { id, cpu -> TopAppUsage? in
            let share = min(max(cpu / (span * Double(cores)), 0), 1)
            guard Self.tenths(share) >= 1, let app = apps[id] else { return nil }
            return TopAppUsage(bundleID: app.bundleID, name: Self.cleanName(app.name), share: share)
        }
        return Array(usage.sorted {
            $0.share != $1.share ? $0.share > $1.share : $0.name < $1.name
        }.prefix(Self.maxApps))
    }

    // MARK: Attribution (security.md 5.8)

    /// Bundle folders, longest first, so an app nested in another app's bundle wins.
    private static func owners(_ apps: [RegularApp]) -> [(root: String, app: RegularApp)] {
        var list: [(root: String, app: RegularApp)] = []
        for app in apps {
            for root in app.roots {
                let trimmed = root.hasSuffix("/") ? String(root.dropLast()) : root
                guard !trimmed.isEmpty else { continue }
                list.append((trimmed + "/", app))
            }
        }
        return list.sorted { $0.root.count > $1.root.count }
    }

    private static func owner(of path: String, in owners: [(root: String, app: RegularApp)]) -> RegularApp? {
        owners.first { path.hasPrefix($0.root) }?.app
    }

    /// The app a process belongs to: the one whose bundle holds its executable (security.md
    /// 5.8). Nil for background processes, command-line tools and XPC services outside a bundle.
    public static func owner(of path: String, among apps: [RegularApp]) -> RegularApp? {
        owner(of: path, in: owners(apps))
    }

    // MARK: Text

    /// Share in tenths of a percent, rounded: 0.0714 → 71.
    static func tenths(_ share: Double) -> Int { Int((share * 1000).rounded()) }

    /// "%7,1": one decimal, Turkish comma (protocol.md 7.6).
    public static func percent(_ share: Double) -> String {
        let t = tenths(min(max(share, 0), 1))
        return "%\(t / 10),\(t % 10)"
    }

    /// Printable characters only, trimmed, at most `TileBar.maxLabel`.
    static func cleanName(_ s: String) -> String {
        let printable = String(String.UnicodeScalarView(s.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0)
        }))
        let trimmed = printable.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "Adsız uygulama" : String(trimmed.prefix(TileBar.maxLabel))
    }

    // MARK: Tile

    /// What a `mac.topApps` tile shows (protocol.md 7.6). `apps` nil: no sample yet.
    /// - Parameter iconHash: the icon of a bundle ID, if DeckHost has rendered it (7.4).
    public static func state(apps: [TopAppUsage]?, title: String,
                             iconHash: (String) -> String? = { _ in nil }) -> ControlState {
        guard let apps else { return ControlState(title: title, subtitle: "Veri bekleniyor") }
        let bars = apps.prefix(maxApps).map { app in
            TileBar(label: app.name, value: Double(tenths(app.share)) / 1000, text: percent(app.share),
                    iconHash: app.bundleID.flatMap(iconHash))
        }
        // An older remote draws `subtitle`: the first two apps (protocol.md 7.6).
        let lines = bars.prefix(2).map { "\($0.label) \($0.text)" }
        return ControlState(title: title, subtitle: lines.isEmpty ? "CPU kullanan uygulama yok"
                                                                  : lines.joined(separator: "\n"),
                            bars: Array(bars))
    }
}
