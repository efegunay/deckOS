import Foundation

// Editing `autoPages` and `settings.idleHomeMinutes` from the Mac panel (config.md "Automatic
// Pages"). The rules stay in the Mac's config only (K2); the panel changes the file the same
// way a hand edit would, and the iPad still never picks a page (K1).

/// One change made in the Mac panel.
public enum AutoPageEdit: Equatable, Sendable {
    /// Appends a rule (config order decides which rule wins).
    case add(AutoPageRule)
    case remove(index: Int)
    /// Moves the rule at `index` one place up (`-1`) or down (`1`).
    case move(index: Int, by: Int)
    /// `settings.idleHomeMinutes`; 0 turns the idle return off.
    case idleHome(minutes: Int)
}

public enum AutoPageEditError: Error, Equatable, Sendable {
    case tooManyRules
    /// The page is not in the config, or it is a menu page.
    case unknownPage(String)
    /// `app.front` needs a bundle ID; other triggers take none.
    case badApp
    case badIndex
    case badMinutes
    /// The same trigger (and app) already has a rule: only the first would ever run.
    case duplicate
}

extension HostConfig {
    /// The config with `edit` applied, or the reason it is refused. Nothing else changes.
    public func applying(_ edit: AutoPageEdit) throws -> HostConfig {
        var copy = self
        switch edit {
        case .add(var rule):
            guard autoPages.count < AutoPages.maxRules else { throw AutoPageEditError.tooManyRules }
            guard pages.contains(where: { $0.pageID == rule.page }) else {
                throw AutoPageEditError.unknownPage(rule.page)
            }
            let app = rule.app?.trimmingCharacters(in: .whitespacesAndNewlines)
            if rule.when == .appFront {
                guard let app, AutoPages.isBundleID(app) else { throw AutoPageEditError.badApp }
                rule.app = app
            } else {
                guard app == nil || app!.isEmpty else { throw AutoPageEditError.badApp }
                rule.app = nil
            }
            guard !autoPages.contains(where: { $0.when == rule.when && $0.app == rule.app }) else {
                throw AutoPageEditError.duplicate
            }
            copy.autoPages.append(rule)
        case .remove(let index):
            guard autoPages.indices.contains(index) else { throw AutoPageEditError.badIndex }
            copy.autoPages.remove(at: index)
        case .move(let index, let by):
            let target = index + by
            guard abs(by) == 1, autoPages.indices.contains(index), autoPages.indices.contains(target) else {
                throw AutoPageEditError.badIndex
            }
            copy.autoPages.swapAt(index, target)
        case .idleHome(let minutes):
            guard (0...AutoPages.maxIdleHomeMinutes).contains(minutes) else {
                throw AutoPageEditError.badMinutes
            }
            copy.settings.idleHomeMinutes = minutes
        }
        return copy
    }
}

extension AutoPages {
    /// Choices for "go back to the first page after" in the panel; 0 = off.
    public static let idleHomeChoices = [0, 1, 2, 5, 10, 15, 30, 60]

    /// A plausible bundle ID (`com.example.App`): letters, digits, `.`, `-`, `_` (a few real
    /// apps use it), at least one dot,
    /// at most 255 bytes. Only compared with the frontmost app's ID, never run.
    public static func isBundleID(_ s: String) -> Bool {
        guard !s.isEmpty, s.utf8.count <= 255, s.contains("."), !s.hasPrefix("."), !s.hasSuffix(".") else {
            return false
        }
        return s.unicodeScalars.allSatisfy {
            ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0)
                || $0 == "." || $0 == "-" || $0 == "_"
        }
    }
}
