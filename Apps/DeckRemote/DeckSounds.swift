import AudioToolbox
import Foundation

/// Short system sounds in place of haptics: iPads have no Taptic Engine, so `sensoryFeedback`
/// plays nothing there. Sounds are local only; nothing is sent to the Mac (K1). They follow the
/// iPad's mute and volume, and can be turned off in Settings ("Sesler").
enum DeckSounds {
    static let enabledKey = "deckSoundsEnabled"

    /// On unless the user turned it off.
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    /// A key or card button went down: the keyboard click.
    static func click() { play(1104) }

    /// A key was pressed while the Mac is not connected: nothing was sent (protocol.md 8).
    static func notSent() { play(1053) }

    /// A Claude Code permission card opened (protocol.md 7.7).
    static func prompt() { play(1007) }

    /// The Mac moved this iPad to another page by itself (automatic page, protocol.md 7.3).
    static func pageChanged() { play(1103) }

    private static func play(_ id: SystemSoundID) {
        guard enabled else { return }
        AudioServicesPlaySystemSound(id)
    }
}
