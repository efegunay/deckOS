import XCTest
@testable import DeckCore

/// Claude Code token rate over the local OTLP listener (protocol.md 7.6, security.md 5.3).
final class ClaudeTokensTests: XCTestCase {
    func request(_ body: String, headers: String = "Content-Type: application/json\r\n") -> Data {
        Data("POST /v1/metrics HTTP/1.1\r\nHost: 127.0.0.1:4318\r\n\(headers)Content-Length: \(body.utf8.count)\r\n\r\n\(body)".utf8)
    }

    // MARK: HTTP

    func testHTTPParsesCompleteRequest() {
        guard case .request(let r) = LocalHTTP.parse(request("{}")) else { return XCTFail() }
        XCTAssertEqual(r.method, "POST")
        XCTAssertEqual(r.path, "/v1/metrics")
        XCTAssertEqual(r.headers["content-type"], "application/json")
        XCTAssertEqual(r.body, Data("{}".utf8))
    }

    func testHTTPWaitsForHeadersAndBody() {
        let full = request(#"{"a":1}"#)
        XCTAssertEqual(LocalHTTP.parse(full.prefix(20)), .incomplete)
        XCTAssertEqual(LocalHTTP.parse(full.dropLast(2)), .incomplete)
    }

    func testHTTPRejects() {
        XCTAssertEqual(LocalHTTP.parse(Data("GARBAGE\r\n\r\n".utf8)), .reject(status: 400))
        XCTAssertEqual(LocalHTTP.parse(Data("POST /v1/metrics HTTP/1.1\r\n\r\n".utf8)), .reject(status: 411))
        XCTAssertEqual(LocalHTTP.parse(request("{}", headers: "Content-Encoding: gzip\r\n")), .reject(status: 415))
        XCTAssertEqual(LocalHTTP.parse(Data("POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n".utf8)),
                       .reject(status: 501))
        let huge = "POST / HTTP/1.1\r\nContent-Length: \(LocalHTTP.maxBodyBytes + 1)\r\n\r\n"
        XCTAssertEqual(LocalHTTP.parse(Data(huge.utf8)), .reject(status: 413))
        let longHeaders = Data(("POST / HTTP/1.1\r\nX: " + String(repeating: "a", count: LocalHTTP.maxHeaderBytes)).utf8)
        XCTAssertEqual(LocalHTTP.parse(longHeaders), .reject(status: 431))
    }

    func testMetricsRequestChecks() throws {
        func check(_ text: String) throws -> Int? {
            guard case .request(let r) = LocalHTTP.parse(Data(text.utf8)) else { throw XCTSkip("unparsed") }
            return LocalHTTP.checkMetricsRequest(r, port: 4318)
        }
        let json = "Content-Type: application/json\r\nContent-Length: 0\r\n\r\n"
        XCTAssertNil(try check("POST /v1/metrics HTTP/1.1\r\nHost: 127.0.0.1:4318\r\n" + json))
        XCTAssertNil(try check("POST /v1/metrics HTTP/1.1\r\nHost: LOCALHOST:4318\r\n" + json))
        // DNS rebinding: a web page's own name in Host.
        XCTAssertEqual(try check("POST /v1/metrics HTTP/1.1\r\nHost: evil.example:4318\r\n" + json), 421)
        XCTAssertEqual(try check("POST /v1/metrics HTTP/1.1\r\n" + json), 421)
        XCTAssertEqual(try check("POST /v1/traces HTTP/1.1\r\nHost: 127.0.0.1:4318\r\n" + json), 404)
        XCTAssertEqual(try check("OPTIONS /v1/metrics HTTP/1.1\r\nHost: 127.0.0.1:4318\r\n" + json), 405)
        XCTAssertEqual(try check("POST /v1/metrics HTTP/1.1\r\nHost: 127.0.0.1:4318\r\n"
                                 + "Content-Type: text/plain\r\nContent-Length: 0\r\n\r\n"), 415)
    }

    func testHTTPResponse() {
        let text = String(data: LocalHTTP.response(status: 200), encoding: .utf8)
        XCTAssertEqual(text, "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}")
    }

    // MARK: OTLP JSON

    func export(temporality: String = "1", points: String) -> Data {
        Data("""
        {"resourceMetrics":[{"resource":{"attributes":[{"key":"service.name","value":{"stringValue":"claude-code"}}]},
          "scopeMetrics":[{"scope":{"name":"com.anthropic.claude_code"},"metrics":[
            {"name":"claude_code.cost.usage","sum":{"dataPoints":[{"asDouble":0.5}]}},
            {"name":"claude_code.token.usage","unit":"tokens","sum":{"aggregationTemporality":\(temporality),
             "isMonotonic":true,"dataPoints":[\(points)]}}]}]}]}
        """.utf8)
    }

    func point(_ type: String, _ value: String, session: String = "s1", key: String = "asInt") -> String {
        """
        {"attributes":[{"key":"session.id","value":{"stringValue":"\(session)"}},
          {"key":"model","value":{"stringValue":"claude-opus-5-5"}},
          {"key":"type","value":{"stringValue":"\(type)"}}],
         "startTimeUnixNano":"1","timeUnixNano":"2","\(key)":\(value)}
        """
    }

    func testOTLPReadsTokenPointsOnly() throws {
        let data = export(points: [point("input", "\"1200\""), point("output", "300", key: "asDouble"),
                                   point("cacheRead", "\"9000\"")].joined(separator: ","))
        let points = try XCTUnwrap(OTLPTokenUsage.parse(data))
        XCTAssertEqual(points.map(\.type), [.input, .output, .cacheRead])
        XCTAssertEqual(points.map(\.value), [1200, 300, 9000])
        XCTAssertFalse(points[0].cumulative)
        XCTAssertEqual(points[0].seriesKey, "s1|claude-opus-5-5|input")
    }

    func testOTLPSkipsMalformedPoints() throws {
        let data = export(points: [point("input", "true"), point("weird", "\"5\""), point("output", "-4"),
                                   point("output", "\"abc\""), point("output", "\"2e10\""),
                                   point("cacheCreation", "\"7\"")].joined(separator: ","))
        let points = try XCTUnwrap(OTLPTokenUsage.parse(data))
        XCTAssertEqual(points.map(\.type), [.cacheCreation])
        XCTAssertNil(OTLPTokenUsage.parse(Data("nope".utf8)))
        XCTAssertEqual(OTLPTokenUsage.parse(Data(#"{"resourceMetrics":"x"}"#.utf8)), [])
    }

    func testOTLPTemporalitySpellings() throws {
        for t in ["2", "\"AGGREGATION_TEMPORALITY_CUMULATIVE\""] {
            XCTAssertEqual(try XCTUnwrap(OTLPTokenUsage.parse(export(temporality: t, points: point("input", "\"1\"")))).first?.cumulative, true)
        }
        XCTAssertEqual(try XCTUnwrap(OTLPTokenUsage.parse(export(temporality: "\"AGGREGATION_TEMPORALITY_DELTA\"",
                                                                 points: point("input", "\"1\"")))).first?.cumulative, false)
    }

    func testOTLPCapsPoints() throws {
        let many = Array(repeating: point("input", "\"1\""), count: OTLPTokenUsage.maxPoints + 10).joined(separator: ",")
        XCTAssertEqual(try XCTUnwrap(OTLPTokenUsage.parse(export(points: many))).count, OTLPTokenUsage.maxPoints)
    }

    // MARK: Tracker

    func p(_ type: ClaudeTokenType, _ v: Double, cumulative: Bool = false, key: String = "k") -> ClaudeTokenPoint {
        ClaudeTokenPoint(seriesKey: key + type.rawValue, type: type, value: v, cumulative: cumulative)
    }

    func testDeltaRatePerMinute() {
        var t = ClaudeTokenTracker()
        XCTAssertFalse(t.hasData)
        t.record([p(.input, 1000), p(.output, 200)], at: 1000)
        t.record([p(.cacheRead, 5000)], at: 1030)
        t.record([p(.input, 999)], at: 900)  // more than a minute before `now`
        let r = t.rate(now: 1050)
        XCTAssertTrue(t.hasData)
        XCTAssertEqual(r.perMinute, 6200)
        XCTAssertEqual(r.outputPerMinute, 200)
        XCTAssertEqual(r.cacheReadPerMinute, 5000)
        XCTAssertEqual(r.series.count, ClaudeTokenTracker.buckets)
        XCTAssertEqual(r.series.max(), 1)
        XCTAssertEqual(t.rate(now: 1200).perMinute, 0, "a quiet minute drops to zero")
        XCTAssertEqual(t.rate(now: 2000).series, Array(repeating: 0, count: ClaudeTokenTracker.buckets))
    }

    func testCumulativeSeriesBecomeDeltas() {
        var t = ClaudeTokenTracker()
        t.record([p(.input, 500, cumulative: true)], at: 100)   // first total: baseline only
        t.record([p(.input, 800, cumulative: true)], at: 110)   // +300
        t.record([p(.input, 50, cumulative: true)], at: 120)    // restart: +50
        XCTAssertEqual(t.rate(now: 120).perMinute, 350)
    }

    func testStaleCumulativeSeriesAreForgotten() {
        var t = ClaudeTokenTracker()
        for i in 0..<ClaudeTokenTracker.maxSeries {
            t.record([p(.input, 10, cumulative: true, key: "old\(i)")], at: 0)
        }
        // Long after the old sessions ended, a new session still gets a baseline.
        t.record([p(.input, 100, cumulative: true, key: "new")], at: 10_000)
        t.record([p(.input, 400, cumulative: true, key: "new")], at: 10_010)
        XCTAssertEqual(t.rate(now: 10_010).perMinute, 300)
    }

    func testCountRoundsAtBoundaries() {
        XCTAssertEqual(DashboardState.count(999.4), "999")
        XCTAssertEqual(DashboardState.count(999.6), "1,0 bin")
        XCTAssertEqual(DashboardState.count(999_960), "1,0 mn")
    }

    func testSeriesBucketsOldestFirst() {
        var t = ClaudeTokenTracker()
        t.record([p(.output, 100)], at: 0)
        t.record([p(.output, 50)], at: 590)
        let s = t.rate(now: 595).series
        XCTAssertEqual(s.first, 1)
        XCTAssertEqual(s.last, 0.5)
    }

    // MARK: Tile

    func testTokenRateTile() {
        let d = DashboardState(tokens: ClaudeTokenRate(perMinute: 18_400, outputPerMinute: 2_100,
                                                       cacheReadPerMinute: 12_900, series: [0, 0.5, 1]))
        let s = d.state(for: .claudeTokenRate, title: nil, overVPN: false, pairedDevices: 1)
        XCTAssertEqual(s.title, "Claude token/dk")
        XCTAssertEqual(s.subtitle, "18,4 bin\nçıktı 2,1 bin · önbellek 12,9 bin")
        XCTAssertEqual(s.series, [0, 0.5, 1])
        XCTAssertNil(s.value)
        XCTAssertEqual(DashboardState().state(for: .claudeTokenRate, title: nil, overVPN: false, pairedDevices: 1).subtitle,
                       "Veri bekleniyor")
        XCTAssertEqual(DashboardState.count(850), "850")
        XCTAssertEqual(DashboardState.count(1_250_000), "1,2 mn")
    }

    func testSeriesPatchCoding() throws {
        let patch = ControlStatePatch(diff: ControlState(series: [0, 1]), ControlState(series: [1, 0.5]))
        XCTAssertEqual(patch.series, .set([1, 0.5]))
        let back = try JSONDecoder().decode(ControlStatePatch.self, from: JSONEncoder().encode(patch))
        XCTAssertEqual(ControlState(series: [0, 1]).applying(back).series, [1, 0.5])
        let cleared = ControlStatePatch(diff: ControlState(series: [1]), ControlState())
        XCTAssertEqual(String(data: try JSONEncoder().encode(cleared), encoding: .utf8), #"{"series":null}"#)
    }
}
