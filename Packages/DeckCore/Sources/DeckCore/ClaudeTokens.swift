import Foundation

// Claude Code token rate (protocol.md 7.6, security.md 5.3): Claude Code exports its
// `claude_code.token.usage` metric over OTLP/HTTP JSON to a listener DeckHost opens on
// 127.0.0.1 only. Everything here is untrusted input from a local process.

// MARK: - Minimal HTTP/1.1 request parsing

/// One HTTP request read from the local OTLP listener. Only what the receiver needs.
public struct LocalHTTPRequest: Equatable, Sendable {
    public var method: String
    public var path: String
    /// Header names in lower case.
    public var headers: [String: String]
    public var body: Data
}

public enum LocalHTTPParse: Equatable, Sendable {
    /// Read more bytes.
    case incomplete
    case request(LocalHTTPRequest)
    /// Answer with this status and close.
    case reject(status: Int)
}

public enum LocalHTTP {
    /// Request line and headers together.
    public static let maxHeaderBytes = 8 * 1024
    /// One OTLP export; Claude Code sends a few KiB.
    public static let maxBodyBytes = 1024 * 1024

    /// Parses `buffer` as one request. Requires `Content-Length` (Claude Code always sends it;
    /// monitoring docs); chunked or compressed bodies are refused.
    public static func parse(_ buffer: Data) -> LocalHTTPParse {
        let separator = Data("\r\n\r\n".utf8)
        guard let end = buffer.range(of: separator) else {
            return buffer.count > maxHeaderBytes ? .reject(status: 431) : .incomplete
        }
        guard end.lowerBound <= maxHeaderBytes,
              let head = String(data: buffer[buffer.startIndex..<end.lowerBound], encoding: .utf8) else {
            return .reject(status: 431)
        }
        var lines = head.components(separatedBy: "\r\n")
        let parts = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[2].hasPrefix("HTTP/1.") else { return .reject(status: 400) }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { return .reject(status: 400) }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        if headers["transfer-encoding"] != nil { return .reject(status: 501) }
        if let enc = headers["content-encoding"], enc.lowercased() != "identity" { return .reject(status: 415) }
        guard let lengthText = headers["content-length"], let length = Int(lengthText), length >= 0 else {
            return .reject(status: 411)
        }
        guard length <= maxBodyBytes else { return .reject(status: 413) }
        let bodyStart = end.upperBound
        guard buffer.count - (bodyStart - buffer.startIndex) >= length else { return .incomplete }
        let body = buffer[bodyStart..<(bodyStart + length)]
        return .request(LocalHTTPRequest(method: String(parts[0]), path: String(parts[1]),
                                         headers: headers, body: Data(body)))
    }

    /// Checks a request to the local OTLP receiver before its body is parsed; nil means accept
    /// (security.md 5.3). The Host check stops DNS rebinding: a web page whose name now resolves
    /// to 127.0.0.1 still sends its own name. `application/json` already needs a CORS preflight,
    /// and OPTIONS gets 405.
    public static func checkMetricsRequest(_ r: LocalHTTPRequest, port: UInt16) -> Int? {
        checkLocalRequest(r, port: port, paths: [metricsPath])
    }

    public static let metricsPath = "/v1/metrics"
    /// Session list events from the `deckos-claude-hook` script (security.md 5.4).
    public static let hooksPath = "/v1/claude/hooks"

    /// `checkMetricsRequest` for any of `paths` (same Host, method and content type rules).
    public static func checkLocalRequest(_ r: LocalHTTPRequest, port: UInt16, paths: Set<String>) -> Int? {
        let hosts: Set<String> = ["127.0.0.1:\(port)", "localhost:\(port)"]
        guard let host = r.headers["host"]?.lowercased(), hosts.contains(host) else { return 421 }
        guard paths.contains(r.path) else { return 404 }
        guard r.method == "POST" else { return 405 }
        guard r.headers["content-type"]?.lowercased().hasPrefix("application/json") == true else { return 415 }
        return nil
    }

    /// A short response; the receiver closes the connection after it.
    public static func response(status: Int) -> Data {
        let reason = [200: "OK", 400: "Bad Request", 401: "Unauthorized", 404: "Not Found", 405: "Method Not Allowed",
                      411: "Length Required", 413: "Payload Too Large", 415: "Unsupported Media Type",
                      421: "Misdirected Request", 429: "Too Many Requests",
                      431: "Request Header Fields Too Large",
                      501: "Not Implemented"][status] ?? "Error"
        let body = status == 200 ? "{}" : ""
        return Data(("HTTP/1.1 \(status) \(reason)\r\nContent-Type: application/json\r\n"
            + "Content-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)").utf8)
    }
}

// MARK: - OTLP metrics JSON

public enum ClaudeTokenType: String, Sendable, CaseIterable {
    case input, output, cacheRead, cacheCreation
}

/// One data point of `claude_code.token.usage`.
public struct ClaudeTokenPoint: Equatable, Sendable {
    /// Identifies the series for cumulative temporality (session, model, type). Kept on the
    /// Mac only, never sent (security.md 5.3).
    public var seriesKey: String
    public var type: ClaudeTokenType
    public var value: Double
    /// Cumulative series report totals; delta series (Claude Code's default) report the change.
    public var cumulative: Bool
    /// The point's `session.id` if it is a valid id ([A-Za-z0-9-], 1...64), to add it to that
    /// session's detail (security.md 5.4). Mac only, never sent.
    public var sessionID: String? = nil
}

public enum OTLPTokenUsage {
    public static let metricName = "claude_code.token.usage"
    /// Data points kept from one export; the rest are ignored.
    public static let maxPoints = 512
    static let maxTokens = 1e9

    /// Data points of `claude_code.token.usage` in an OTLP/HTTP JSON export
    /// (`ExportMetricsServiceRequest`). Malformed parts are skipped; nil if it is not JSON.
    public static func parse(_ data: Data) -> [ClaudeTokenPoint]? {
        guard data.count <= LocalHTTP.maxBodyBytes,
              let root = try? JSONDecoder().decode(OTLPRequest.self, from: data) else { return nil }
        var points: [ClaudeTokenPoint] = []
        for rm in root.resourceMetrics?.value ?? [] {
            for sm in rm.value?.scopeMetrics?.value ?? [] {
                for metric in sm.value?.metrics?.value ?? [] {
                    guard let m = metric.value, m.name?.value == metricName, let sum = m.sum?.value else { continue }
                    let cumulative = sum.aggregationTemporality?.value?.isCumulative ?? false
                    for dp in sum.dataPoints?.value ?? [] {
                        guard points.count < maxPoints else { return points }
                        guard let dp = dp.value else { continue }
                        let attrs = attributes(dp.attributes?.value ?? [])
                        guard let type = attrs["type"].flatMap(ClaudeTokenType.init(rawValue:)),
                              let value = dp.asInt?.value?.number ?? dp.asDouble?.value?.number,
                              value >= 0, value <= maxTokens else { continue }
                        let key = [attrs["session.id"] ?? "", attrs["model"] ?? "", type.rawValue]
                            .joined(separator: "|")
                        let session = attrs["session.id"].flatMap {
                            ClaudeHookEvent.isValidSessionID($0) ? $0 : nil
                        }
                        points.append(ClaudeTokenPoint(seriesKey: String(key.prefix(256)), type: type,
                                                       value: value, cumulative: cumulative,
                                                       sessionID: session))
                    }
                }
            }
        }
        return points
    }

    private static func attributes(_ list: [OTLPLossy<OTLPAttribute>]) -> [String: String] {
        var out: [String: String] = [:]
        for kv in list.prefix(64) {
            guard let key = kv.value?.key?.value, let s = kv.value?.value?.value?.stringValue?.value else { continue }
            out[key] = s
        }
        return out
    }
}

/// A field that decodes to nil instead of failing when it has the wrong type.
private struct OTLPLossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? decoder.singleValueContainer().decode(T.self) }
}

/// int64 comes as a JSON string in OTLP JSON, doubles as numbers. A bool is neither.
private struct OTLPNumber: Decodable {
    let number: Double?
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) {
            number = Double(s).flatMap { $0.isFinite ? $0 : nil }
        } else {
            let d = try c.decode(Double.self)
            number = d.isFinite ? d : nil
        }
    }
}

/// OTLP JSON may spell enums as numbers or names; 2 = cumulative.
private struct OTLPTemporality: Decodable {
    let isCumulative: Bool
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) {
            isCumulative = s == "AGGREGATION_TEMPORALITY_CUMULATIVE" || s == "2"
        } else {
            isCumulative = try c.decode(Int.self) == 2
        }
    }
}

private struct OTLPRequest: Decodable { var resourceMetrics: OTLPLossy<[OTLPLossy<OTLPResourceMetrics>]>? }
private struct OTLPResourceMetrics: Decodable { var scopeMetrics: OTLPLossy<[OTLPLossy<OTLPScopeMetrics>]>? }
private struct OTLPScopeMetrics: Decodable { var metrics: OTLPLossy<[OTLPLossy<OTLPMetric>]>? }
private struct OTLPMetric: Decodable { var name: OTLPLossy<String>?; var sum: OTLPLossy<OTLPSum>? }
private struct OTLPSum: Decodable {
    var aggregationTemporality: OTLPLossy<OTLPTemporality>?
    var dataPoints: OTLPLossy<[OTLPLossy<OTLPDataPoint>]>?
}
private struct OTLPDataPoint: Decodable {
    var attributes: OTLPLossy<[OTLPLossy<OTLPAttribute>]>?
    var asInt: OTLPLossy<OTLPNumber>?
    var asDouble: OTLPLossy<OTLPNumber>?
}
private struct OTLPAttribute: Decodable { var key: OTLPLossy<String>?; var value: OTLPLossy<OTLPAnyValue>? }
private struct OTLPAnyValue: Decodable { var stringValue: OTLPLossy<String>? }

// MARK: - Per-session totals

/// Token totals of one Claude Code session since DeckHost first saw it (security.md 5.3, 5.4):
/// input + cache creation, cache reads, output, each at most `maxTotal`. Lives in the session's
/// `ClaudeSessionInfo`, so it goes when the session goes, apart from the rate tracker's 10-minute
/// window and 256-series cap. Memory only.
public struct ClaudeSessionTokens: Equatable, Sendable {
    public static let maxTotal = TileRowInfo.maxTokens
    /// Cumulative series (model × type) remembered per session; points of further series are
    /// dropped.
    public static let maxSeries = 16

    public private(set) var input: Double = 0
    public private(set) var cached: Double = 0
    public private(set) var output: Double = 0
    /// Last total per cumulative series of this session, so a series the rate tracker dropped
    /// does not count from zero again.
    private var lastTotals: [String: Double] = [:]

    public init() {}

    /// Adds one point. A cumulative series counts from its first value (like
    /// `ClaudeTokenTracker`); a smaller total means it restarted and counts from zero.
    public mutating func add(_ p: ClaudeTokenPoint) {
        var tokens = p.value
        if p.cumulative {
            if let last = lastTotals[p.seriesKey] {
                tokens = p.value >= last ? p.value - last : p.value
            } else {
                guard lastTotals.count < Self.maxSeries else { return }
                tokens = 0
            }
            lastTotals[p.seriesKey] = p.value
        }
        guard tokens.isFinite, tokens > 0 else { return }
        switch p.type {
        case .input, .cacheCreation: input = min(input + tokens, Self.maxTotal)
        case .cacheRead: cached = min(cached + tokens, Self.maxTotal)
        case .output: output = min(output + tokens, Self.maxTotal)
        }
    }
}

// MARK: - Rate over time

/// Tokens per minute and the last 10 minutes as a small series.
public struct ClaudeTokenRate: Equatable, Sendable {
    /// All token types in the last 60 s.
    public var perMinute: Double
    public var outputPerMinute: Double
    public var cacheReadPerMinute: Double
    /// `ClaudeTokenTracker.buckets` totals, oldest first, each scaled to 0...1 by the largest.
    public var series: [Double]

    public init(perMinute: Double = 0, outputPerMinute: Double = 0, cacheReadPerMinute: Double = 0,
                series: [Double] = []) {
        self.perMinute = perMinute
        self.outputPerMinute = outputPerMinute
        self.cacheReadPerMinute = cacheReadPerMinute
        self.series = series
    }
}

/// Turns OTLP data points into token counts over time. Receipt time is used, not the point's
/// own timestamps, so a sender cannot place tokens in the past or future.
public struct ClaudeTokenTracker: Equatable, Sendable {
    public static let window: Double = 600
    public static let buckets = 20
    static let maxEvents = 4096
    static let maxSeries = 256

    struct Event: Equatable, Sendable {
        var at: Double
        var type: ClaudeTokenType
        var tokens: Double
    }

    private var events: [Event] = []
    /// Last total and when it was seen, per cumulative series.
    private var lastTotals: [String: LastTotal] = [:]
    private struct LastTotal: Equatable, Sendable { var total: Double; var seen: Double }
    /// True once any point arrived, so the tile can tell "no data yet" from "idle".
    public private(set) var hasData = false

    public init() {}

    public mutating func record(_ points: [ClaudeTokenPoint], at now: Double) {
        for p in points {
            var tokens = p.value
            if p.cumulative {
                let last = lastTotals[p.seriesKey]?.total
                // A smaller total means the series restarted: count it from zero.
                tokens = last.map { p.value >= $0 ? p.value - $0 : p.value } ?? 0
                if last == nil, lastTotals.count >= Self.maxSeries {
                    // Ended sessions leave stale series behind: forget those not seen in the window.
                    lastTotals = lastTotals.filter { now - $0.value.seen <= Self.window }
                }
                if last != nil || lastTotals.count < Self.maxSeries {
                    lastTotals[p.seriesKey] = LastTotal(total: p.value, seen: now)
                }
            }
            hasData = true
            guard tokens > 0 else { continue }
            events.append(Event(at: now, type: p.type, tokens: tokens))
        }
        prune(now: now)
    }

    private mutating func prune(now: Double) {
        events.removeAll { now - $0.at > Self.window }
        if events.count > Self.maxEvents { events.removeFirst(events.count - Self.maxEvents) }
    }

    public func rate(now: Double) -> ClaudeTokenRate {
        let lastMinute = events.filter { now - $0.at <= 60 && $0.at <= now }
        func sum(_ type: ClaudeTokenType?) -> Double {
            lastMinute.filter { type == nil || $0.type == type }.reduce(0) { $0 + $1.tokens }
        }
        let width = Self.window / Double(Self.buckets)
        var totals = Array(repeating: 0.0, count: Self.buckets)
        for e in events {
            let age = now - e.at
            guard age >= 0, age < Self.window else { continue }
            totals[Self.buckets - 1 - Int(age / width)] += e.tokens
        }
        let top = totals.max() ?? 0
        let series = totals.map { top > 0 ? ($0 / top * 1000).rounded() / 1000 : 0 }
        return ClaudeTokenRate(perMinute: sum(nil), outputPerMinute: sum(.output),
                               cacheReadPerMinute: sum(.cacheRead), series: series)
    }
}
