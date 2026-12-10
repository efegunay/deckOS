import AppKit
import DeckCore

/// Renders app icons and key symbols to PNG for the remote (protocol.md 7.4). Only the image
/// bytes leave the Mac, never the app's path; the remote asks for them by hash.
enum AppIcons {
    /// Square PNG sizes to try, largest first, until one fits `Limits.iconMaxBytes`.
    static let sides = [256, 128]

    /// The icon of an installed app, or nil if no app has this bundle ID.
    static func png(bundleID: String) -> Data? {
        let workspace = NSWorkspace.shared
        guard let url = workspace.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let icon = workspace.icon(forFile: url.path)
        for side in sides {
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
                                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                             isPlanar: false, colorSpaceName: .deviceRGB,
                                             bytesPerRow: 0, bitsPerPixel: 0),
                  let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
            rep.size = NSSize(width: side, height: side)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            icon.draw(in: NSRect(x: 0, y: 0, width: side, height: side), from: .zero,
                      operation: .copy, fraction: 1)
            NSGraphicsContext.restoreGraphicsState()
            if let data = rep.representation(using: .png, properties: [:]),
               data.count <= Limits.iconMaxBytes {
                return data
            }
        }
        return nil
    }

    /// A key symbol (protocol.md 7.4): the SF Symbol in white on a rounded square of its system
    /// color, like a Settings icon, so it reads the same in light and dark mode on the iPad.
    static func png(symbol: KeySymbol) -> Data? {
        let side = 128
        let config = NSImage.SymbolConfiguration(pointSize: 56, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
        guard let glyph = NSImage(systemSymbolName: symbol.name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config),
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                         isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        rep.size = NSSize(width: side, height: side)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let square = NSRect(x: 0, y: 0, width: side, height: side)
        // The light appearance's colors: the square is the same in both modes on the iPad.
        let radius = CGFloat(side) * 0.225
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
            color(symbol.tint).setFill()
            NSBezierPath(roundedRect: square, xRadius: radius, yRadius: radius).fill()
        }
        let size = glyph.size
        let scale = min(1, 72 / max(size.width, size.height))
        let w = size.width * scale, h = size.height * scale
        glyph.draw(in: NSRect(x: (CGFloat(side) - w) / 2, y: (CGFloat(side) - h) / 2, width: w, height: h))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.representation(using: .png, properties: [:]),
              data.count <= Limits.iconMaxBytes else { return nil }
        return data
    }

    private static func color(_ tint: KeySymbol.Tint) -> NSColor {
        switch tint {
        case .blue: return .systemBlue
        case .gray: return .systemGray
        case .green: return .systemGreen
        case .indigo: return .systemIndigo
        case .orange: return .systemOrange
        case .pink: return .systemPink
        case .purple: return .systemPurple
        case .red: return .systemRed
        case .teal: return .systemTeal
        }
    }
}
