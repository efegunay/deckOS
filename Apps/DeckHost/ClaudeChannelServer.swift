import Darwin
import DeckCore
import Foundation
import os

/// DeckHost's side of the Claude Code channel (security.md 5.16): a Unix socket at
/// `~/Library/Application Support/deckOS/run/channel.sock` (folder 0700, socket 0600) that only
/// DeckHost's own `--claude-channel` helpers may use. DeckHost reads the peer itself
/// (`getpeereid`, `LOCAL_PEERPID`, `proc_pidpath`, the parent's pid and working folder) and
/// trusts nothing the helper says; the helper never sends a byte. DeckHost writes one-line
/// `{"text": ...}` frames. Main queue only.
final class ClaudeChannelServer {
    static let socketPathInHome = "Library/Application Support/deckOS/run/channel.sock"
    static var socketPath: String {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(socketPathInHome).path
    }

    /// A verified helper connected: its Claude Code session's pid and working folder. False
    /// closes it (the registry is full).
    var onConnect: (_ id: Int, _ claudePID: Int32, _ cwd: String?) -> Bool = { _, _, _ in false }
    /// A helper went away (Claude Code quit, or it sent a byte).
    var onDisconnect: (_ id: Int) -> Void = { _ in }
    /// Why the socket is not open, for the menu.
    private(set) var failure: String?
    var onFailureChange: () -> Void = {}

    private final class Client {
        let fd: Int32
        let source: DispatchSourceRead
        init(fd: Int32, source: DispatchSourceRead) {
            self.fd = fd
            self.source = source
        }
    }

    private let log = Logger(subsystem: "com.efegunay.deckos.host", category: "claude-channel")
    private var listenFD: Int32 = -1
    private var listenSource: DispatchSourceRead?
    private var clients: [Int: Client] = [:]
    private var nextClient = 1
    /// DeckHost's own executable; a peer running anything else is closed (security.md 5.16).
    private let ownExecutable = ClaudeChannelServer.executablePath(of: getpid())

    func start() {
        switch LocalSocket.listen(path: Self.socketPath, log: log) {
        case .failure(let reason):
            log.error("Claude channel socket off: \(reason.message, privacy: .public)")
            failure = "Replies to Claude are off: \(reason.message)"
            onFailureChange()
        case .success(let fd):
            listenFD = fd
            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
            source.setEventHandler { [weak self] in self?.acceptAll() }
            source.setCancelHandler { Darwin.close(fd) }
            source.resume()
            listenSource = source
            if failure != nil {
                failure = nil
                onFailureChange()
            }
        }
    }

    /// Writes one reply frame to helper `id`. False if the helper is gone or the write did not
    /// go through whole (the helper is then dropped: it is not reading).
    func send(_ text: String, to id: Int) -> Bool {
        guard let c = clients[id], let frame = ClaudeChannelProtocol.frame(text: text) else { return false }
        let written = frame.withUnsafeBytes { raw -> Int in
            var offset = 0
            while offset < raw.count {
                let n = Darwin.write(c.fd, raw.baseAddress! + offset, raw.count - offset)
                if n > 0 {
                    offset += n
                } else if n < 0, errno == EINTR {
                    continue
                } else {
                    break
                }
            }
            return offset
        }
        guard written == frame.count else {
            drop(id)
            return false
        }
        return true
    }

    // MARK: Connections

    private func acceptAll() {
        while true {
            let c = Darwin.accept(listenFD, nil, nil)
            if c < 0 { return }    // EAGAIN: nothing more to accept
            guard let peer = verifiedPeer(c) else {
                Darwin.close(c)
                continue
            }
            // 16 helpers at most; the 17th is closed at once (security.md 5.16).
            guard clients.count < ClaudeChannelRegistry.maxChannels else {
                log.notice("refused a Claude channel helper: too many")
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
            // The helper never writes: any byte, EOF or error closes it (security.md 5.16).
            source.setEventHandler { [weak self] in self?.drop(id) }
            source.setCancelHandler { Darwin.close(c) }
            clients[id] = Client(fd: c, source: source)
            source.resume()
            if !onConnect(id, peer.parentPID, peer.parentCwd) {
                clients.removeValue(forKey: id)?.source.cancel()
            }
        }
    }

    private func drop(_ id: Int) {
        guard let c = clients.removeValue(forKey: id) else { return }
        c.source.cancel()
        onDisconnect(id)
    }

    private struct Peer {
        var parentPID: Int32
        var parentCwd: String?
    }

    /// The peer is this user (`LOCAL_PEERCRED`), runs DeckHost's own executable, and its parent
    /// is the Claude Code session (security.md 5.16). All read by DeckHost, none from the helper.
    private func verifiedPeer(_ fd: Int32) -> Peer? {
        var uid: uid_t = 0
        var gid: gid_t = 0
        guard getpeereid(fd, &uid, &gid) == 0, uid == getuid() else {
            log.notice("refused a Claude channel client of another user")
            return nil
        }
        var pid: pid_t = 0
        var length = socklen_t(MemoryLayout<pid_t>.size)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &length) == 0, pid > 0 else {
            log.notice("refused a Claude channel client: no peer pid")
            return nil
        }
        guard let own = ownExecutable, let exe = Self.executablePath(of: pid), exe == own else {
            log.notice("refused a Claude channel client: not DeckHost")
            return nil
        }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size, info.pbi_ppid > 1 else {
            log.notice("refused a Claude channel client: no parent")
            return nil
        }
        let parent = Int32(info.pbi_ppid)
        return Peer(parentPID: parent, parentCwd: Self.workingFolder(of: parent))
    }

    /// `proc_pidpath`, symlinks resolved, so the two sides compare the same file.
    static func executablePath(of pid: pid_t) -> String? {
        // PROC_PIDPATHINFO_MAXSIZE (4 * MAXPATHLEN) is a C macro Swift does not import.
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return URL(fileURLWithPath: String(cString: buffer)).resolvingSymlinksInPath().path
    }

    /// The process's working folder; only its last component is shown (security.md 5.4, 5.16).
    private static func workingFolder(of pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { raw -> String in
            let bytes = raw.bindMemory(to: UInt8.self)
            let end = bytes.firstIndex(of: 0) ?? bytes.count
            return String(decoding: bytes[..<end], as: UTF8.self)
        }
        return path.isEmpty ? nil : path
    }
}

/// The Unix socket rules shared with the permission socket (security.md 5.5, 8): folder 0700 of
/// this user and not a link, stale socket removed only if nothing listens, socket 0600 from the
/// start, 104-byte `sun_path`.
enum LocalSocket {
    struct Failure: Error {
        let message: String
    }

    static func listen(path: String, log: Logger) -> Result<Int32, Failure> {
        let dir = (path as NSString).deletingLastPathComponent
        do {
            try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        } catch {
            return .failure(Failure(message: "Could not create the socket folder."))
        }
        var info = stat()
        guard lstat(dir, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR, info.st_uid == getuid() else {
            return .failure(Failure(message: "The socket folder does not belong to this user."))
        }
        _ = chmod(dir, 0o700)

        let state: ClaudePermission.SocketPathState
        if lstat(path, &info) != 0 {
            guard errno == ENOENT else { return .failure(Failure(message: "Could not read the socket path.")) }
            state = .missing
        } else if (info.st_mode & S_IFMT) != S_IFSOCK {
            state = .notSocket
        } else {
            let mine = info.st_uid == getuid()
            state = .socket(ownedByMe: mine, accepting: mine && accepts(path))
        }
        switch ClaudePermission.socketSetup(path: path, state: state) {
        case .refuse(let reason):
            return .failure(Failure(message: reason))
        case .removeStaleThenCreate:
            log.notice("removing a stale socket")
            guard unlink(path) == 0 else { return .failure(Failure(message: "Could not delete the old socket.")) }
        case .create:
            break
        }

        let s = socket(AF_UNIX, SOCK_STREAM, 0)
        guard s >= 0 else { return .failure(Failure(message: "Could not open the socket.")) }
        _ = fcntl(s, F_SETFD, FD_CLOEXEC)
        guard var address = address(path) else {
            Darwin.close(s)
            return .failure(Failure(message: "Socket path too long (104-byte limit)."))
        }
        let oldMask = umask(0o177)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        umask(oldMask)
        guard bound == 0, chmod(path, 0o600) == 0, Darwin.listen(s, 8) == 0 else {
            Darwin.close(s)
            return .failure(Failure(message: "Could not open the socket."))
        }
        _ = fcntl(s, F_SETFL, fcntl(s, F_GETFL) | O_NONBLOCK)
        return .success(s)
    }

    static func address(_ path: String) -> sockaddr_un? {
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

    /// Connects to `path`; the caller owns the returned descriptor.
    static func connect(_ path: String) -> Int32? {
        guard var addr = address(path) else { return nil }
        let s = socket(AF_UNIX, SOCK_STREAM, 0)
        guard s >= 0 else { return nil }
        let result = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else {
            Darwin.close(s)
            return nil
        }
        return s
    }

    /// True if something listens on the socket (another DeckHost); a stale socket refuses.
    static func accepts(_ path: String) -> Bool {
        guard let s = connect(path) else { return false }
        Darwin.close(s)
        return true
    }
}
