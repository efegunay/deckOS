import DeckCore
import Darwin
import Foundation
import IOKit

/// Samples this Mac's CPU, GPU, memory and network every 2 s while a `mac.*` tile exists
/// (protocol.md 7.6, security.md 5.8). Read-only system calls; nothing is run or written.
/// GPU utilisation comes from the IOKit registry (`PerformanceStatistics` of the GPU driver),
/// which is readable without privileges but not a documented API: some Macs report none.
/// Temperatures and GPU power have no public API and are not shown.
final class SystemMonitor {
    /// After each sample, on the main queue.
    var onSample: ((SystemStats) -> Void)?
    var enabled = false {
        didSet {
            guard !enabled, oldValue else { return }
            // A tile added back later starts from an empty chart, not an old one.
            stats = SystemStats()
            lastCPU = nil
            lastNet = nil
            onSample?(stats)
        }
    }

    private var timer: Timer?
    private var stats = SystemStats()
    private var lastCPU: CPUTicks?
    private var lastNet: (bytes: NetworkBytes, at: Double)?

    func start() {
        let timer = Timer(timeInterval: SystemStats.interval, repeats: true) { [weak self] _ in self?.sample() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func sample() {
        guard enabled else { return }
        if let ticks = Self.cpuTicks() {
            if let last = lastCPU, let u = ticks.usage(since: last) {
                stats.addCPU(busy: u.busy, user: u.user, system: u.system)
            }
            lastCPU = ticks
        }
        if let gpu = Self.gpuUtilization() { stats.addGPU(percent: gpu) } else { stats.gpuNotReported() }
        if let used = Self.memoryUsed() {
            stats.addMemory(used: used, total: Double(ProcessInfo.processInfo.physicalMemory))
        }
        if let bytes = Self.networkBytes() {
            let now = ProcessInfo.processInfo.systemUptime
            if let last = lastNet, let r = bytes.rate(since: last.bytes, seconds: now - last.at) {
                stats.addNetwork(down: r.down, up: r.up)
            }
            lastNet = (bytes, now)
        }
        onSample?(stats)
    }

    // MARK: Readers

    /// One send right for the whole run (each `mach_host_self()` call adds a reference).
    private static let host = mach_host_self()

    /// Ticks summed over all cores (`host_processor_info`).
    static func cpuTicks() -> CPUTicks? {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount)
                == KERN_SUCCESS, let info else { return nil }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride))
        }
        guard Int(infoCount) >= Int(count) * Int(CPU_STATE_MAX) else { return nil }
        var t = CPUTicks(user: 0, system: 0, idle: 0, nice: 0)
        for cpu in 0..<Int(count) {
            let base = cpu * Int(CPU_STATE_MAX)
            t.user += UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
            t.system += UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
            t.idle += UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
            t.nice += UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
        }
        return t
    }

    /// "Memory used" as Activity Monitor counts it: app memory, wired and compressed.
    static func memoryUsed() -> Double? {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let page = Double(vm_kernel_page_size)
        let app = Double(vm.internal_page_count) - Double(vm.purgeable_count)
        return (max(app, 0) + Double(vm.wire_count) + Double(vm.compressor_page_count)) * page
    }

    /// Interfaces not counted: tunnels (their traffic is counted again, encrypted, on the
    /// physical one), bridges and Apple's peer-to-peer links.
    static let skippedPrefixes = ["utun", "ipsec", "ppp", "bridge", "awdl", "llw", "gif", "stf", "anpi", "ap"]

    /// Bytes in and out of up, physical interfaces, from 64-bit counters (`NET_RT_IFLIST2`).
    static func networkBytes() -> NetworkBytes? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return nil }
        var received: UInt64 = 0, sent: UInt64 = 0
        var offset = 0
        buffer.withUnsafeBytes { raw in
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let size = Int(header.ifm_msglen)
                guard size > 0, offset + size <= length else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let msg = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    if msg.ifm_flags & IFF_LOOPBACK == 0, msg.ifm_flags & IFF_UP != 0,
                       !Self.isSkipped(index: msg.ifm_index) {
                        received &+= msg.ifm_data.ifi_ibytes
                        sent &+= msg.ifm_data.ifi_obytes
                    }
                }
                offset += size
            }
        }
        return NetworkBytes(received: received, sent: sent)
    }

    private static func isSkipped(index: UInt16) -> Bool {
        var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
        guard if_indextoname(UInt32(index), &name) != nil else { return true }
        let text = String(cString: name)
        return skippedPrefixes.contains { text.hasPrefix($0) }
    }

    /// GPU "Device Utilization %" from the IOKit registry, highest over GPUs; nil if none reports.
    static func gpuUtilization() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator)
                == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var best: Double?
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard let stats = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString,
                                                              kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? [String: Any],
                  let value = stats["Device Utilization %"] as? NSNumber else { continue }
            best = max(best ?? 0, value.doubleValue)
        }
        return best
    }
}
