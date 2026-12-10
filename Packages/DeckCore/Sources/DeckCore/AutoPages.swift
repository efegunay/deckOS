import Foundation

// Automatic page changes (protocol.md 7.3, config.md "autoPages"): the Mac moves a connection
// to a page when something happens, and back to the first page after the iPad sat untouched.
// The rules live only in the Mac's config (K2); the iPad still never picks a page (K1).

/// What a rule waits for.
public enum AutoPageTrigger: String, Codable, Sendable, CaseIterable {
    /// A Claude Code session waits for the user (hook `Notification`, protocol.md 7.6) or a
    /// permission prompt is open (7.7).
    case claudeWaiting = "claude.waiting"
    /// Music or Spotify plays (Now Playing, protocol.md 7.6).
    case mediaPlaying = "media.playing"
    /// The app with bundle ID `app` is the frontmost app on the Mac.
    case appFront = "app.front"
}

/// One `autoPages` entry: while `when` holds, show `page`.
public struct AutoPageRule: Codable, Equatable, Sendable {
    public var when: AutoPageTrigger
    /// Bundle ID for `app.front`, e.g. `us.zoom.xos`.
    public var app: String?
    public var page: String

    public init(when: AutoPageTrigger, app: String? = nil, page: String) {
        self.when = when
        self.app = app
        self.page = page
    }
}

public enum AutoPages {
    /// At most this many rules are kept; later ones are ignored.
    public static let maxRules = 16
    /// A connection touched within this many seconds is not moved (the page never changes
    /// under a finger); the move happens once it is quiet.
    public static let touchGrace: Double = 15
    /// `settings.idleHomeMinutes` when not set; 0 turns it off.
    public static let defaultIdleHomeMinutes = 5
    public static let maxIdleHomeMinutes = 240

    /// Decodes `autoPages` leniently: a rule with an unknown `when`, a missing page, or
    /// `app.front` without an app is skipped, so one bad rule never breaks the config.
    static func decodeRules(_ container: KeyedDecodingContainer<HostConfig.CodingKeys>,
                            key: HostConfig.CodingKeys) -> [AutoPageRule] {
        // `Entry` never throws, so every element is consumed (a failed decode would not advance).
        guard let list = try? container.decodeIfPresent([Entry].self, forKey: key) else { return [] }
        var rules: [AutoPageRule] = []
        for case let raw? in list.map(\.rule) {
            guard rules.count < maxRules, let when = raw.when.flatMap(AutoPageTrigger.init(rawValue:)),
                  let page = raw.page, !page.isEmpty else { continue }
            if when == .appFront {
                guard let app = raw.app, !app.isEmpty else { continue }
                rules.append(AutoPageRule(when: when, app: app, page: page))
            } else {
                rules.append(AutoPageRule(when: when, page: page))
            }
        }
        return rules
    }

    private struct RawRule: Decodable {
        var when: String?
        var app: String?
        var page: String?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            when = try? c.decodeIfPresent(String.self, forKey: .when)
            app = try? c.decodeIfPresent(String.self, forKey: .app)
            page = try? c.decodeIfPresent(String.self, forKey: .page)
        }

        enum CodingKeys: String, CodingKey { case when, app, page }
    }

    private struct Entry: Decodable {
        var rule: RawRule?
        init(from decoder: Decoder) throws { rule = try? RawRule(from: decoder) }
    }
}

extension HostCore {
    /// The page the first matching rule wants, if that page exists (config order wins).
    public var autoPageTarget: String? {
        let pages = Set(config.layout(grid: grid).pages.map(\.pageID))
        for rule in config.autoPages where pages.contains(rule.page) {
            let holds: Bool
            switch rule.when {
            case .claudeWaiting:
                holds = (dashboard.sessions ?? []).contains { $0.status == .waiting } || !claudePrompts.open.isEmpty
            case .mediaPlaying:
                holds = dashboard.nowPlaying.shown?.playing == true
            case .appFront:
                holds = frontmostBundleID != nil && frontmostBundleID == rule.app
            }
            if holds { return rule.page }
        }
        return nil
    }

    /// Minutes without input before a connection goes back to the first page; nil = off.
    public var idleHomeSeconds: Double? {
        let minutes = config.settings.idleHomeMinutes ?? AutoPages.defaultIdleHomeMinutes
        guard minutes > 0 else { return nil }
        return Double(min(minutes, AutoPages.maxIdleHomeMinutes)) * 60
    }
}
