import Foundation

// Antigravity quota limits via `agy usage --json` (security.md 5.21, protocol.md 7.6).
// DeckHost runs the user's own Antigravity CLI with fixed arguments (K3) and parses only the
// documented `command.data.groups` buckets; everything the command prints is untrusted.

/// One Antigravity usage limit window (5-hour or weekly bucket from `agy usage --json`).
public struct AntigravityRateWindow: Equatable, Sendable {
    /// 0...100.
    public var usedPercent: Double
    /// Unix seconds; nil when `reset_time` is absent or invalid (the tile shows no reset or pace).
    public var resetsAt: Double?
    /// Window length in minutes (300 for 5-hour, 10080 for weekly); nil if unknown.
    public var windowMinutes: Int?

    public init(usedPercent: Double, resetsAt: Double? = nil, windowMinutes: Int? = nil) {
        self.usedPercent = usedPercent
        self.resetsAt = resetsAt
        self.windowMinutes = windowMinutes
    }

    /// Window length in seconds for the pace forecast; the usual 5 hours or 7 days if unknown.
    func length(long: Bool) -> Double {
        if let m = windowMinutes { return Double(m) * 60 }
        return long ? DashboardState.sevenDayWindow : DashboardState.fiveHourWindow
    }
}

/// One model pool's 5-hour and weekly quota windows (e.g. Gemini Models, or Claude and GPT models).
public struct AntigravityQuotaGroup: Equatable, Sendable {
    public var short: AntigravityRateWindow?
    public var long: AntigravityRateWindow?

    public init(short: AntigravityRateWindow? = nil, long: AntigravityRateWindow? = nil) {
        self.short = short
        self.long = long
    }

    var isEmpty: Bool { short == nil && long == nil }
}

/// The account's quota limits from one `agy usage --json` run.
public struct AntigravityLimits: Equatable, Sendable {
    /// When DeckHost read it (Unix seconds).
    public var updatedAt: Double
    /// Primary model pool (Gemini Models).
    public var primary: AntigravityQuotaGroup
    /// Secondary model pool (Claude and GPT models), when reported.
    public var thirdParty: AntigravityQuotaGroup?

    public init(updatedAt: Double, primary: AntigravityQuotaGroup, thirdParty: AntigravityQuotaGroup? = nil) {
        self.updatedAt = updatedAt
        self.primary = primary
        self.thirdParty = thirdParty
    }
}

/// What the `antigravity.rings` tile shows when no limits are available yet, or the limits.
public enum AntigravityStatus: Equatable, Sendable {
    /// The CLI answered with quota limits.
    case limits(AntigravityLimits)
    /// No `agy` executable at the known paths, or it would not start.
    case notInstalled
    /// The CLI ran but gave no valid limits (for example, not signed in).
    case unavailable
    /// The CLI timed out, crashed, or exited with an error.
    case failed
}

/// The `agy usage --json` command (security.md 5.21). DeckHost passes only these fixed arguments;
/// no value from the network or a file goes into them (K3).
public enum AntigravityUsageCommand {
    /// Subcommand and JSON flag. Nothing else is ever passed.
    public static let arguments = ["usage", "--json"]

    /// Where DeckHost looks for `agy`, in order. Only paths; no shell, no PATH search
    /// (a GUI app's PATH is not the user's). `~` is the user's home folder.
    public static let executableCandidates = [
        "~/.local/bin/agy",
        "/opt/homebrew/bin/agy",
        "/usr/local/bin/agy",
        "~/.npm-global/bin/agy",
        "~/.bun/bin/agy",
    ]

    /// PATH for the child, matching `CodexAppServer` and `ClaudeUsageCommand`.
    public static let childPath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"

    /// Output past this is not read; the run is stopped.
    public static let maxOutputBytes = 1024 * 1024
    /// A run that takes longer is stopped.
    public static let timeout: Double = 60
    /// Normal wait between runs (5 minutes).
    public static let interval: Double = 300
    /// Wait after a run without limits doubles up to this (1 hour).
    public static let maxInterval: Double = 3_600

    static let maxGroups = 8
    static let maxBuckets = 16

    /// Parses the JSON output of `agy usage --json`, or nil when the output is over the cap,
    /// malformed, not a successful `usage` response, or lacks a valid primary group.
    /// Untrusted: only `status`, `command.name`, group `name`, and bucket `id`, `window`,
    /// `remaining_fraction` and `reset_time` are decoded (security.md 5.21).
    public static func parse(_ output: Data, now: Double) -> AntigravityLimits? {
        guard output.count <= maxOutputBytes else { return nil }
        if let limits = decodeEnvelope(output, now: now) {
            return limits
        }
        // Fallback when log lines precede the JSON line.
        for line in output.split(separator: 0x0A) {
            if let limits = decodeEnvelope(Data(line), now: now) {
                return limits
            }
        }
        return nil
    }

    private static func decodeEnvelope(_ data: Data, now: Double) -> AntigravityLimits? {
        guard let raw = try? JSONDecoder().decode(RawEnvelope.self, from: data) else { return nil }
        if let status = raw.status?.value, status != "SUCCESS" { return nil }
        guard raw.command?.value?.name?.value == "usage",
              let rawGroups = raw.command?.value?.data?.value?.groups?.value else { return nil }

        struct ParsedGroup {
            var quota: AntigravityQuotaGroup
            var isGemini: Bool
        }

        var parsedGroups: [ParsedGroup] = []
        for entry in rawGroups.prefix(maxGroups) {
            guard let rawGroup = entry.value,
                  let rawBuckets = rawGroup.buckets?.value else { continue }
            var quota = AntigravityQuotaGroup()
            var hasGeminiID = false
            for bucketEntry in rawBuckets.prefix(maxBuckets) {
                guard let bucket = bucketEntry.value,
                      let remaining = bucket.remaining_fraction?.value,
                      remaining.isFinite, (0...1).contains(remaining) else { continue }
                let usedPercent = min(max((1 - remaining) * 100, 0), 100)
                let reset = bucket.reset_time?.value.flatMap {
                    $0.isEmpty ? nil : ClaudeUsageCommand.isoSeconds($0)
                }
                let idLower = (bucket.id?.value ?? "").lowercased()
                let winLower = (bucket.window?.value ?? "").lowercased()
                if idLower.hasPrefix("gemini-") { hasGeminiID = true }

                let isShort = ["5h", "five_hour", "session"].contains(winLower) || idLower.hasSuffix("-5h")
                let isLong = ["weekly", "7d", "week"].contains(winLower) || idLower.hasSuffix("-weekly")
                if isShort, quota.short == nil {
                    quota.short = AntigravityRateWindow(usedPercent: usedPercent, resetsAt: reset,
                                                        windowMinutes: 300)
                } else if isLong, quota.long == nil {
                    quota.long = AntigravityRateWindow(usedPercent: usedPercent, resetsAt: reset,
                                                       windowMinutes: 10080)
                }
            }
            guard !quota.isEmpty else { continue }
            let nameLower = (rawGroup.name?.value ?? "").lowercased()
            parsedGroups.append(ParsedGroup(quota: quota, isGemini: nameLower.contains("gemini") || hasGeminiID))
        }

        guard !parsedGroups.isEmpty else { return nil }
        let primaryIndex = parsedGroups.firstIndex(where: { $0.isGemini }) ?? 0
        let primary = parsedGroups[primaryIndex].quota
        guard !primary.isEmpty else { return nil }
        let thirdParty = parsedGroups.enumerated().first(where: { $0.offset != primaryIndex })?.element.quota
        return AntigravityLimits(updatedAt: now, primary: primary, thirdParty: thirdParty)
    }

    // Only the fields DeckHost reads; response, description, conversation_id and usage are never decoded.
    private struct RawEnvelope: Decodable {
        var status: Lossy<String>?
        var command: Lossy<RawCommand>?
    }
    private struct RawCommand: Decodable {
        var name: Lossy<String>?
        var data: Lossy<RawData>?
    }
    private struct RawData: Decodable {
        var groups: Lossy<[Lossy<RawGroup>]>?
    }
    private struct RawGroup: Decodable {
        var name: Lossy<String>?
        var buckets: Lossy<[Lossy<RawBucket>]>?
    }
    private struct RawBucket: Decodable {
        var id: Lossy<String>?
        var window: Lossy<String>?
        var remaining_fraction: Lossy<Double>?
        var reset_time: Lossy<String>?
    }
}
