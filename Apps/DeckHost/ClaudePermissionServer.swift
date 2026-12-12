import Darwin
import DeckCore
import Foundation
import os

/// The Mac-local channel of the Claude Code permission hook (security.md 5.5): a Unix socket at
/// `~/Library/Application Support/deckOS/run/claude.sock` (folder 0700, socket 0600), never a
/// TCP port. Only processes of this user get in (`getpeereid`, i.e. `LOCAL_PEERCRED`). One HTTP
/// request per connection (`POST /v1/permission`, the hook input as body); the answer is one
/// word: `allow`, `deny` or `none`. Anything that goes wrong is answered `none` or not at all,
/// and the script then prints nothing, so Claude Code asks in the terminal. Main queue only.
final class ClaudePermissionServer {
    /// A parsed request from the hook; answer it with `reply(client, _)`.
    var onRequest: (_ client: Int, _ request: ClaudePermissionRequest) -> Void = { _, _ in }
    /// The hook closed the socket before it got an answer (answered in the terminal, turn
    /// interrupted, timeout).
    var onClosed: (_ client: Int) -> Void = { _ in }
    /// A `POST /v1/chat` from the session hook script (security.md 5.16 "Chat view"): the
    /// sender's process id as the kernel reports it (`LOCAL_PEERPID`) and the raw hook input.
    /// Answered at once; nothing goes back to Claude Code.
    var onChat: (_ peerPID: pid_t, _ body: Data) -> Void = { _, _ in }
    /// Why the socket is not open, for the menu.
    private(set) var failure: String?
    var onFailureChange: () -> Void = {}

    /// Connections at once (4 open prompts and a few being read); more are closed at once.
    static let maxClients = 8
    /// A connection that has not sent a whole request by then is closed.
    static let readTimeout: TimeInterval = 10
    /// A waiting connection is closed after this even if nothing answered it; the prompt itself
    /// expires after 60 s and the script gives up after 65 s.
    static let waitLimit: TimeInterval = 70

    static var socketPath: String {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(ClaudePermission.socketPathInHome).path
    }

    private final class Client {
        let fd: Int32
        let source: DispatchSourceRead
        /// From the kernel at accept; 0 if it could not be read.
        var peerPID: pid_t = 0
        var buffer = Data()
        /// The request was handed to `onRequest`; only `reply` or a close ends it now.
        var waiting = false
        init(fd: Int32, source: DispatchSourceRead) {
            self.fd = fd
            self.source = source
        }
    }

    private let log = Logger(subsystem: "com.efegunay.deckos.host", category: "claude-permission")
    private var listenFD: Int32 = -1
    private var listenSource: DispatchSourceRead?
    private var clients: [Int: Client] = [:]
    private var nextClient = 1

    func start() {
        let path = Self.socketPath
        let dir = (path as NSString).deletingLastPathComponent
        do {
            try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        } catch {
            return fail("Could not create the socket folder.")
        }
        // The folder must be a real folder of this user (not a link), and 0700.
        var info = stat()
        guard lstat(dir, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR, info.st_uid == getuid() else {
            return fail("The socket folder does not belong to this user.")
        }
        _ = chmod(dir, 0o700)

        // Stale socket rule (security.md 5.5, 8).
        let state: ClaudePermission.SocketPathState
        if lstat(path, &info) != 0 {
            guard errno == ENOENT else { return fail("Could not read the socket path.") }
            state = .missing
        } else if (info.st_mode & S_IFMT) != S_IFSOCK {
            state = .notSocket
        } else {
            let mine = info.st_uid == getuid()
            state = .socket(ownedByMe: mine, accepting: mine && Self.accepts(path))
        }
        switch ClaudePermission.socketSetup(path: path, state: state) {
        case .refuse(let reason):
            return fail(reason)
        case .removeStaleThenCreate:
            log.notice("removing a stale Claude permission socket")
            guard unlink(path) == 0 else { return fail("Could not delete the old socket.") }
        case .create:
            break
        }

        let s = socket(AF_UNIX, SOCK_STREAM, 0)
        guard s >= 0 else { return fail("Could not open the socket.") }
        _ = fcntl(s, F_SETFD, FD_CLOEXEC)
        guard var address = Self.socketAddress(path) else {
            Darwin.close(s)
            return fail("Socket path too long (104-byte limit).")
        }
        // 0600 from the start: no moment in which another user could connect.
        let oldMask = umask(0o177)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        umask(oldMask)
        guard bound == 0, chmod(path, 0o600) == 0, Darwin.listen(s, 8) == 0 else {
            Darwin.close(s)
            return fail("Could not open the socket.")
        }
        _ = fcntl(s, F_SETFL, fcntl(s, F_GETFL) | O_NONBLOCK)
        listenFD = s
        let source = DispatchSource.makeReadSource(fileDescriptor: s, queue: .main)
        source.setEventHandler { [weak self] in self?.acceptAll() }
        source.setCancelHandler { Darwin.close(s) }
        source.resume()
        listenSource = source
        if failure != nil {
            failure = nil
            onFailureChange()
        }
    }

    /// Sends DeckHost's answer and closes the connection. Does nothing for a gone client.
    func reply(_ client: Int, _ answer: ClaudeHookAnswer) {
        guard let c = clients[client] else { return }
        let data = ClaudePermission.response(answer)
        data.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                let n = Darwin.write(c.fd, raw.baseAddress! + offset, raw.count - offset)
                if n > 0 {
                    offset += n
                } else if n < 0, errno == EINTR {
                    continue
                } else {
                    break   // The script gets no answer: it prints nothing.
                }
            }
        }
        drop(client, notify: false)
    }

    // MARK: Connections

    private func fail(_ reason: String) {
        log.error("Claude permission socket off: \(reason, privacy: .public)")
        failure = "Claude permission prompts are off: \(reason)"
        onFailureChange()
    }

    private func acceptAll() {
        while true {
            let c = Darwin.accept(listenFD, nil, nil)
            if c < 0 { return }    // EAGAIN: nothing more to accept
            // Only this user's processes (security.md 5.5).
            var uid: uid_t = 0
            var gid: gid_t = 0
            guard getpeereid(c, &uid, &gid) == 0, uid == getuid() else {
                log.notice("refused a Claude permission client of another user")
                Darwin.close(c)
                continue
            }
            guard clients.count < Self.maxClients else {
                Darwin.close(c)
                continue
            }
            _ = fcntl(c, F_SETFD, FD_CLOEXEC)
            _ = fcntl(c, F_SETFL, fcntl(c, F_GETFL) | O_NONBLOCK)
            var one: Int32 = 1
            setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
            let id = nextClient
            nextClient += 1
            let source = DispatchSource.makeReadSource(fileDescriptor: c, queue: .main)
            source.setEventHandler { [weak self] in self?.readAvailable(id) }
            source.setCancelHandler { Darwin.close(c) }
            let client = Client(fd: c, source: source)
            var pid: pid_t = 0
            var length = socklen_t(MemoryLayout<pid_t>.size)
            if getsockopt(c, SOL_LOCAL, LOCAL_PEERPID, &pid, &length) == 0 { client.peerPID = pid }
            clients[id] = client
            source.resume()
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.readTimeout) { [weak self] in
                guard let self, let client = self.clients[id], !client.waiting else { return }
                self.drop(id, notify: false)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.waitLimit) { [weak self] in
                guard let self, let client = self.clients[id] else { return }
                self.drop(id, notify: client.waiting)
            }
        }
    }

    private func readAvailable(_ id: Int) {
        guard let c = clients[id] else { return }
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while clients[id] != nil {
            let n = Darwin.read(c.fd, &chunk, chunk.count)
            if n > 0 {
                // After the request nothing more is expected; extra bytes are ignored.
                guard !c.waiting else { continue }
                c.buffer.append(contentsOf: chunk[0..<n])
                handleBuffer(id, c)
            } else if n == 0 {
                // The script went away (Claude Code stopped the hook) or sent half a request.
                return drop(id, notify: c.waiting)
            } else {
                if errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR { return }
                return drop(id, notify: c.waiting)
            }
        }
    }

    private func handleBuffer(_ id: Int, _ c: Client) {
        switch LocalHTTP.parse(c.buffer) {
        case .incomplete:
            return
        case .reject:
            return reply(id, .noDecision)
        case .request(let r) where r.path == ClaudeChat.requestPath:
            // The chat route: the hook input goes to the chat, then one answer (5.16). The
            // sender's parents are walked before the answer lets the hook's curl exit.
            let pid = c.peerPID
            if ClaudeChat.checkRequest(r) == nil, pid > 0 { onChat(pid, r.body) }
            reply(id, .noDecision)
        case .request(let r):
            c.buffer = Data()
            guard ClaudePermission.checkRequest(r) == nil,
                  let request = ClaudePermissionRequest.parse(r.body, home: NSHomeDirectory()) else {
                // Malformed input never becomes a prompt (security.md 5.5).
                return reply(id, .noDecision)
            }
            c.waiting = true
            onRequest(id, request)
        }
    }

    private func drop(_ id: Int, notify: Bool) {
        guard let c = clients.removeValue(forKey: id) else { return }
        c.source.cancel()
        if notify { onClosed(id) }
    }

    // MARK: Socket helpers

    private static func socketAddress(_ path: String) -> sockaddr_un? {
        var address = sockaddr_un()
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard ClaudePermission.fitsSunPath(path), path.utf8.count < capacity else { return nil }
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: path.utf8)
            raw[path.utf8.count] = 0
        }
        return address
    }

    /// True if something listens on the socket (another DeckHost); a stale socket refuses.
    private static func accepts(_ path: String) -> Bool {
        guard var address = socketAddress(path) else { return false }
        let s = socket(AF_UNIX, SOCK_STREAM, 0)
        guard s >= 0 else { return false }
        defer { Darwin.close(s) }
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        return result == 0
    }
}
