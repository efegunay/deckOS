import AppKit
import DeckCore

/// Renders app icons to PNG for the remote (protocol.md 7.4). Only the image bytes leave the
/// Mac, never the app's path; the remote asks for them by hash.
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
}
