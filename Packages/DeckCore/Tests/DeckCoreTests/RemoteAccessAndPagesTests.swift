import XCTest
@testable import DeckCore

/// Phase 5: page keys (protocol.md 7.3), media keys (security.md 5) and remote access over a VPN
/// (security.md 7, 9; protocol.md 10).
final class RemoteAccessAndPagesTests: XCTestCase {
    let app = AppInfo(name: "DeckRemote", version: "0.1.0", build: "1")

    func pagesCore() -> HostCore {
        let config = HostConfig(pages: [
            PageConfig(pageID: "main", title: "Home", controls: [
                ControlConfig(controlID: "toMedia", kind: .key, col: 0, row: 0, action: .page(.go(pageID: "media"))),
                ControlConfig(controlID: "next", kind: .key, col: 1, row: 0, action: .page(.next)),
                ControlConfig(controlID: "prev", kind: .key, col: 2, row: 0, action: .page(.previous)),
                ControlConfig(controlID: "calc", kind: .key, col: 3, row: 0,
                              action: .openApp(bundleID: "com.apple.calculator")),
                ControlConfig(controlID: "script", kind: .key, col: 4, row: 0, action: .shell(command: "true")),
            ]),
            PageConfig(pageID: "media", title: "Media", controls: [
                ControlConfig(controlID: "back", kind: .key, col: 0, row: 0, action: .page(.back)),
                ControlConfig(controlID: "play", kind: .key, col: 1, row: 0, action: .mediaKey(.playPause)),
                ControlConfig(controlID: "toHome", kind: .key, col: 2, row: 0, action: .page(.go(pageID: "home"))),
            ]),
            PageConfig(pageID: "home", title: "House", controls: [
                ControlConfig(controlID: "homeBack", kind: .key, col: 0, row: 0, action: .page(.back)),
            ]),
        ])
        return HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config,
                        grid: Grid(columns: 5, rows: 3), app: AppInfo(name: "DeckHost", version: "0", build: "0"),
                        supportedActions: [.openApp, .mediaKey])
    }

    func connected(_ core: HostCore, overVPN: Bool = false) -> (HostConnection, RemoteSession) {
        let signer = SoftwareDeviceSigner()
        core.registryAddForTests(signer)
        let cb = DeckCrypto.randomBytes(32)
        let host = HostConnection(core: core, channelBinding: cb, address: "100.101.102.103", now: 0,
                                  overVPN: overVPN)
        let remote = RemoteSession(mode: .connect(hostID: core.hostID), signer: signer, channelBinding: cb,
                                   app: app, device: DeviceInfo(kind: "ipad", name: "iPad"), now: 0)
        _ = deliver(remote.start(), host, remote)
        XCTAssertTrue(remote.isAuthenticated)
        return (host, remote)
    }

    /// Delivers frames both ways; returns the host's non-send outputs and the remote's view.
    @discardableResult
    func deliver(_ start: [RemoteOutput], _ host: HostConnection, _ remote: RemoteSession)
        -> (host: [HostOutput], sent: [Message]) {
        var toHost: [Data] = [], toRemote: [Data] = []
        var hostOut: [HostOutput] = []
        var sent: [Message] = []
        func takeRemote(_ outs: [RemoteOutput]) { for case .send(let d) in outs { toHost.append(d) } }
        func takeHost(_ outs: [HostOutput]) {
            for o in outs {
                if case .send(let d) = o {
                    toRemote.append(d)
                    if let m = try? WireCoding.decode(d).message { sent.append(m) }
                } else {
                    hostOut.append(o)
                }
            }
        }
        takeRemote(start)
        while !toHost.isEmpty || !toRemote.isEmpty {
            if !toHost.isEmpty { takeHost(host.receive(toHost.removeFirst(), now: 1)) }
            if !toRemote.isEmpty { takeRemote(remote.receive(toRemote.removeFirst(), now: 1)) }
        }
        return (hostOut, sent)
    }

    func tap(_ id: String, _ host: HostConnection, _ remote: RemoteSession) -> (host: [HostOutput], sent: [Message]) {
        let down = deliver(remote.press(controlID: id, event: .down, t: 1), host, remote)
        _ = deliver(remote.press(controlID: id, event: .up, t: 1.1), host, remote)
        return down
    }

    // MARK: Pages (protocol.md 7.3)

    func testPageKeysSwitchOnlyTheView() {
        let core = pagesCore()
        let (host, remote) = connected(core)
        XCTAssertEqual(remote.view?.layout.currentPageID, "main")
        XCTAssertEqual(remote.view?.states["toMedia"]?.enabled, true, "page keys are built in")
        let layoutRevision = core.layoutRevision

        let r = tap("toMedia", host, remote)
        XCTAssertEqual(r.host, [], "a page key runs nothing on the Mac (security.md 5)")
        XCTAssertEqual(r.sent, [.pageShow(PageShowBody(pageID: "media", revision: 2))])
        XCTAssertEqual(remote.view?.layout.currentPageID, "media")
        XCTAssertEqual(host.shownPageID, "media")
        XCTAssertEqual(core.layoutRevision, layoutRevision, "page.show does not change layoutRevision")

        _ = tap("toHome", host, remote)
        XCTAssertEqual(remote.view?.layout.currentPageID, "home")
        // back walks the history: home -> media -> main, then stays on the first page.
        _ = tap("homeBack", host, remote)
        XCTAssertEqual(remote.view?.layout.currentPageID, "media")
        _ = tap("back", host, remote)
        XCTAssertEqual(remote.view?.layout.currentPageID, "main")
        XCTAssertEqual(tap("toMedia", host, remote).sent.count, 1)
        _ = tap("back", host, remote)
        XCTAssertEqual(tap("toMedia", host, remote).sent.count, 1)
        XCTAssertEqual(remote.view?.layout.currentPageID, "media")
    }

    func testNextAndPreviousWrapAround() {
        let core = pagesCore()
        let (host, remote) = connected(core)
        _ = tap("prev", host, remote)
        XCTAssertEqual(remote.view?.layout.currentPageID, "home", "previous of the first is the last")
        _ = tap("homeBack", host, remote)
        XCTAssertEqual(remote.view?.layout.currentPageID, "main")
        _ = tap("next", host, remote)
        XCTAssertEqual(remote.view?.layout.currentPageID, "media")
    }

    func testPageIsPerConnectionAndSurvivesSnapshots() {
        let core = pagesCore()
        let (hostA, remoteA) = connected(core)
        let (hostB, remoteB) = connected(core)
        _ = tap("toMedia", hostA, remoteA)
        XCTAssertEqual(remoteA.view?.layout.currentPageID, "media")
        XCTAssertEqual(remoteB.view?.layout.currentPageID, "main", "other iPads keep their page (protocol.md 8)")
        XCTAssertEqual(hostB.shownPageID, "main")

        // A new snapshot (config reload) keeps the page.
        let previous = core.config
        var config = core.config
        config.pages[0].controls[3].title = "Account"
        core.replaceConfig(config)
        _ = deliver([], hostA, remoteA)
        let r = hostA.hostChanged(previous: previous)
        for case .send(let d) in r { _ = remoteA.receive(d, now: 2) }
        XCTAssertEqual(remoteA.view?.layout.currentPageID, "media")

        // A page that disappears falls back to the first page.
        let before = core.config
        config.pages.remove(at: 1)
        config.pages[0].controls.remove(at: 0)
        core.replaceConfig(config)
        for case .send(let d) in hostA.hostChanged(previous: before) { _ = remoteA.receive(d, now: 3) }
        XCTAssertEqual(remoteA.view?.layout.currentPageID, "main")
        XCTAssertEqual(hostA.shownPageID, "main")
    }

    func testPageAndMediaActionCoding() throws {
        for action in [Action.page(.next), .page(.previous), .page(.back), .page(.go(pageID: "x"))]
            + MediaKey.allCases.map(Action.mediaKey) {
            XCTAssertEqual(try JSONDecoder().decode(Action.self, from: JSONEncoder().encode(action)), action)
        }
        XCTAssertEqual(try JSONDecoder().decode(Action.self, from: Data(#"{"type":"page","direction":"next"}"#.utf8)),
                       .page(.next))
        XCTAssertThrowsError(try JSONDecoder().decode(Action.self,
                                                      from: Data(#"{"type":"page","direction":"up"}"#.utf8)))
        XCTAssertEqual(try JSONDecoder().decode(Action.self, from: Data(#"{"type":"media.key","key":"volumeUp"}"#.utf8)),
                       .mediaKey(.volumeUp))
        // Media keys post key events: Accessibility (security.md 10); key only.
        XCTAssertEqual(Action.mediaKey(.mute).requiredPermissions, [.accessibility])
        XCTAssertEqual(Action.mediaKey(.mute).supportedControlKinds, [.key])
    }

    func testMediaKeyRunsOnTheMac() {
        let core = pagesCore()
        let (host, remote) = connected(core)
        _ = tap("toMedia", host, remote)
        XCTAssertEqual(remote.view?.states["play"]?.enabled, true)
        let r = tap("play", host, remote)
        XCTAssertEqual(r.host.count, 1)
        guard case .runAction(let id, _)? = r.host.first else { return XCTFail("\(r)") }
        XCTAssertEqual(id, "play")
        // Without Accessibility the key is disabled and badged.
        core.grantedPermissions = []
        XCTAssertEqual(core.controlStates()["play"]?.badge, HostCore.permissionBadge)
        XCTAssertEqual(core.controlStates()["play"]?.enabled, false)
    }

    // MARK: Remote access (security.md 7, 9)

    func testScriptsStayOffOverVPN() {
        let core = pagesCore()
        core.supportedActions.insert(.shell)
        var config = core.config
        config.settings = HostSettings(allowScripts: true, allowVPN: true, allowScriptsOverVPN: false)
        core.replaceConfig(config)
        let script = core.config.control(id: "script")!
        XCTAssertFalse(core.isRunnable(script, overVPN: true))
        XCTAssertEqual(core.controlStates(overVPN: true)["script"]?.enabled, false)
        // Typed actions keep working over VPN.
        let (host, remote) = connected(core, overVPN: true)
        XCTAssertTrue(host.overVPN)
        XCTAssertEqual(remote.view?.states["calc"]?.enabled, true)
        XCTAssertEqual(remote.view?.states["script"]?.enabled, false)
        let r = tap("script", host, remote)
        XCTAssertEqual(r.host, [])
        XCTAssertEqual(r.sent, [.error(ErrorBody(code: .actionFailed))])
    }

    func testSourceFilterDefaultsRefuseVPN() {
        let filter = SourceAddressFilter(physicalPrefixes: [IPPrefix("192.168.1.0/24")!,
                                                            IPPrefix("2a02:aa:bb:cc::/64")!])
        XCTAssertEqual(filter.verdict(for: "127.0.0.1"), .local)
        XCTAssertEqual(filter.verdict(for: "::1"), .local)
        XCTAssertEqual(filter.verdict(for: "169.254.10.20"), .local)
        XCTAssertEqual(filter.verdict(for: "fe80::1c2b:3cff:fe4d:5e6f%en0"), .local)
        XCTAssertEqual(filter.verdict(for: "192.168.1.44"), .local)
        XCTAssertEqual(filter.verdict(for: "::ffff:192.168.1.44"), .local, "IPv4-mapped")
        XCTAssertEqual(filter.verdict(for: "2a02:aa:bb:cc::99"), .local, "home global IPv6")
        XCTAssertEqual(filter.verdict(for: "192.168.2.1"), .refused, "routed, not attached")
        XCTAssertEqual(filter.verdict(for: "8.8.8.8"), .refused)
        XCTAssertEqual(filter.verdict(for: "2a02:aa:bb:cd::1"), .refused)
        XCTAssertEqual(filter.verdict(for: "100.101.102.103"), .refused, "Tailscale off by default")
        XCTAssertEqual(filter.verdict(for: "fd7a:115c:a1e0:ab12::1"), .refused)
        XCTAssertEqual(filter.verdict(for: "mac.tailnet.ts.net"), .refused, "names are not resolved")
        XCTAssertEqual(filter.verdict(for: ""), .refused)
    }

    func testSourceFilterWithVPNOn() {
        var filter = SourceAddressFilter(physicalPrefixes: [IPPrefix("192.168.1.0/24")!],
                                         vpnInterfacePrefixes: [IPPrefix("10.8.0.0/24")!], allowVPN: true)
        XCTAssertEqual(filter.verdict(for: "100.64.0.1"), .vpn)
        XCTAssertEqual(filter.verdict(for: "100.127.255.254"), .vpn)
        XCTAssertEqual(filter.verdict(for: "100.128.0.1"), .refused, "outside 100.64.0.0/10")
        XCTAssertEqual(filter.verdict(for: "fd7a:115c:a1e0::5"), .vpn)
        XCTAssertEqual(filter.verdict(for: "10.8.0.7"), .vpn, "another VPN's utun prefix")
        XCTAssertEqual(filter.verdict(for: "192.168.1.5"), .local)
        XCTAssertEqual(filter.verdict(for: "8.8.8.8"), .refused, "never the open internet")
        // A physical prefix that overlaps the VPN range does not make VPN addresses local.
        filter.physicalPrefixes.append(IPPrefix("100.64.0.0/10")!)
        XCTAssertEqual(filter.verdict(for: "100.70.0.1"), .vpn)
        filter.allowVPN = false
        XCTAssertEqual(filter.verdict(for: "100.70.0.1"), .refused)
    }

    func testPrefixParsing() {
        let mask = IPPrefix(address: InetAddress("192.168.1.20")!, netmask: InetAddress("255.255.255.0")!)
        XCTAssertEqual(mask?.length, 24)
        XCTAssertTrue(mask!.contains(InetAddress("192.168.1.200")!))
        XCTAssertFalse(mask!.contains(InetAddress("192.168.0.200")!))
        XCTAssertFalse(mask!.contains(InetAddress("fe80::1")!), "families never match")
        XCTAssertNil(IPPrefix("10.0.0.0/33"))
        XCTAssertNil(IPPrefix("10.0.0.0"))
        XCTAssertNil(InetAddress("300.1.1.1"))
        XCTAssertNil(InetAddress("[::1]"))
        XCTAssertEqual(InetAddress("::ffff:10.1.2.3")?.isIPv4, true)
        XCTAssertEqual(IPPrefix("::/0")?.contains(InetAddress("2001:db8::1")!), true)
    }

    func testInviteCarriesRemoteAddress() throws {
        let fp = Base64URL.encode(Data(repeating: 3, count: 32))
        let invite = PairingInvite(hostID: DeckCrypto.newHostID(), fingerprint: fp,
                                   secret: DeckCrypto.randomBytes(32), expires: 2_000_000_000, hostName: "Mac")
        let uri = invite.uri(address: "100.101.102.103")
        XCTAssertTrue(uri.hasSuffix("&a=100.101.102.103"))
        XCTAssertEqual(try PairingInvite.parse(uri), invite, "a does not change the invite")
        XCTAssertEqual(PairingInvite.address(in: uri), "100.101.102.103")
        XCTAssertNil(PairingInvite.address(in: invite.uri))
        XCTAssertEqual(invite.uri(address: nil), invite.uri)
        XCTAssertEqual(invite.uri(address: "bad host/x"), invite.uri, "invalid address left out")
        // A malformed address is dropped; the invite still works (Bonjour only).
        let bad = uri.replacingOccurrences(of: "a=100.101.102.103", with: "a=evil.com/x%20y")
        XCTAssertEqual(try PairingInvite.parse(bad), invite)
        XCTAssertNil(PairingInvite.address(in: bad))
        XCTAssertTrue(RemoteHostAddress.isValid("mac.tail1234.ts.net"))
        XCTAssertTrue(RemoteHostAddress.isValid("fd7a:115c:a1e0::5"))
        XCTAssertFalse(RemoteHostAddress.isValid("https://mac"))
        XCTAssertFalse(RemoteHostAddress.isValid("-oProxy"))
        XCTAssertFalse(RemoteHostAddress.isValid("mac net"))
        XCTAssertFalse(RemoteHostAddress.isValid("mac.ts.net:48590"), "no port")
        XCTAssertFalse(RemoteHostAddress.isValid("100.64.0.1:1"))
        XCTAssertFalse(RemoteHostAddress.isValid(""))
    }
}
