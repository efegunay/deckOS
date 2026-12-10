import DeckCore
import SwiftUI

/// iPad remote: pair by QR, then draw the host's grid and send key presses (protocol.md 6-7).
@main
struct DeckRemoteApp: App {
    @StateObject private var controller = RemoteController()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView(controller: controller)
                .onAppear { controller.resume() }
                .onChange(of: scenePhase) { _, phase in
                    // Background or lock closes the connection; foreground reconnects (protocol.md 8).
                    if phase == .active { controller.resume() } else { controller.pause() }
                }
        }
    }
}

final class RemoteController: ObservableObject {
    @Published var record: PairingRecord? = RemoteKeychain.loadPairing()
    @Published var status = ""
    @Published var pairingCode: String?
    @Published var view: RemoteViewState?
    @Published var connected = false
    @Published var error: String?

    private var connection: RemoteConnection?

    func resume() {
        guard connection == nil, let record else { return }
        do {
            guard let signer = try RemoteKeychain.deviceSigner(createIfMissing: false) else {
                return forget()
            }
            start(RemoteConnection(target: .paired(record), signer: signer))
        } catch {
            self.error = "Cihaz anahtarı okunamadı."
        }
    }

    func pause() {
        connection?.stop()
        connection = nil
        connected = false
    }

    /// From the QR scanner or the paste field.
    func pair(uri: String) {
        error = nil
        let invite: PairingInvite
        do {
            invite = try PairingInvite.parse(uri.trimmingCharacters(in: .whitespacesAndNewlines))
        } catch {
            self.error = "Bu bir deckOS eşleştirme kodu değil."
            return
        }
        // The Mac enforces expiry; this only gives a clearer message (30 s for clock skew).
        guard Double(invite.expires) + 30 > Date().timeIntervalSince1970 else {
            error = "Kodun süresi dolmuş. Mac'te yeni kod oluştur."
            return
        }
        do {
            guard let signer = try RemoteKeychain.deviceSigner(createIfMissing: true) else { return }
            pause()
            start(RemoteConnection(target: .pair(invite), signer: signer))
        } catch {
            self.error = "Cihaz anahtarı oluşturulamadı."
        }
    }

    func forget() {
        pause()
        RemoteKeychain.forget()
        record = nil
        view = nil
        pairingCode = nil
    }

    func press(_ controlID: String, _ event: KeyEvent) {
        connection?.press(controlID: controlID, event: event)
    }

    // MARK: Fader and rotary (protocol.md 6.2, 6.3)

    /// At most 30 `change`/`delta` messages per second per control; in between, the latest
    /// fader value or the summed rotary steps wait for the next slot.
    private static let minInterval = 1.0 / Double(Limits.continuousEventsPerSecondPerControl)
    private var lastSent: [String: Double] = [:]
    private var pendingFader: [String: Double] = [:]
    private var pendingDelta: [String: Int] = [:]
    private var flushScheduled: Set<String> = []

    func fader(_ controlID: String, _ phase: FaderPhase, _ value: Double) {
        switch phase {
        case .begin, .end:
            // Always sent; `end` carries the final value (6.2).
            pendingFader[controlID] = nil
            lastSent[controlID] = ProcessInfo.processInfo.systemUptime
            connection?.fader(controlID: controlID, phase: phase, value: value)
        case .change:
            pendingFader[controlID] = value
            throttle(controlID)
        }
    }

    func rotary(_ controlID: String, _ delta: Int) {
        guard delta != 0 else { return }
        pendingDelta[controlID, default: 0] += delta
        throttle(controlID)
    }

    private func throttle(_ controlID: String) {
        let now = ProcessInfo.processInfo.systemUptime
        let wait = (lastSent[controlID] ?? -1) + Self.minInterval - now
        if wait <= 0 { return flushContinuous(controlID) }
        guard flushScheduled.insert(controlID).inserted else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            self?.flushScheduled.remove(controlID)
            self?.flushContinuous(controlID)
        }
    }

    private func flushContinuous(_ controlID: String) {
        var sent = false
        if let value = pendingFader.removeValue(forKey: controlID) {
            connection?.fader(controlID: controlID, phase: .change, value: value)
            sent = true
        }
        if let delta = pendingDelta.removeValue(forKey: controlID), delta != 0 {
            let range = Limits.rotaryDeltaRange
            let clamped = min(range.upperBound, max(range.lowerBound, delta))
            connection?.rotary(controlID: controlID, delta: clamped)
            // Steps over the per-message limit go in the next slot.
            if clamped != delta { pendingDelta[controlID] = delta - clamped; throttleLater(controlID) }
            sent = true
        }
        if sent { lastSent[controlID] = ProcessInfo.processInfo.systemUptime }
    }

    private func throttleLater(_ controlID: String) {
        guard flushScheduled.insert(controlID).inserted else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.minInterval) { [weak self] in
            self?.flushScheduled.remove(controlID)
            self?.flushContinuous(controlID)
        }
    }

    private func start(_ c: RemoteConnection) {
        connection = c
        c.onEvent = { [weak self] in self?.handle($0) }
        c.start()
    }

    private func handle(_ event: RemoteConnection.Event) {
        switch event {
        case .status(let s):
            status = s
            if s == "Bağlı" { connected = true; pairingCode = nil }
            if s == RemoteConnection.actionFailedStatus {
                // A failed action is a passing notice; go back to "connected" after 3 s.
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                    guard let self, self.status == s, self.connected else { return }
                    self.status = "Bağlı"
                }
            }
        case .pairingCode(let code):
            pairingCode = code
        case .paired(let r):
            do {
                try RemoteKeychain.savePairing(r)
                record = r
            } catch {
                self.error = "Eşleştirme kaydedilemedi."
            }
        case .view(let v):
            view = v
        case .disconnected:
            connected = false
            status = "Mac'e bağlanılamıyor"
        case .failed(let message):
            connected = false
            pairingCode = nil
            connection = nil
            error = message
        }
    }
}

struct ContentView: View {
    @ObservedObject var controller: RemoteController
    @State private var scanning = false
    @State private var pasted = ""

    var body: some View {
        NavigationStack {
            Group {
                if let code = controller.pairingCode {
                    VStack(spacing: 16) {
                        Text("Mac'te bu kodu doğrula ve Ekle'ye bas").font(.title2)
                        Text("\(String(code.prefix(3))) \(String(code.suffix(3)))")
                            .font(.system(size: 56, weight: .semibold, design: .monospaced))
                    }
                } else if controller.record != nil {
                    DeckGrid(controller: controller)
                } else {
                    pairingPrompt
                }
            }
            .padding()
            .navigationTitle(controller.record?.hostName ?? "deckOS")
            .toolbar {
                if controller.record != nil {
                    ToolbarItem(placement: .topBarLeading) {
                        Text(controller.status).foregroundStyle(.secondary)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Bu Mac'i unut", role: .destructive) { controller.forget() }
                    }
                }
            }
            .alert(controller.error ?? "", isPresented: Binding(
                get: { controller.error != nil }, set: { if !$0 { controller.error = nil } })) {
                Button("Tamam") { controller.error = nil }
            }
            .sheet(isPresented: $scanning) {
                QRScannerView { text in
                    scanning = false
                    controller.pair(uri: text)
                }
                .ignoresSafeArea()
            }
        }
    }

    private var pairingPrompt: some View {
        VStack(spacing: 20) {
            Image(systemName: "qrcode.viewfinder").font(.system(size: 64))
            Text("Mac'te deckOS menüsünden “Yeni cihaz eşleştir”i seç ve kodu okut.")
                .multilineTextAlignment(.center)
            Button("Kodu okut") { scanning = true }.buttonStyle(.borderedProminent)
            // For the simulator and testing: the same link the QR holds.
            HStack {
                TextField("ya da deckos:// bağlantısını yapıştır", text: $pasted)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button("Eşleştir") { controller.pair(uri: pasted); pasted = "" }
                    .disabled(pasted.isEmpty)
            }
            .frame(maxWidth: 520)
        }
    }
}

/// Draws the current page. Keys send `down` on touch and `up` on release; the remote never
/// knows what a key does (security.md K1).
struct DeckGrid: View {
    @ObservedObject var controller: RemoteController

    var body: some View {
        if let view = controller.view,
           let page = view.layout.pages.first(where: { $0.pageID == view.layout.currentPageID }) {
            GeometryReader { geo in
                let grid = view.layout.grid
                let spacing: CGFloat = 12
                let cols = CGFloat(max(grid.columns, 1)), rows = CGFloat(max(grid.rows, 1))
                let cell = min((geo.size.width - spacing * (cols - 1)) / cols,
                               (geo.size.height - spacing * (rows - 1)) / rows)
                ZStack(alignment: .topLeading) {
                    ForEach(page.controls, id: \.controlID) { control in
                        let state = view.states[control.controlID]
                        let enabled = controller.connected && (state?.enabled ?? false)
                        Group {
                            switch control.kind {
                            case .key:
                                KeyView(title: state?.title ?? "", badge: state?.badge, enabled: enabled,
                                        onDown: { controller.press(control.controlID, .down) },
                                        onUp: { controller.press(control.controlID, .up) })
                            case .fader:
                                FaderView(title: state?.title ?? "", badge: state?.badge, value: state?.value,
                                          enabled: enabled,
                                          onChange: { controller.fader(control.controlID, $0, $1) })
                            case .rotary:
                                RotaryView(title: state?.title ?? "", badge: state?.badge, value: state?.value,
                                           enabled: enabled,
                                           onTurn: { controller.rotary(control.controlID, $0) })
                            }
                        }
                            .frame(width: span(control.colSpan, cell, spacing),
                                   height: span(control.rowSpan, cell, spacing))
                            .offset(x: CGFloat(control.col) * (cell + spacing),
                                    y: CGFloat(control.row) * (cell + spacing))
                    }
                }
            }
            .opacity(controller.connected ? 1 : 0.4)
        } else {
            VStack(spacing: 12) {
                ProgressView()
                Text(controller.status)
            }
        }
    }
}

private func span(_ n: Int, _ cell: CGFloat, _ spacing: CGFloat) -> CGFloat {
    cell * CGFloat(n) + spacing * CGFloat(n - 1)
}

/// One key. A disabled key (no connection, unsupported action, missing Mac permission) is
/// dimmed; the host's badge (e.g. "İzin gerekli") is shown under the title.
struct KeyView: View {
    let title: String
    let badge: String?
    let enabled: Bool
    let onDown: () -> Void
    let onUp: () -> Void
    @State private var isDown = false

    var body: some View {
        RoundedRectangle(cornerRadius: 16)
            .fill(isDown ? Color.accentColor : Color.secondary.opacity(enabled ? 0.25 : 0.12))
            .overlay(
                VStack(spacing: 4) {
                    Text(title).font(.headline).multilineTextAlignment(.center)
                    if let badge {
                        Text(badge).font(.caption2).foregroundStyle(.orange)
                    }
                }
                .padding(6)
                .opacity(enabled ? 1 : 0.5)
            )
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard enabled, !isDown else { return }
                        isDown = true
                        onDown()
                    }
                    .onEnded { _ in
                        guard isDown else { return }
                        isDown = false
                        onUp()
                    }
            )
            .allowsHitTesting(enabled || isDown)
    }
}

/// A vertical fader (protocol.md 6.2). Dragging sends `begin`, `change` (throttled by the
/// controller) and `end` with absolute values 0...1. While the finger is down it shows its own
/// value, so the host's echo does not make it jump; afterwards it follows the host's value.
struct FaderView: View {
    let title: String
    let badge: String?
    let value: Double?
    let enabled: Bool
    let onChange: (FaderPhase, Double) -> Void
    @State private var dragValue: Double?

    var body: some View {
        GeometryReader { geo in
            let shown = dragValue ?? value ?? 0
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 16).fill(Color.secondary.opacity(enabled ? 0.25 : 0.12))
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.accentColor.opacity(enabled ? 0.8 : 0.3))
                    .frame(height: geo.size.height * shown)
                VStack(spacing: 4) {
                    Text(title).font(.headline)
                    if let badge { Text(badge).font(.caption2).foregroundStyle(.orange) }
                    if value != nil || dragValue != nil {
                        Text("\(Int((shown * 100).rounded()))%").font(.caption).monospacedDigit()
                    }
                    Spacer()
                }
                .padding(8)
                .frame(maxWidth: .infinity)
                .opacity(enabled ? 1 : 0.5)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        guard enabled || dragValue != nil else { return }
                        let v = min(1, max(0, 1 - g.location.y / max(geo.size.height, 1)))
                        if dragValue == nil {
                            dragValue = v
                            onChange(.begin, v)
                        } else {
                            dragValue = v
                            onChange(.change, v)
                        }
                    }
                    .onEnded { g in
                        guard dragValue != nil else { return }
                        let v = min(1, max(0, 1 - g.location.y / max(geo.size.height, 1)))
                        dragValue = nil
                        onChange(.end, v)
                    }
            )
            .allowsHitTesting(enabled || dragValue != nil)
        }
    }
}

/// A rotary knob (protocol.md 6.3): a vertical or horizontal drag turns it, one step every
/// 8 points; the host decides what a step changes.
struct RotaryView: View {
    let title: String
    let badge: String?
    let value: Double?
    let enabled: Bool
    let onTurn: (Int) -> Void
    @State private var sentSteps = 0

    private static let pointsPerStep: CGFloat = 8

    var body: some View {
        RoundedRectangle(cornerRadius: 16)
            .fill(Color.secondary.opacity(enabled ? 0.25 : 0.12))
            .overlay(
                VStack(spacing: 6) {
                    ZStack {
                        Circle().stroke(Color.secondary.opacity(0.4), lineWidth: 6)
                        Circle()
                            .trim(from: 0, to: value ?? 0)
                            .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 44, height: 44)
                    Text(title).font(.headline)
                    if let badge { Text(badge).font(.caption2).foregroundStyle(.orange) }
                }
                .padding(6)
                .opacity(enabled ? 1 : 0.5)
            )
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { g in
                        guard enabled else { return }
                        // Up and right turn up.
                        let distance = g.translation.width - g.translation.height
                        let steps = Int((distance / Self.pointsPerStep).rounded(.towardZero))
                        let delta = steps - sentSteps
                        if delta != 0 {
                            sentSteps = steps
                            onTurn(delta)
                        }
                    }
                    .onEnded { _ in sentSteps = 0 }
            )
            .allowsHitTesting(enabled)
    }
}
