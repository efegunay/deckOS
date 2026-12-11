import Darwin
import DeckCore
import Foundation

/// `DeckHost --claude-channel` (security.md 5.16): a stdio MCP server that Claude Code starts,
/// with no app and no menu. It answers `initialize` with only the `claude/channel` capability,
/// then connects to DeckHost's `run/channel.sock` and turns each reply frame into a
/// `notifications/claude/channel` event. It listens on no network, never writes to DeckHost,
/// and exits when stdin closes (Claude Code quit).
enum ClaudeChannelHelper {
    static let argument = "--claude-channel"
    /// DeckHost not running or the socket refused: try again after this.
    static let retryInterval: UInt32 = 5

    private static let stdoutLock = NSLock()

    static func run() -> Never {
        signal(SIGPIPE, SIG_IGN)
        // stdin: MCP from Claude Code, one JSON-RPC message per line.
        var started = false
        var buffer = Data()
        var dropping = false
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let n = Darwin.read(STDIN_FILENO, &chunk, chunk.count)
            if n == 0 { exit(0) }
            if n < 0 {
                if errno == EINTR { continue }
                exit(0)
            }
            buffer.append(contentsOf: chunk[0..<n])
            while let newline = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex..<newline]
                buffer = Data(buffer[(newline + 1)...])
                if dropping {
                    dropping = false   // The end of a line that was too long.
                    continue
                }
                switch ClaudeChannelProtocol.handleMCP(Data(line)) {
                case .respond(let data):
                    write(data)
                case .initialized:
                    // Replies go only after the handshake; DeckHost sees the helper from now on.
                    if !started {
                        started = true
                        Thread.detachNewThread { connectLoop() }
                    }
                case .ignore:
                    break
                }
            }
            // A line longer than the limit is dropped up to its newline.
            if buffer.count > ClaudeChannelProtocol.maxMCPLineBytes {
                buffer = Data()
                dropping = true
            }
        }
    }

    /// Writes one whole line to stdout; a closed stdout means Claude Code is gone.
    private static func write(_ data: Data) {
        stdoutLock.lock()
        defer { stdoutLock.unlock() }
        data.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                let n = Darwin.write(STDOUT_FILENO, raw.baseAddress! + offset, raw.count - offset)
                if n > 0 {
                    offset += n
                } else if n < 0, errno == EINTR {
                    continue
                } else {
                    exit(0)
                }
            }
        }
    }

    private static func connectLoop() {
        let path = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(ClaudeChannelServer.socketPathInHome).path
        while true {
            if let fd = connectChecked(path) {
                readFrames(fd)
                Darwin.close(fd)
            }
            sleep(retryInterval)
        }
    }

    /// Folder and socket belong to this user, are not links, the socket is a socket, and the
    /// listener is this user (`getpeereid`) (security.md 5.16).
    private static func connectChecked(_ path: String) -> Int32? {
        let dir = (path as NSString).deletingLastPathComponent
        var info = stat()
        guard lstat(dir, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR, info.st_uid == getuid(),
              info.st_mode & 0o077 == 0 else { return nil }
        guard lstat(path, &info) == 0, (info.st_mode & S_IFMT) == S_IFSOCK, info.st_uid == getuid() else {
            return nil
        }
        guard let fd = LocalSocket.connect(path) else { return nil }
        var uid: uid_t = 0
        var gid: gid_t = 0
        guard getpeereid(fd, &uid, &gid) == 0, uid == getuid() else {
            Darwin.close(fd)
            return nil
        }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        return fd
    }

    /// Reads `{"text": ...}` lines until DeckHost closes. A frame over 4 KiB closes the
    /// connection; a frame that fails the text rule is dropped (security.md 5.16).
    private static func readFrames(_ fd: Int32) {
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 8 * 1024)
        while true {
            let n = Darwin.read(fd, &chunk, chunk.count)
            if n < 0, errno == EINTR { continue }
            if n <= 0 { return }
            buffer.append(contentsOf: chunk[0..<n])
            while let newline = buffer.firstIndex(of: 0x0A) {
                let line = Data(buffer[buffer.startIndex..<newline])
                buffer = Data(buffer[(newline + 1)...])
                if let text = ClaudeChannelProtocol.text(fromFrame: line),
                   let event = ClaudeChannelProtocol.channelNotification(text: text) {
                    write(event)
                }
            }
            if buffer.count > ClaudeChannelProtocol.maxFrameBytes { return }
        }
    }
}

/// The real entry point: the channel helper runs without the app (security.md 5.16).
@main
@MainActor
enum DeckHostMain {
    static func main() {
        if CommandLine.arguments.dropFirst().first == ClaudeChannelHelper.argument {
            ClaudeChannelHelper.run()
        }
        // scripts/setup.sh: write or print the Claude Code bridge settings, no app, no menu.
        if let argument = CommandLine.arguments.dropFirst().first,
           argument == ClaudeBridge.installArgument || argument == ClaudeBridge.settingsArgument {
            ClaudeBridge.runCommandLine(argument)
        }
        // One DeckHost, and launchd's copy when "Open at Login" is on (security.md 14.1).
        HostLaunch.prepare()
        DeckHostApp.main()
    }
}
