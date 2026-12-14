import Foundation

/// The colours a remote draws the Claude and Codex pages in (protocol.md 7.6 "Page themes"):
/// each AI's own palette instead of the Fitness rings' pink, green and cyan. Chosen by the
/// remote from the page's `pageID`, or for one tile from its `ControlState.theme` (Home's rings);
/// the page background and cards stay the system ones. Display only.
public enum PageTheme: String, CaseIterable, Sendable {
    /// Anthropic's clay (#D97757) with sand and olive.
    case claude
    /// OpenAI-style black and white with one blue accent.
    case codex
    /// Antigravity's blue, indigo and cyan palette.
    case antigravity

    /// The theme of the page with this ID: Claude (`claude`), Codex (`CodexPage.pageID`) and
    /// Antigravity (`AntigravityPage.pageID`); nil for every other page.
    public init?(pageID: String) {
        switch pageID {
        case "claude": self = .claude
        case CodexPage.pageID: self = .codex
        case AntigravityPage.pageID: self = .antigravity
        default: return nil
        }
    }

    /// The palette for light or dark mode.
    public func palette(dark: Bool) -> ThemePalette {
        switch (self, dark) {
        case (.claude, false):
            return ThemePalette(rings: [0xD97757, 0xC4864F, 0x788C5D], ringText: [0xB5512F, 0x8A5A2B, 0x56683F],
                                chart: 0xD97757, running: 0xC2603D, keyFill: 0xB5512F, keyText: 0xFFFFFF,
                                titleDesign: .serif)
        case (.claude, true):
            return ThemePalette(rings: [0xD97757, 0xE3B38A, 0x98AC74], ringText: [0xE5906F, 0xEBC09A, 0xA9BC86],
                                chart: 0xD97757, running: 0xE5906F, keyFill: 0xB5512F, keyText: 0xFFFFFF,
                                titleDesign: .serif)
        case (.codex, false):
            return ThemePalette(rings: [0x0D0D0D, 0x0A7AE6, 0x76767B], ringText: [0x0D0D0D, 0x0866C6, 0x5E5E63],
                                chart: 0x0A7AE6, running: 0x0866C6, keyFill: 0x0D0D0D, keyText: 0xFFFFFF,
                                titleDesign: .monospaced)
        case (.codex, true):
            return ThemePalette(rings: [0xF2F2F2, 0x339CFF, 0x8E8E93], ringText: [0xF2F2F2, 0x5AB0FF, 0xAEAEB2],
                                chart: 0x339CFF, running: 0x5AB0FF, keyFill: 0xF2F2F2, keyText: 0x0D0D0D,
                                titleDesign: .monospaced)
        case (.antigravity, false):
            return ThemePalette(rings: [0x2563EB, 0x6D28D9, 0x0891B2], ringText: [0x1D4ED8, 0x5B21B6, 0x0E7490],
                                chart: 0x2563EB, running: 0x2563EB, keyFill: 0x1D4ED8, keyText: 0xFFFFFF,
                                titleDesign: .rounded)
        case (.antigravity, true):
            return ThemePalette(rings: [0x60A5FA, 0xA78BFA, 0x22D3EE], ringText: [0x93C5FD, 0xC4B5FD, 0x67E8F9],
                                chart: 0x60A5FA, running: 0x60A5FA, keyFill: 0x2563EB, keyText: 0xFFFFFF,
                                titleDesign: .rounded)
        }
    }
}

/// One mode of a `PageTheme`, as 0xRRGGBB colours. Text colours keep at least 4.5:1 against the
/// card they sit on and graphics at least 3:1 (WCAG 2.1 AA, 1.4.3 and 1.4.11; PageThemeTests).
public struct ThemePalette: Equatable, Sendable {
    /// The card surface the remote draws tiles on (`secondarySystemGroupedBackground`).
    public static let lightSurface: UInt32 = 0xFFFFFF
    public static let darkSurface: UInt32 = 0x1C1C1E

    public enum TitleDesign: String, Sendable { case serif, monospaced, rounded }

    /// Ring colours, outermost first (`TileRing.maxRings` of them).
    public var rings: [UInt32]
    /// The legend label of each ring.
    public var ringText: [UInt32]
    /// The `series` chart and the large value above it.
    public var chart: UInt32
    /// The dot of a `running` row (a graphic: 3:1).
    public var running: UInt32
    /// The round button of a key without an icon, and the glyph on it.
    public var keyFill: UInt32
    public var keyText: UInt32
    /// The font design of the page title and a tile's large value.
    public var titleDesign: TitleDesign

    /// WCAG 2.1 relative luminance of 0xRRGGBB.
    public static func luminance(_ rgb: UInt32) -> Double {
        func channel(_ shift: UInt32) -> Double {
            let c = Double((rgb >> shift) & 0xFF) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    }

    /// WCAG 2.1 contrast ratio of two colours, 1...21.
    public static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
}
