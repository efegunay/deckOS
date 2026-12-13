import Foundation

// The app tab (protocol.md 7.3): pages made for one Mac app (FL Studio's mixer, later others) have no
// tab of their own. One tab at the end shows the page of the app in front on the Mac, so more
// integrations never make the tab bar longer.

public enum AppTab {
    /// Not a control of any page: its state's `subtitle` is the page the tab opens now; hidden when the
    /// app in front has no page.
    public static let stateID = "deckos.appTab"
    /// Until the host has sent the app's name.
    public static let title = "App"

    /// The state with an app page's name and icon, of the app it is for.
    static func stateID(pageID: String) -> String { "\(stateID).\(pageID)" }
}

extension HostCore {
    /// The page of the app in front on the Mac; else, during a call, the meeting page, whichever app is
    /// in front (security.md 5.20): the call goes on while the user presents or takes notes.
    public var appTabPageID: String? {
        if let front = frontmostBundleID,
           let page = config.pages.first(where: { $0.dynamic?.appBundleIDs.contains(front) == true }) {
            return page.pageID
        }
        guard meeting != nil else { return nil }
        return config.pages.first { $0.dynamic == .meeting }?.pageID
    }

    /// Which page the tab opens, and the name and icon of every app page (a pinned page keeps its own
    /// while another app is in front).
    var appTabStates: [String: ControlState] {
        var states: [String: ControlState] = [:]
        for page in config.pages {
            guard let kind = page.dynamic, let first = kind.appBundleID else { continue }
            // The installed version's icon (Logic Pro has two bundle IDs).
            let bundleID = kind.appBundleIDs.first { icons.hasAppIcon($0) } ?? first
            states[AppTab.stateID(pageID: page.pageID)] = ControlState(
                title: kind.appName, iconHash: icons.iconHash(bundleID: bundleID), enabled: false)
        }
        // The meeting page: the call's app (a call in a browser: a camera symbol, not the browser's icon).
        for page in config.pages where page.dynamic == .meeting {
            let app = meeting?.state.app
            let inApp = meeting.map { !Meeting.browserBundleIDs.contains($0.bundleID) } ?? false
            let icon = inApp ? icons.iconHash(bundleID: meeting?.bundleID)
                : icons.iconHash(symbol: KeySymbols.camera)
            states[AppTab.stateID(pageID: page.pageID)] = ControlState(
                title: app.map(Meeting.name) ?? MeetingText.page, iconHash: icon, enabled: false)
        }
        guard !states.isEmpty else { return [:] }
        states[AppTab.stateID] = ControlState(title: AppTab.title, enabled: false,
                                              hidden: appTabPageID == nil ? true : nil, subtitle: appTabPageID)
        return states
    }

    /// The pages swipes and page keys walk through, in tab order.
    func tabPageIDs(current: String) -> [String] {
        Layout.tabs(layout().pages, current: current, front: appTabPageID).map(\.pageID)
    }
}

extension Array where Element == PageLayout {
    /// The page a connection starts on and returns to: the first one, but an app's page only when there
    /// is no other (its tab never opens by itself).
    var homePageID: String? { (first { $0.app != true } ?? first)?.pageID }
}

extension Layout {
    /// Pages with a tab or dot: every page that is neither a menu nor an app's, then one app page: the
    /// one on screen (it may be pinned while another app is in front), else the front app's.
    static func tabs(_ pages: [PageLayout], current: String, front: String?) -> [PageLayout] {
        let visible = pages.filter { $0.hidden != true }
        let apps = visible.filter { $0.app == true }
        let app = apps.first { $0.pageID == current } ?? apps.first { $0.pageID == front }
        return visible.filter { $0.app != true } + (app.map { [$0] } ?? [])
    }
}

extension RemoteViewState {
    public var tabs: [PageLayout] {
        Layout.tabs(layout.pages, current: layout.currentPageID, front: states[AppTab.stateID]?.subtitle)
    }

    /// The name and icon on the tab of an app page.
    public func appTab(_ page: PageLayout) -> ControlState? {
        page.app == true ? states[AppTab.stateID(pageID: page.pageID)] : nil
    }
}
