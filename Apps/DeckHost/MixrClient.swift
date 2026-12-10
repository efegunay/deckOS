import Darwin
import DeckCore
import Foundation
import os

/// Client for Mixr's local control API (protocol.md 9, security.md 8): a Unix domain socket in
/// Mixr's Application Support folder, one JSON object per line. Mixr owns audio; DeckHost only
/// sends typed requests with values from its own config or clamped fader/rotary numbers (K3).
///
/// While Mixr is not running the socket is missing: `state.connected` is false, Mixr controls
/// show "Mixr kapalı", and the client retries every 5 s (protocol.md 9.1). Main queue only.
final class MixrClient {
    private(set) var state = MixrState()
    /// Called after `state` changed (connect, disconnect, reply or event).
    var onChange: () -> Void = {}

    private let socketPath: String
    private let log = Logger(subsystem: "com.efegunay.deckos.host", category: "mixr")
    private var fd: Int32 = -1
    private var readSource: DispatchSourceRead?
    private var lines = MixrLineBuffer()
    private var unsent = Data()
    private var nextID = 1
    private var helloID: Int?
    /// Completion of each request waiting for its reply, by request id.
    private var pending: [Int: (Bool) -> Void] = [:]
    private var retryTimer: Timer?
    /// When the current connection sent `hello`; one that gets no answer is dropped.
    private var helloSentAt: Date?

    /// Most bytes queued for Mixr before the connection is treated as stuck.
    private static let maxUnsentBytes = 256 * 1024

    init(socketPath: String = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(MixrAPI.socketPathInHome).path) {
        self.socketPath = socketPath
    }

    func start() {
        connect()
        let timer = Timer(timeInterval: MixrAPI.retrySeconds, repeats: true) { [weak self] _ in
            guard let self else { return }
            // A Mixr that accepted but never answered `hello` counts as not running.
            if self.fd >= 0, !self.state.connected, let sent = self.helloSentAt,
               Date().timeIntervalSince(sent) >= MixrAPI.retrySeconds {
                self.disconnect("no answer to hello")
            }
            if self.fd < 0 { self.connect() }
        }
        RunLoop.main.add(timer, forMode: .common)
        retryTimer = timer
    }

    /// Sends a request; `completion(false)` if Mixr is not connected, answers with an error or
    /// the connection drops before the answer.
    func send(_ request: MixrRequest, completion: @escaping (Bool) -> Void = { _ in }) {
        guard fd >= 0, state.connected else { return completion(false) }
        let id = takeID()
        pending[id] = completion
        write(request.line(id: id))
        // Volume moves at once, so quick rotary turns add up before Mixr's answer arrives;
        // Mixr's reply or event then sets the real value.
        let before = state
        switch request {
        case .appSetVolume(let appID, let volume):
            if let i = state.apps.firstIndex(where: { $0.appID == appID }) {
                state.apps[i].volume = min(1, max(0, volume))
            }
        case .outputSetVolume(let volume):
            state.output?.volume = min(1, max(0, volume))
        default:
            break
        }
        if state != before { onChange() }
    }

    // MARK: Connection

    private func connect() {
        guard fd < 0 else { return }
        var address = sockaddr_un()
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard socketPath.utf8.count < capacity else {
            log.error("Mixr socket path is too long")
            return
        }
        // Only a socket owned by this user (security.md 8); a missing one means Mixr is off.
        var info = stat()
        guard lstat(socketPath, &info) == 0, (info.st_mode & S_IFMT) == S_IFSOCK, info.st_uid == getuid() else {
            return
        }
        let s = socket(AF_UNIX, SOCK_STREAM, 0)
        guard s >= 0 else { return }
        _ = fcntl(s, F_SETFD, FD_CLOEXEC)
        var one: Int32 = 1
        setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let path = socketPath
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: path.utf8)
            raw[path.utf8.count] = 0
        }
        // A local socket connects at once or fails (no listener); no need to wait.
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else {
            Darwin.close(s)
            return
        }
        _ = fcntl(s, F_SETFL, fcntl(s, F_GETFL) | O_NONBLOCK)
        fd = s
        lines = MixrLineBuffer()
        unsent = Data()
        let source = DispatchSource.makeReadSource(fileDescriptor: s, queue: .main)
        source.setEventHandler { [weak self] in self?.readAvailable() }
        source.setCancelHandler { Darwin.close(s) }
        source.resume()
        readSource = source
        let id = takeID()
        helloID = id
        helloSentAt = Date()
        write(MixrRequest.hello(client: "DeckHost/\(Self.version)").line(id: id))
    }

    private func disconnect(_ reason: String) {
        guard fd >= 0 else { return }
        log.notice("Mixr connection closed: \(reason, privacy: .public)")
        readSource?.cancel()
        readSource = nil
        fd = -1
        helloID = nil
        let waiting = pending
        pending.removeAll()
        for completion in waiting.values { completion(false) }
        state = MixrState()
        onChange()
    }

    private func takeID() -> Int {
        defer { nextID += 1 }
        return nextID
    }

    private static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    // MARK: I/O

    private func write(_ data: Data) {
        guard fd >= 0 else { return }
        unsent.append(data)
        guard unsent.count <= Self.maxUnsentBytes else { return disconnect("Mixr stopped reading") }
        flush()
    }

    /// Writes what the socket takes now; the rest goes out on the next write or read. Requests
    /// are small and Mixr answers each one, so the queue does not grow in practice.
    private func flush() {
        while fd >= 0, !unsent.isEmpty {
            let written = unsent.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
            if written > 0 {
                unsent.removeFirst(written)
            } else if written < 0, errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR {
                return
            } else {
                return disconnect("write failed")
            }
        }
    }

    private func readAvailable() {
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        while fd >= 0 {
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count > 0 {
                guard let complete = lines.append(Data(buffer[0..<count])) else {
                    return disconnect("line too long")
                }
                for line in complete where fd >= 0 { handle(line) }
            } else if count == 0 {
                return disconnect("Mixr quit")
            } else {
                if errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR { break }
                return disconnect("read failed")
            }
        }
        flush()
    }

    private func handle(_ line: Data) {
        guard let message = MixrMessage.decode(line) else { return disconnect("bad message") }
        if let re = message.re, re == helloID {
            helloID = nil
            guard case .hello(_, let api) = message, api == MixrAPI.version else {
                return disconnect("Mixr API version not supported")
            }
            state.connected = true
            log.notice("Connected to Mixr")
            // Initial state, then events keep it current (protocol.md 9.3).
            for request: MixrRequest in [.subscribe(MixrTopic.allCases), .appsList, .outputGet, .devicesList] {
                write(request.line(id: takeID()))
            }
            onChange()
            return
        }
        guard state.connected else { return disconnect("message before hello") }
        if let re = message.re, let completion = pending.removeValue(forKey: re) {
            if case .error(_, let code) = message {
                log.notice("Mixr refused a request: \(code, privacy: .public)")
                completion(false)
            } else {
                completion(true)
            }
        }
        let before = state
        state.apply(message)
        if state != before { onChange() }
    }
}
