import AppKit
import DeckCore
import Darwin
import Foundation

/// Samples per-app CPU every 5 s while a `mac.topApps` tile exists (protocol.md 7.6, security.md
/// 5.8 "Exception, `mac.topApps`"). Public libproc calls only, on the user's own processes:
/// `proc_listallpids`, `proc_pid_rusage` (`RUSAGE_INFO_V2`) and `proc_pidpath`. Other users'
/// processes cannot be read and are skipped. Paths are matched to the regular apps' bundles here,
/// in memory; only names, shares and icons go on.
final class TopAppsMonitor {
    /// After each sample, on the main queue; nil when sampling stops.
    var onSample: (([TopAppUsage]?) -> Void)?
    var enabled = false {
        didSet {
            guard !enabled, oldValue else { return }
            // A tile added back later starts from a fresh minute, not an old one.
            tracker = TopAppsTracker()
            generation += 1
            onSample?(nil)
        }
    }

    private var timer: Timer?
    private var tracker = TopAppsTracker()
    /// Bumped when sampling stops, so a read still running is dropped.
    private var generation = 0
    private var reading = false
    /// The libproc reads walk every process: off the main thread.
    private let queue = DispatchQueue(label: "deckos.topapps", qos: .utility)

    func start() {
        let timer = Timer(timeInterval: TopAppsTracker.interval, repeats: true) { [weak self] _ in
            self?.sample()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// One app as `NSRunningApplication` names it; read on the main thread.
    private struct AppEntry {
        var id: String
        var bundleID: String?
        var name: String
        var pid: pid_t
        var bundlePath: String
        /// The main executable's path inside the bundle, e.g. `/Contents/MacOS/Safari`.
        var executableSuffix: String?
    }

    private func sample() {
        guard enabled, !reading else { return }
        // Only Dock-visible apps count (security.md 5.8).
        let entries: [AppEntry] = NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, let bundle = app.bundleURL?.standardizedFileURL else {
                return nil
            }
            let path = bundle.path
            var suffix: String?
            if let exe = app.executableURL?.standardizedFileURL.path, exe.hasPrefix(path + "/") {
                suffix = String(exe.dropFirst(path.count))
            }
            return AppEntry(id: path, bundleID: app.bundleIdentifier,
                            name: app.localizedName ?? bundle.deletingPathExtension().lastPathComponent,
                            pid: app.processIdentifier, bundlePath: path, executableSuffix: suffix)
        }
        let cores = ProcessInfo.processInfo.activeProcessorCount
        let generation = self.generation
        reading = true
        queue.async { [weak self] in
            let apps = entries.map(Self.regularApp)
            let processes = Self.processes()
            let now = Self.seconds(mach_absolute_time())
            DispatchQueue.main.async {
                guard let self else { return }
                self.reading = false
                guard self.enabled, self.generation == generation else { return }
                self.tracker.add(processes: processes, apps: apps, cores: cores, now: now)
                guard self.tracker.hasData else { return }
                self.onSample?(self.tracker.top)
            }
        }
    }

    // MARK: Readers (libproc)

    /// Bundle folders of an app: the Launch Services path, the same with symlinks resolved, and
    /// the folder the kernel names for its main process (apps in a cryptex, e.g. Safari, run
    /// from a path other than `/Applications`).
    private static func regularApp(_ e: AppEntry) -> RegularApp {
        var roots = [e.bundlePath]
        let resolved = URL(fileURLWithPath: e.bundlePath).resolvingSymlinksInPath().path
        if resolved != e.bundlePath { roots.append(resolved) }
        if let suffix = e.executableSuffix, e.pid > 0, let exe = path(of: e.pid), exe.hasSuffix(suffix) {
            let root = String(exe.dropLast(suffix.count))
            if !root.isEmpty, !roots.contains(root) { roots.append(root) }
        }
        return RegularApp(id: e.id, bundleID: e.bundleID, name: e.name, roots: roots)
    }

    /// Every process whose CPU time and path could be read; the others are skipped.
    static func processes() -> [ProcessCPUSample] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        // Room for processes started between the two calls.
        var pids = [pid_t](repeating: 0, count: Int(estimate) + 64)
        let count = pids.withUnsafeMutableBytes { raw in
            proc_listallpids(raw.baseAddress, Int32(raw.count))
        }
        guard count > 0 else { return [] }
        var list: [ProcessCPUSample] = []
        list.reserveCapacity(Int(count))
        for pid in pids.prefix(min(Int(count), pids.count)) where pid > 0 {
            guard let usage = rusage(of: pid), let path = path(of: pid) else { continue }
            list.append(ProcessCPUSample(pid: pid, started: seconds(usage.ri_proc_start_abstime),
                                         cpuSeconds: seconds(usage.ri_user_time &+ usage.ri_system_time),
                                         path: path))
        }
        return list
    }

    /// `proc_pid_rusage`; nil for a process of another user or one that has exited.
    private static func rusage(of pid: pid_t) -> rusage_info_v2? {
        var info = rusage_info_v2()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, Int32(RUSAGE_INFO_V2), $0)
            }
        }
        return result == 0 ? info : nil
    }

    /// `proc_pidpath`: the executable's path, for matching only (security.md 5.8).
    private static func path(of pid: pid_t) -> String? {
        // PROC_PIDPATHINFO_MAXSIZE (4 * MAXPATHLEN) is a C macro Swift does not import.
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(cString: buffer)
    }

    /// `ri_*_time` and `ri_proc_start_abstime` are in Mach absolute time units.
    private static let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()

    static func seconds(_ ticks: UInt64) -> Double {
        let numer = Double(max(timebase.numer, 1)), denom = Double(max(timebase.denom, 1))
        return Double(ticks) * numer / denom / 1_000_000_000
    }
}
