import DeckCore
import SwiftUI
import UIKit

/// The Now Playing card (protocol.md 7.6 `media`), drawn like the Lock Screen's music player:
/// cover, title and artist, a progress bar with elapsed and remaining time, and back, play/pause
/// and forward. The buttons send only the control ID and a fixed `part` (protocol.md 6.1, K1);
/// the Mac picks the app. Progress moves on from the Mac's `positionAt` on the iPad's clock.
struct NowPlayingCard: View {
    let media: NowPlaying
    let artwork: UIImage?
    let appIcon: UIImage?
    /// Connected and the Mac has an app to send the buttons to.
    let enabled: Bool
    let connected: Bool
    let onPart: (MediaPart) -> Void
    /// Counts taps on the buttons, for one haptic per tap.
    @State private var taps = 0

    var body: some View {
        GeometryReader { geo in
            let large = geo.size.height >= 260
            ZStack {
                background
                VStack(alignment: .leading, spacing: 0) {
                    header(large: large, size: geo.size)
                    Spacer(minLength: 8)
                    progress
                    controls(large: large)
                        .padding(.top, large ? 14 : 6)
                }
                .padding(large ? 24 : 16)
                .opacity(connected ? 1 : 0.5)
            }
            .clipShape(RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous))
        }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
    }

    // MARK: Parts

    /// The cover, blurred and darkened, behind everything; a plain surface without one.
    private var background: some View {
        ZStack {
            DeckStyle.surface
            if let artwork {
                Image(uiImage: artwork)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .blur(radius: 60, opaque: true)
                    .saturation(1.4)
                    .overlay(Color.black.opacity(0.45))
                    .accessibilityHidden(true)
            }
        }
    }

    private func header(large: Bool, size: CGSize) -> some View {
        let side = large ? min(size.height * 0.42, size.width * 0.38) : min(size.height * 0.42, 64)
        return HStack(alignment: .center, spacing: large ? 18 : 12) {
            cover(side: side)
            VStack(alignment: .leading, spacing: 2) {
                Text(media.title)
                    .font(large ? .title3.weight(.semibold) : .headline)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                if let artist = media.artist {
                    Text(artist)
                        .font(large ? .title3 : .subheadline)
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .overlay(alignment: .topTrailing) {
            if let appIcon {
                Image(uiImage: appIcon)
                    .resizable()
                    .frame(width: large ? 32 : 24, height: large ? 32 : 24)
                    .clipShape(RoundedRectangle(cornerRadius: large ? 7 : 5.5, style: .continuous))
                    .accessibilityHidden(true)
            }
        }
    }

    private func cover(side: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: side * 0.08, style: .continuous)
        return Group {
            if let artwork {
                Image(uiImage: artwork).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color(uiColor: .tertiarySystemFill)
                    Image(systemName: "music.note")
                        .font(.system(size: side * 0.4, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
        .accessibilityHidden(true)
    }

    /// The Lock Screen's thin scrubber with elapsed and remaining time. Display only.
    private var progress: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let duration = media.duration ?? 0
            let position = media.position(at: context.date.timeIntervalSince1970) ?? 0
            let share = duration > 0 ? min(max(position / duration, 0), 1) : 0
            VStack(spacing: 6) {
                GeometryReader { bar in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.25))
                        Capsule().fill(.white.opacity(0.85)).frame(width: bar.size.width * share)
                    }
                }
                .frame(height: 6)
                HStack {
                    Text(duration > 0 ? Self.clock(position) : "")
                    Spacer()
                    Text(duration > 0 ? "-" + Self.clock(duration - position) : "")
                }
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.55))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(duration > 0 ? "\(Self.clock(position)) / \(Self.clock(duration))" : "")
        }
        .opacity(media.duration == nil ? 0 : 1)
    }

    private func controls(large: Bool) -> some View {
        HStack {
            Spacer()
            button(.previous, symbol: "backward.fill", label: "Önceki", size: large ? 30 : 20)
            Spacer()
            button(.playPause, symbol: media.playing ? "pause.fill" : "play.fill",
                   label: media.playing ? "Duraklat" : "Oynat", size: large ? 40 : 26)
            Spacer()
            button(.next, symbol: "forward.fill", label: "Sonraki", size: large ? 30 : 20)
            Spacer()
        }
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
    }

    private func button(_ part: MediaPart, symbol: String, label: String, size: CGFloat) -> some View {
        Button {
            taps += 1
            onPart(part)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }

    /// "2:40", "1:02:05".
    static func clock(_ seconds: Double) -> String {
        let s = max(Int(seconds.rounded(.down)), 0)
        if s >= 3_600 { return String(format: "%d:%02d:%02d", s / 3_600, s / 60 % 60, s % 60) }
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
