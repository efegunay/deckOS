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

    /// A key symbol (protocol.md 7.4): the SF Symbol in white on a round plate in the symbol's
    /// tint, like a Control Center button that is on: media pink, system grey, pages blue. The
    /// colour comes from the fixed `KeySymbols` table, so it says what kind of key it is without
    /// the remote knowing the action (K1).
    static func png(symbol: KeySymbol) -> Data? {
        let side = 128
        let config = NSImage.SymbolConfiguration(pointSize: 50, weight: .semibold)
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
        // A Control Center button: a round plate. The iPad draws these keys round and app keys
        // as their own icons, so the two read apart at a glance.
        plateColor(symbol.tint).setFill()
        NSBezierPath(ovalIn: square).fill()
        let size = glyph.size
        let scale = min(1, 60 / max(size.width, size.height))
        let w = size.width * scale, h = size.height * scale
        glyph.draw(in: NSRect(x: (CGFloat(side) - w) / 2, y: (CGFloat(side) - h) / 2, width: w, height: h))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.representation(using: .png, properties: [:]),
              data.count <= Limits.iconMaxBytes else { return nil }
        return data
    }

    /// iOS dark-mode system colours, fixed so the PNG (and its hash) does not depend on the
    /// Mac's appearance. Grey stays the dark Control Center grey.
    static func plateColor(_ tint: KeySymbol.Tint) -> NSColor {
        func rgb(_ r: Int, _ g: Int, _ b: Int) -> NSColor {
            NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255,
                    alpha: 1)
        }
        switch tint {
        case .gray: return rgb(58, 58, 60)
        case .blue: return rgb(10, 132, 255)
        case .green: return rgb(48, 209, 88)
        case .indigo: return rgb(94, 92, 230)
        case .orange: return rgb(255, 159, 10)
        case .pink: return rgb(255, 55, 95)
        case .purple: return rgb(191, 90, 242)
        case .red: return rgb(255, 69, 58)
        case .teal: return rgb(64, 200, 224)
        }
    }
}
