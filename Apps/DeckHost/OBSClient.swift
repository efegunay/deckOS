import DeckCore
import Foundation
import os
import Security

/// The OBS WebSocket password in the Keychain (security.md 5.12, 6): the data protection
/// Keychain like the host key (security.md 4.1), the login Keychain for builds without the
/// team's entitlement. Never in config.json, logs or the iPad.
enum OBSPassword {
    private static let service = "com.efegunay.deckos.obs"
    private static let account = "obs-websocket"

    private static func query(dataProtection: Bool) -> [CFString: Any] {
        var q: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service,
                                  kSecAttrAccount: account]
        if dataProtection { q[kSecUseDataProtectionKeychain] = true }
        return q
    }

    static func read() -> String? {
        for dataProtection in [true, false] {
            var q = query(dataProtection: dataProtection)
            q[kSecReturnData] = true
            q[kSecMatchLimit] = kSecMatchLimitOne
            var out: CFTypeRef?
            if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data {
                return String(data: data, encoding: .utf8)
            }
        }
        return nil
    }

    /// Stores `password`; an empty one deletes it. False if the Keychain refused.
    @discardableResult
    static func save(_ password: String) -> Bool {
        for dataProtection in [true, false] { SecItemDelete(query(dataProtection: dataProtection) as CFDictionary) }
        guard !password.isEmpty else { return true }
        for dataProtection in [true, false] {
            var q = query(dataProtection: dataProtection)
            q[kSecValueData] = Data(password.utf8)
            q[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let status = SecItemAdd(q as CFDictionary, nil)
            if status == errSecSuccess { return true }
            // Without the keychain-access-groups entitlement, fall back to the login Keychain.
            guard dataProtection, status == errSecMissingEntitlement else { return false }
        }
        return false
    }
}

/// obs-websocket 5 client (security.md 5.12). Connects only to ws://127.0.0.1:<port>, only
/// while the config has an `obs.*` key, retries every 5 s while OBS is closed, and stops after
/// a refused password until a new one is entered. Sends only `OBSProtocol.allowedRequests`.
/// Main queue only.
final class OBSClient: NSObject, URLSessionWebSocketDelegate {
    /// obs-websocket close code for a wrong password.
    static let authenticationFailed = 4009
    static let retryInterval: TimeInterval = 5

    private(set) var state = OBSState()
    /// Called on the main queue when `state` changes.
    var onChange: () -> Void = {}

    private let log = Logger(subsystem: "com.efegunay.deckos.host", category: "obs")
    private lazy var session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: .main)
    private var task: URLSessionWebSocketTask?
    private var port = OBSProtocol.defaultPort
    private var actions: [OBSAction] = []
    private var retry: Timer?
    private var pending: [String: (Bool) -> Void] = [:]
    /// Status requests in flight, by id, with the input name a `GetInputMute` asked about.
    private var statusInputs: [String: String?] = [:]
    private var identified = false

    /// Follows the config: connects while it has `obs.*` keys, on `port`.
    func configure(actions: [OBSAction], port: Int) {
        let portChanged = port != self.port
        self.actions = actions
        self.port = port
        if actions.isEmpty {
            disconnect(retry: false)
            set(.closed)
        } else if task == nil || portChanged {
            if portChanged {
                // Another port may be another OBS: try again even after a refused password.
                disconnect(retry: false)
                set(.closed)
            }
            if state.connection != .badPassword { connect() }
        } else if identified {
            requestStatus()
        }
    }

    /// A new password from the menu: try again at once.
    func passwordChanged() {
        disconnect(retry: false)
        set(.closed)
        if !actions.isEmpty { connect() }
    }

    /// Runs a key press. `completion(false)` reports `action_failed`.
    func send(_ action: OBSAction, completion: @escaping (Bool) -> Void) {
        guard identified, let task else { return completion(false) }
        let r = OBSProtocol.request(for: action)
        let id = UUID().uuidString
        guard let data = OBSProtocol.request(r.type, id: id, data: r.data),
              let text = String(data: data, encoding: .utf8) else { return completion(false) }
        pending[id] = completion
        // OBS answers at once; no answer in 5 s reports `action_failed`.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            self?.pending.removeValue(forKey: id)?(false)
        }
        task.send(.string(text)) { [weak self] error in
            guard error != nil else { return }
            DispatchQueue.main.async { self?.pending.removeValue(forKey: id)?(false) }
        }
    }

    // MARK: Connection

    private func connect() {
        retry?.invalidate()
        retry = nil
        guard task == nil, let url = URL(string: "ws://127.0.0.1:\(port)") else { return }
        let t = session.webSocketTask(with: url)
        t.maximumMessageSize = OBSProtocol.maxMessageBytes
        task = t
        identified = false
        t.resume()
        receive(t)
    }

    private func disconnect(retry again: Bool) {
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        identified = false
        for (_, done) in pending { done(false) }
        pending = [:]
        statusInputs = [:]
        retry?.invalidate()
        retry = nil
        guard again, !actions.isEmpty else { return }
        let t = Timer(timeInterval: Self.retryInterval, repeats: false) { [weak self] _ in self?.connect() }
        RunLoop.main.add(t, forMode: .common)
        retry = t
    }

    private func receive(_ t: URLSessionWebSocketTask) {
        t.receive { [weak self] result in
            DispatchQueue.main.async {
                guard let self, t === self.task else { return }
                switch result {
                case .failure:
                    if t.closeCode != .invalid { return self.closed(code: t.closeCode.rawValue) }
                    // The close code may come a moment later through `didCloseWith` (4009, wrong
                    // password: no retry, security.md 5.12); decide then, or after 1 s.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                        guard let self, t === self.task else { return }
                        self.closed(code: t.closeCode.rawValue)
                    }
                case .success(let message):
                    let data: Data
                    switch message {
                    case .string(let s): data = Data(s.utf8)
                    case .data(let d): data = d
                    @unknown default: data = Data()
                    }
                    self.handle(data, on: t)
                    if t === self.task { self.receive(t) }
                }
            }
        }
    }

    private func closed(code: Int) {
        if code == Self.authenticationFailed {
            log.error("OBS refused the password")
            disconnect(retry: false)
            set(.badPassword)
        } else {
            disconnect(retry: true)
            set(.closed)
        }
    }

    private func handle(_ data: Data, on t: URLSessionWebSocketTask) {
        guard let message = OBSMessage.parse(data) else {
            // Not obs-websocket: close and try again later.
            return closed(code: 0)
        }
        switch message {
        case .hello(let rpc, let challenge, let salt):
            guard rpc >= OBSProtocol.rpcVersion else { return closed(code: 0) }
            var auth: String?
            authenticationOff = challenge == nil
            if let challenge, let salt {
                guard let password = OBSPassword.read(), !password.isEmpty else {
                    disconnect(retry: false)
                    return set(.badPassword)
                }
                auth = OBSProtocol.authResponse(password: password, salt: salt, challenge: challenge)
            } else {
                // Authentication off in OBS: connect, the menu warns (security.md 5.12).
                log.notice("OBS WebSocket has no password")
            }
            sendRaw(OBSProtocol.identify(authentication: auth), on: t)
        case .identified:
            identified = true
            state.reset()
            set(.connected)
            requestStatus()
        case .event(let event):
            state.apply(event)
            onChange()
        case .response(let type, let id, let ok, let body):
            if let done = pending.removeValue(forKey: id) {
                done(ok)
            } else if let input = statusInputs.removeValue(forKey: id) {
                if ok {
                    state.apply(response: type, data: body, input: input)
                    onChange()
                }
            }
        case .other:
            break
        }
    }

    /// Whether OBS asked for no password, for the menu.
    private(set) var authenticationOff = false

    private func requestStatus() {
        guard let t = task else { return }
        // Only inputs the config names are tracked (OBSState.apply).
        for case .inputMute(let name) in actions where state.mutedInputs[name] == nil {
            state.mutedInputs[name] = false
        }
        for r in OBSProtocol.statusRequests(for: actions) {
            let id = UUID().uuidString
            guard let data = OBSProtocol.request(r.type, id: id, data: r.data) else { continue }
            statusInputs[id] = r.data["inputName"]
            sendRaw(data, on: t)
        }
    }

    private func sendRaw(_ data: Data, on t: URLSessionWebSocketTask) {
        guard let text = String(data: data, encoding: .utf8) else { return }
        t.send(.string(text)) { _ in }
    }

    private func set(_ connection: OBSState.Connection) {
        guard state.connection != connection else { return }
        state.connection = connection
        if connection != .connected { state.reset() }
        onChange()
    }

    // MARK: URLSessionWebSocketDelegate

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                    didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        guard webSocketTask === task else { return }
        closed(code: closeCode.rawValue)
    }
}
