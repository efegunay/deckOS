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
            // An upright page-sized card (the Music page in portrait, iPad included) stacks the
            // player like the iPhone's own Now Playing: cover on top, controls under it.
            let upright = geo.size.height > geo.size.width * 1.1 && geo.size.height >= 420
            // A wide page-sized card (the Music page) is drawn like Apple Music's full-screen player.
            let full = !upright && geo.size.width >= 640 && geo.size.height >= 380
            let tall = upright
                || (DeckStyle.isPhone && !full && geo.size.width < 640 && geo.size.height >= 420)
            ZStack {
                // Sized to the card: an aspect-fill cover is larger than the card and would
                // otherwise grow the stack past its cell (seen on the page-sized card).
                // `.clipped()` only clips rendering, so disable hit-testing on the overflow or
                // a wide card's tall artwork steals taps from `DeckTopBar` above it.
                background
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .allowsHitTesting(false)
                if full {
                    fullPlayer(size: geo.size)
                        .padding(36)
                        .opacity(connected ? 1 : 0.5)
                } else if tall {
                    tallPlayer(size: geo.size)
                        .padding(geo.size.width >= 500 ? 40 : 24)
                        .opacity(connected ? 1 : 0.5)
                } else {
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
            }
            .frame(width: geo.size.width, height: geo.size.height)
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
                    // A short card (an iPhone landscape stack) has room for one line at large text sizes.
                    .lineLimit(size.height < 200 ? 1 : 2)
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
                Self.appBadge(appIcon, size: large ? 32 : 24, radius: large ? 7 : 5.5)
            }
        }
    }

    /// The playing app's icon, decorative (the card already names the media).
    private static func appBadge(_ icon: UIImage, size: CGFloat, radius: CGFloat) -> some View {
        Image(uiImage: icon)
            .resizable()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .accessibilityHidden(true)
    }

    /// Apple Music's full-screen Now Playing: a large cover on the left; the app, title and
    /// artist, scrubber and large buttons on the right.
    private func fullPlayer(size: CGSize) -> some View {
        let side = min(size.height - 72, (size.width - 72) * 0.48)
        return HStack(alignment: .center, spacing: 44) {
            cover(side: side)
            VStack(alignment: .leading, spacing: 0) {
                if let appIcon {
                    Self.appBadge(appIcon, size: 28, radius: 6.5)
                        .padding(.bottom, 14)
                }
                Text(media.title)
                    .font(.title.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                if let artist = media.artist {
                    Text(media.album.map { "\(artist) — \($0)" } ?? artist)
                        .font(.title3)
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(2)
                        .padding(.top, 4)
                }
                Spacer(minLength: 20)
                progress
                controls(large: true, scale: 1.4)
                    .padding(.top, 20)
                Spacer(minLength: 12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The iPhone's Now Playing: a large cover on top, then title and artist, scrubber and
    /// buttons, all centred.
    private func tallPlayer(size: CGSize) -> some View {
        // An iPad's upright card is wider: larger type and buttons, like the iPad's own player.
        let big = size.width >= 500
        let inset: CGFloat = big ? 80 : 48
        let side = max(80, min(size.width - inset, size.height - inset - (big ? 290 : 210)))
        return VStack(spacing: 0) {
            cover(side: side)
            Spacer(minLength: 16)
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(media.title)
                        .font((big ? Font.title : .title3).weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let artist = media.artist {
                        Text(artist)
                            .font(big ? .title3 : .body)
                            .foregroundStyle(.white.opacity(0.6))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if let appIcon {
                    Self.appBadge(appIcon, size: 28, radius: 6.5)
                }
            }
            progress
                .padding(.top, big ? 22 : 14)
            controls(large: true, scale: big ? 1.35 : 1)
                .padding(.top, big ? 16 : 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func cover(side: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: side * 0.08, style: .continuous)
        return Group {
            if let artwork {
                Image(uiImage: artwork).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    DeckStyle.well
                    Image(systemName: "music.note")
                        .font(.system(size: side * 0.4, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        // `.clipShape` only clips rendering; non-square artwork must not intercept nearby taps.
        .allowsHitTesting(false)
        .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
        .accessibilityHidden(true)
    }

    /// The Lock Screen's thin scrubber with elapsed and remaining time. Display only.
    private var progress: some View {
        // Nothing moves while paused or without a duration.
        let period: TimeInterval = media.playing && media.duration != nil ? 1 : 3600
        return TimelineView(.periodic(from: .now, by: period)) { context in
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
        // A new timeline on play or pause: the hour-long wait must not outlive the pause.
        .id(period)
        .opacity(media.duration == nil ? 0 : 1)
    }

    private func controls(large: Bool, scale: CGFloat = 1) -> some View {
        HStack {
            Spacer()
            button(.previous, symbol: "backward.fill", label: "Previous", size: (large ? 30 : 20) * scale)
            Spacer()
            button(.playPause, symbol: media.playing ? "pause.fill" : "play.fill",
                   label: media.playing ? "Pause" : "Play", size: (large ? 40 : 26) * scale)
            Spacer()
            button(.next, symbol: "forward.fill", label: "Next", size: (large ? 30 : 20) * scale)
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
        // A smart stack routes its classified taps by these frames (protocol.md 7.6 "Stack").
        .anchorPreference(key: MediaPartFramesKey.self, value: .bounds) { [part: $0] }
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
