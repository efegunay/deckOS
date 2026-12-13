import DeckCore
import UIKit

/// Icons by hash (protocol.md 7.4): in memory, and on disk in Caches/icons, least recently used
/// first out above 50 MB. Bytes read back from disk are checked against their hash again.
final class IconCache {
    static let maxDiskBytes = 50 * 1024 * 1024
    private var memory: [String: UIImage] = [:]
    private let directory: URL

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        directory = caches.appendingPathComponent("icons", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func image(_ hash: String) -> UIImage? {
        if let image = memory[hash] { return image }
        guard IconFetcher.isValidHash(hash) else { return nil }
        let url = file(hash)
        guard let data = try? Data(contentsOf: url) else { return nil }
        guard IconStore.hash(data) == hash, let image = UIImage(data: data) else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        // Mark as recently used.
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        memory[hash] = image
        return image
    }

    /// Drops images from memory that no control names any more (Now Playing covers change with
    /// every track, protocol.md 7.6); they stay on disk under the 50 MB limit.
    func keepInMemory(_ hashes: Set<String>) {
        memory = memory.filter { hashes.contains($0.key) }
    }

    /// `png` was already checked by `RemoteSession` (hash, type, size).
    func store(_ hash: String, png: Data) -> UIImage? {
        guard IconFetcher.isValidHash(hash), let image = UIImage(data: png) else { return nil }
        memory[hash] = image
        try? png.write(to: file(hash), options: .atomic)
        return image
    }

    private func file(_ hash: String) -> URL {
        directory.appendingPathComponent(hash + ".png")
    }

    /// Called when an icon batch ends, not per stored icon: it lists the whole directory.
    func trim() {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys) else { return }
        var entries = files.compactMap { url -> (url: URL, size: Int, date: Date)? in
            guard let v = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            return (url, v.fileSize ?? 0, v.contentModificationDate ?? .distantPast)
        }
        var total = entries.reduce(0) { $0 + $1.size }
        guard total > Self.maxDiskBytes else { return }
        entries.sort { $0.date < $1.date }
        for entry in entries where total > Self.maxDiskBytes {
            try? FileManager.default.removeItem(at: entry.url)
            total -= entry.size
        }
    }
}
