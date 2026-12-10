import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// Icons the host can send (protocol.md 7.4). DeckHost renders app icons to PNG and puts them
/// here; controls name them only by `iconHash`. The host never sends a path or bundle ID for an
/// icon, only its bytes on request (protocol.md 7.1).
public struct IconStore: Equatable, Sendable {
    /// Hash (SHA-256 hex) to PNG bytes.
    private var bytes: [String: Data] = [:]
    /// App bundle ID to the hash of its icon.
    private var appIcons: [String: String] = [:]
    /// Key symbol (protocol.md 7.4) to the hash of its rendered icon.
    private var symbolIcons: [KeySymbol: String] = [:]
    /// Now Playing cover art hashes, oldest first (security.md 5.6).
    private var artworks: [String] = []
    /// Bound on stored app icons, so a Mac with many apps cannot grow this without limit.
    public static let maxAppIcons = 256
    /// Covers kept, so a remote still fetching the previous one gets it (security.md 5.6).
    public static let maxArtworks = 4

    public init() {}

    /// SHA-256 of `data`, lowercase hex (protocol.md 7.4 `iconHash`).
    public static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Stores the icon of an app. Returns false (and stores nothing) if the PNG is empty, over
    /// `Limits.iconMaxBytes`, or the store is full.
    @discardableResult
    public mutating func setAppIcon(bundleID: String, png: Data) -> Bool {
        guard !png.isEmpty, png.count <= Limits.iconMaxBytes else { return false }
        guard appIcons[bundleID] != nil || appIcons.count < Self.maxAppIcons else { return false }
        let h = Self.hash(png)
        // Drop the old bytes unless another app or a symbol has the same icon.
        if let old = appIcons[bundleID], old != h,
           !appIcons.contains(where: { $0.key != bundleID && $0.value == old }),
           !symbolIcons.values.contains(old), !artworks.contains(old) {
            bytes[old] = nil
        }
        appIcons[bundleID] = h
        bytes[h] = png
        return true
    }

    /// Stores the rendered icon of a key symbol (`KeySymbols.all`, a fixed set, so no bound
    /// beyond the size check). Returns false if the PNG is empty or too big.
    @discardableResult
    public mutating func setSymbolIcon(_ symbol: KeySymbol, png: Data) -> Bool {
        guard !png.isEmpty, png.count <= Limits.iconMaxBytes,
              KeySymbols.all.contains(symbol) else { return false }
        let h = Self.hash(png)
        symbolIcons[symbol] = h
        bytes[h] = png
        return true
    }

    /// Stores a Now Playing cover (PNG, at most `Limits.iconMaxBytes`) and returns its hash, or
    /// nil if empty or too big. Keeps the newest `maxArtworks`; older bytes are dropped unless an
    /// app or symbol icon has the same hash.
    @discardableResult
    public mutating func setArtwork(png: Data) -> String? {
        guard !png.isEmpty, png.count <= Limits.iconMaxBytes else { return nil }
        let h = Self.hash(png)
        artworks.removeAll { $0 == h }
        artworks.append(h)
        bytes[h] = png
        while artworks.count > Self.maxArtworks {
            let old = artworks.removeFirst()
            if !appIcons.values.contains(old), !symbolIcons.values.contains(old) { bytes[old] = nil }
        }
        return h
    }

    public func iconHash(symbol: KeySymbol?) -> String? {
        symbol.flatMap { symbolIcons[$0] }
    }

    public func hasSymbolIcon(_ symbol: KeySymbol) -> Bool { symbolIcons[symbol] != nil }

    public func iconHash(bundleID: String?) -> String? {
        bundleID.flatMap { appIcons[$0] }
    }

    public func data(_ hash: String) -> Data? { bytes[hash] }

    public func hasAppIcon(_ bundleID: String) -> Bool { appIcons[bundleID] != nil }
}

/// The remote's side of `icon.request` (protocol.md 7.4): one open request at a time, at most
/// 16 hashes, bytes checked against their hash. Pure state; `RemoteSession` drives it.
public struct IconFetcher: Equatable, Sendable {
    /// The open request: its message `id`, the hashes asked for, and how many answers are left.
    public private(set) var openID: Int?
    private var asked: Set<String> = []
    private var answersLeft = 0
    /// Hashes the host did not send on this connection (unknown, rate limited or bad bytes).
    /// They are not asked for again until the next connection.
    public private(set) var unavailable: Set<String> = []

    public init() {}

    /// Hashes to put in the next `icon.request`, or empty if a request is open.
    public func nextBatch(_ wanted: [String]) -> [String] {
        guard openID == nil else { return [] }
        var seen = Set<String>()
        let batch = wanted.filter { h in
            Self.isValidHash(h) && !unavailable.contains(h) && seen.insert(h).inserted
        }
        return Array(batch.prefix(Limits.iconHashesPerRequest))
    }

    public mutating func opened(id: Int, hashes: [String]) {
        openID = id
        asked = Set(hashes)
        answersLeft = hashes.count
    }

    /// An `icon.data` answering the open request. Returns the PNG bytes if they are what was
    /// asked for: right hash, PNG, within `Limits.iconMaxBytes`.
    public mutating func received(_ body: IconDataBody, re: Int?) -> Data? {
        guard let id = openID, re == id else { return nil }
        // A hash not asked for (or already answered) still counts as an answer, so a wrong host
        // cannot keep the request open.
        guard asked.remove(body.hash) != nil else {
            answer()
            return nil
        }
        answer()
        guard body.mime == "image/png",
              body.data.count <= (Limits.iconMaxBytes + 2) / 3 * 4,
              let data = Data(base64Encoded: body.data),
              data.count <= Limits.iconMaxBytes,
              data.starts(with: Self.pngSignature),
              IconStore.hash(data) == body.hash else {
            unavailable.insert(body.hash)
            return nil
        }
        return data
    }

    /// An `error` (`unknown_icon`, `rate_limited`) answering one hash of the open request. The
    /// error does not say which hash; when the request closes, every hash still unanswered is
    /// marked unavailable. Returns false if the error is not about the open request.
    public mutating func receivedError(re: Int?) -> Bool {
        guard let id = openID, re == id else { return false }
        answer()
        return true
    }

    /// True once every hash of the last request got its answer.
    public var isIdle: Bool { openID == nil }

    private mutating func answer() {
        answersLeft -= 1
        if answersLeft <= 0 {
            unavailable.formUnion(asked)
            asked = []
            openID = nil
        }
    }

    static let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    /// 64 lowercase hex digits (SHA-256), as the host makes them.
    public static func isValidHash(_ h: String) -> Bool {
        h.utf8.count == 64 && h.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}
