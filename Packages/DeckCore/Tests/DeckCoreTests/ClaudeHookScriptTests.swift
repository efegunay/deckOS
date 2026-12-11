import Foundation
import XCTest
@testable import DeckCore
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// The `deckos-claude-permission` script (security.md 5.5): it prints the fixed allow/deny JSON
/// only for DeckHost's `allow`/`deny`, and nothing (exit 0) in every other case, so Claude Code
/// asks in the terminal. Runs the real script with /bin/sh against a fake DeckHost socket.
final class ClaudeHookScriptTests: XCTestCase {
    var home: URL!

    override func setUpWithError() throws {
        home = try Self.makeShortHome()
        // The socket path the script builds from HOME must fit sun_path (104 bytes on macOS).
        XCTAssertTrue(ClaudePermission.fitsSunPath(socketPath), "test socket path too long: \(socketPath)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: home)
    }

    var runDir: URL { home.appendingPathComponent("Library/Application Support/deckOS/run", isDirectory: true) }
    var socketPath: String { runDir.appendingPathComponent("claude.sock").path }

    let input = Data(#"{"hook_event_name":"PermissionRequest","tool_name":"Bash","permission_mode":"default","tool_input":{"command":"ls"}}"#.utf8)

    func testScriptTextKeepsTheRules() {
        let s = ClaudePermission.hookScript
        XCTAssertTrue(s.hasPrefix("#!/bin/sh\n"))
        XCTAssertTrue(s.contains(ClaudePermission.allowOutput))
        XCTAssertTrue(s.contains(ClaudePermission.denyOutput))
        XCTAssertTrue(s.contains("-m \(ClaudePermission.scriptWaitSeconds) "))
        XCTAssertTrue(s.contains("--unix-socket"))
        XCTAssertTrue(s.contains(ClaudePermission.requestPath))
        XCTAssertTrue(s.contains("\(ClaudePermission.maxInputBytes)"))
        XCTAssertTrue(s.contains("/" + ClaudePermission.socketPathInHome.split(separator: "/").last!))
        XCTAssertFalse(s.contains("updatedPermissions"))
        XCTAssertFalse(s.contains("updatedInput"))
        XCTAssertFalse(s.contains("exit 1"))
        XCTAssertFalse(s.contains("exit 2"), "exit 2 would block the tool")
        XCTAssertLessThan(ClaudePermission.scriptWaitSeconds, ClaudePermission.hookTimeoutSeconds)
        XCTAssertGreaterThan(Double(ClaudePermission.scriptWaitSeconds), ClaudePermission.lifetime)
    }

    func testScriptParses() throws {
        let r = try runScript(arguments: ["-n"])
        XCTAssertEqual(r.status, 0, r.stderr)
    }

    func testNoSocketPrintsNothing() throws {
        let r = try runScript()
        XCTAssertEqual(r.status, 0)
        XCTAssertEqual(r.stdout, "")
        // The run folder without a socket.
        try FileManager.default.createDirectory(at: runDir, withIntermediateDirectories: true)
        XCTAssertEqual(try runScript().stdout, "")
    }

    func testAFileThatIsNotASocketPrintsNothing() throws {
        try FileManager.default.createDirectory(at: runDir, withIntermediateDirectories: true)
        _ = FileManager.default.createFile(atPath: socketPath, contents: Data("allow".utf8))
        let r = try runScript()
        XCTAssertEqual(r.status, 0)
        XCTAssertEqual(r.stdout, "")
    }

    func testAllowDenyAndEverythingElse() throws {
        try requireCurl()
        let cases: [(String, String)] = [
            ("allow", ClaudePermission.allowOutput + "\n"),
            ("deny", ClaudePermission.denyOutput + "\n"),
            ("none", ""),
            ("", ""),
            ("allowed", ""),
            ("ALLOW", ""),
            ("{\"behavior\":\"allow\"}", ""),
        ]
        for (word, expected) in cases {
            let server = try FakeDeckHost(path: socketPath, answer: word)
            let r = try runScript()
            server.stop()
            XCTAssertEqual(r.status, 0, word)
            XCTAssertEqual(r.stdout, expected, word)
            XCTAssertEqual(server.bodies, [input], "the hook input goes unchanged: \(word)")
            XCTAssertEqual(server.lines.first, "POST /v1/permission HTTP/1.1")
            try? FileManager.default.removeItem(atPath: socketPath)
        }
    }

    func testHTTPErrorPrintsNothing() throws {
        try requireCurl()
        let server = try FakeDeckHost(path: socketPath, answer: "allow", status: 500)
        defer { server.stop() }
        XCTAssertEqual(try runScript().stdout, "")
    }

    func testInputOverOneMiBIsNotSent() throws {
        try requireCurl()
        let server = try FakeDeckHost(path: socketPath, answer: "allow")
        defer { server.stop() }
        let big = Data(repeating: UInt8(ascii: "a"), count: ClaudePermission.maxInputBytes + 1)
        let r = try runScript(stdin: big)
        XCTAssertEqual(r.status, 0)
        XCTAssertEqual(r.stdout, "")
        XCTAssertEqual(server.connections, 0)
        // Exactly 1 MiB still goes.
        let exact = Data(repeating: UInt8(ascii: "a"), count: ClaudePermission.maxInputBytes)
        XCTAssertEqual(try runScript(stdin: exact).stdout, ClaudePermission.allowOutput + "\n")
    }

    func testSymlinkedSocketPrintsNothing() throws {
        try requireCurl()
        let real = home.appendingPathComponent("real.sock").path
        let server = try FakeDeckHost(path: real, answer: "allow")
        defer { server.stop() }
        try FileManager.default.createDirectory(at: runDir, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: socketPath, withDestinationPath: real)
        XCTAssertEqual(try runScript().stdout, "")
        XCTAssertEqual(server.connections, 0)
    }

    /// Claude Code stops the hook when the prompt is answered in the terminal: curl must stop
    /// too, so DeckHost sees the socket close and clears the card (security.md 5.5).
    func testStoppedHookClosesTheSocket() throws {
        try requireCurl()
        let server = try FakeDeckHost(path: socketPath, answer: "allow", hang: true)
        defer { server.stop() }
        let script = home.appendingPathComponent("deckos-claude-permission")
        try Data(ClaudePermission.hookScript.utf8).write(to: script)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = [script.path]
        p.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin", "TMPDIR": home.path]
        let inPipe = Pipe(), outPipe = Pipe()
        p.standardInput = inPipe
        p.standardOutput = outPipe
        try p.run()
        inPipe.fileHandleForWriting.write(input)
        try inPipe.fileHandleForWriting.close()
        var deadline = Date().addingTimeInterval(10)
        while server.bodies.isEmpty, Date() < deadline { usleep(10_000) }
        XCTAssertEqual(server.bodies.count, 1)
        p.terminate()
        p.waitUntilExit()
        deadline = Date().addingTimeInterval(5)
        while !server.peerClosed, Date() < deadline { usleep(10_000) }
        XCTAssertTrue(server.peerClosed, "curl kept the socket open after the hook was stopped")
        XCTAssertEqual(outPipe.fileHandleForReading.readDataToEndOfFile(), Data())
    }

    /// A long socket path is a clear error from the fake host, never a crash of the test process.
    func testFakeHostRejectsAPathThatDoesNotFitSunPath() throws {
        let long = home.appendingPathComponent(String(repeating: "x", count: ClaudePermission.sunPathBytes)).path
        XCTAssertThrowsError(try FakeDeckHost(path: long, answer: "allow")) { error in
            XCTAssertEqual(error as? FakeDeckHost.PathTooLong, FakeDeckHost.PathTooLong(path: long))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: long))
    }

    // MARK: Helpers

    /// A short, unique, owner-only HOME under /tmp. FileManager.temporaryDirectory on macOS is
    /// the long per-user /var/folders/... path (it ignores TMPDIR), and with the fixed
    /// "Library/Application Support/deckOS/run/claude.sock" under it the socket path passes the
    /// 104-byte sun_path limit. mkdtemp makes the folder with mode 0700 and a random name.
    static func makeShortHome() throws -> URL {
        var template = Array("/tmp/dk.XXXXXX".utf8CString)
        let made = template.withUnsafeMutableBufferPointer { buf -> Bool in
            guard let base = buf.baseAddress else { return false }
            return mkdtemp(base) != nil
        }
        guard made else { throw CocoaError(.fileWriteUnknown) }
        let path = String(cString: template)
        // /tmp is a link to /private/tmp on macOS: use the real path so the script's checks
        // (folder is not a link, owned by this user) see the same folders the test made.
        return URL(fileURLWithPath: path, isDirectory: true).resolvingSymlinksInPath()
    }

    func requireCurl() throws {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/curl") else {
            // CI installs curl, so a missing curl there is a failure, not a skip.
            if ProcessInfo.processInfo.environment["CI"] != nil {
                XCTFail("/usr/bin/curl is missing in CI"); throw XCTSkip("no curl")
            }
            throw XCTSkip("/usr/bin/curl is not installed here")
        }
    }

    struct Result { var status: Int32; var stdout: String; var stderr: String }

    func runScript(arguments: [String] = [], stdin: Data? = nil) throws -> Result {
        let script = home.appendingPathComponent("deckos-claude-permission")
        try Data(ClaudePermission.hookScript.utf8).write(to: script)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = arguments + [script.path]
        p.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin", "TMPDIR": home.path]
        let inPipe = Pipe(), outPipe = Pipe(), errPipe = Pipe()
        p.standardInput = inPipe
        p.standardOutput = outPipe
        p.standardError = errPipe
        try p.run()
        let data = stdin ?? input
        let writer = Thread {
            inPipe.fileHandleForWriting.write(data)
            try? inPipe.fileHandleForWriting.close()
        }
        writer.start()
        let group = DispatchGroup()
        final class Box: @unchecked Sendable { var data = Data() }
        let out = Box()
        group.enter()
        let reader = Thread {
            out.data = outPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        reader.start()
        let err = errPipe.fileHandleForReading.readDataToEndOfFile()
        let deadline = Date().addingTimeInterval(30)
        while p.isRunning, Date() < deadline { usleep(10_000) }
        if p.isRunning { p.terminate(); XCTFail("script did not finish") }
        p.waitUntilExit()
        group.wait()
        return Result(status: p.terminationStatus, stdout: String(decoding: out.data, as: UTF8.self),
                      stderr: String(decoding: err, as: UTF8.self))
    }
}

/// A one-request-at-a-time HTTP server on a Unix socket, answering one word like DeckHost.
final class FakeDeckHost: @unchecked Sendable {
    private let fd: Int32
    private let lock = NSLock()
    private var _bodies: [Data] = []
    private var _lines: [String] = []
    private var _connections = 0
    private var _peerClosed = false
    private var thread: Thread?

    var bodies: [Data] { lock.lock(); defer { lock.unlock() }; return _bodies }
    var lines: [String] { lock.lock(); defer { lock.unlock() }; return _lines }
    var connections: Int { lock.lock(); defer { lock.unlock() }; return _connections }
    /// With `hang`, set once the client closed its end without getting an answer.
    var peerClosed: Bool { lock.lock(); defer { lock.unlock() }; return _peerClosed }

    /// The socket path does not fit `sun_path` with its NUL.
    struct PathTooLong: Error, Equatable { let path: String }

    init(path: String, answer: String, status: Int = 200, hang: Bool = false) throws {
        var addr = sockaddr_un()
        // Checked before anything is made: copying a longer path would overrun sun_path.
        guard path.utf8.count < MemoryLayout.size(ofValue: addr.sun_path) else { throw PathTooLong(path: path) }
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent,
                                                withIntermediateDirectories: true)
        #if canImport(Glibc)
        let s = socket(AF_UNIX, Int32(SOCK_STREAM.rawValue), 0)
        #else
        let s = socket(AF_UNIX, SOCK_STREAM, 0)
        #endif
        guard s >= 0 else { throw CocoaError(.fileWriteUnknown) }
        addr.sun_family = sa_family_t(AF_UNIX)
        #if canImport(Darwin)
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        #endif
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.copyBytes(from: path.utf8)
            raw[path.utf8.count] = 0
        }
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0, listen(s, 4) == 0 else { close(s); throw CocoaError(.fileWriteUnknown) }
        fd = s
        let t = Thread { [self] in serve(answer: answer, status: status, hang: hang) }
        thread = t
        t.start()
    }

    private func serve(answer: String, status: Int, hang: Bool) {
        while true {
            let c = accept(fd, nil, nil)
            guard c >= 0 else { return }
            lock.lock(); _connections += 1; lock.unlock()
            var buffer = Data()
            var chunk = [UInt8](repeating: 0, count: 64 * 1024)
            loop: while true {
                let n = read(c, &chunk, chunk.count)
                guard n > 0 else { break }
                buffer.append(contentsOf: chunk[0..<n])
                switch LocalHTTP.parse(buffer) {
                case .incomplete: continue
                case .reject: break loop
                case .request(let r):
                    let head = String(decoding: buffer.prefix(while: { $0 != 13 }), as: UTF8.self)
                    lock.lock(); _bodies.append(r.body); _lines.append(head); lock.unlock()
                    if hang {
                        while read(c, &chunk, chunk.count) > 0 {}
                        lock.lock(); _peerClosed = true; lock.unlock()
                        break loop
                    }
                    // Any word, not only the three DeckHost uses, to test the script's matching.
                    let reason = status == 200 ? "OK" : "Error"
                    let raw = Data("HTTP/1.1 \(status) \(reason)\r\nContent-Length: \(answer.utf8.count)\r\n\r\n\(answer)".utf8)
                    raw.withUnsafeBytes { _ = write(c, $0.baseAddress, $0.count) }
                    break loop
                }
            }
            close(c)
        }
    }

    func stop() {
        shutdown(fd, Int32(SHUT_RDWR))
        close(fd)
    }
}
