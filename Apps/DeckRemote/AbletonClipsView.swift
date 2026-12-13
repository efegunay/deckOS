import DeckCore
import SwiftUI

/// The Clips part of the Ableton Live Mixer page (protocol.md 7.5): Live's session view, the shown tracks by five
/// scenes, a scene column and a row of stop keys. Display only: each cell sends its own control ID (security.md K1).
struct AbletonClipsView: View {
    let view: RemoteViewState
    /// The strips on screen (0..<8, or four on an iPhone in portrait).
    let strips: [Int]
    /// Places in a row, so cells keep their width when Live has fewer tracks.
    let places: Int
    let connected: Bool
    let press: (DynamicSlot) -> Void

    private func state(_ slot: DynamicSlot) -> ControlState? { view.states[slot.controlID] }
    private var spacing: CGFloat { DeckStyle.isPhone ? 6 : 10 }

    var body: some View {
        Grid(horizontalSpacing: spacing, verticalSpacing: spacing) {
            GridRow {
                ForEach(strips, id: \.self) { trackHeader($0) }
                fillers
                sceneHeader
            }
            ForEach(0..<AbletonClips.perPage, id: \.self) { row in
                GridRow {
                    ForEach(strips, id: \.self) { clip(.abletonClip($0, row), place: place($0, row)) }
                    fillers
                    scene(row)
                }
            }
            GridRow {
                ForEach(strips, id: \.self) { stop($0) }
                fillers
                stopAll
            }
        }
    }

    @ViewBuilder private var fillers: some View {
        ForEach(strips.count..<max(strips.count, places), id: \.self) { _ in Color.clear }
    }

    // MARK: Parts

    private func trackHeader(_ strip: Int) -> some View {
        let state = state(.abletonVolume(strip))
        return Text(state?.title ?? "")
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(DeckStyle.surface))
            .overlay(alignment: .top) {
                Capsule().fill(state?.color.map { Color(rgb: $0) } ?? DeckStyle.well).frame(height: 3)
            }
            .accessibilityAddTraits(.isHeader)
    }

    private var sceneHeader: some View {
        HStack(spacing: 2) {
            Text("Scenes")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .padding(.leading, 10)
            Spacer(minLength: 0)
            pageKey(up: true)
            pageKey(up: false)
        }
        .frame(maxWidth: .infinity, minHeight: 36)
        .background(RoundedRectangle(cornerRadius: 10).fill(DeckStyle.surface))
    }

    /// Scenes before or after the five shown.
    private func pageKey(up: Bool) -> some View {
        let slot = DynamicSlot.abletonScenes(up: up)
        let state = state(slot)
        let enabled = connected && state?.enabled == true
        return Button { press(slot) } label: {
            Image(systemName: up ? "chevron.up" : "chevron.down")
                .font(.subheadline.weight(.semibold))
                .frame(width: 36, height: 36)
                // HIG: a 44 pt touch area around the 36 pt arrow, without moving the header.
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                .padding(-4)
        }
        .buttonStyle(.plain)
        .foregroundStyle(enabled ? DeckStyle.text : DeckStyle.secondaryText.opacity(0.4))
        .disabled(!enabled)
        .accessibilityLabel(up ? "Previous scenes" : "Next scenes")
        .accessibilityValue(state?.title ?? "")
    }

    /// "Bass, Verse" for VoiceOver: the track and the scene of a clip cell.
    private func place(_ strip: Int, _ row: Int) -> String {
        [state(.abletonVolume(strip))?.title, state(.abletonScene(row))?.title]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    @ViewBuilder private func clip(_ slot: DynamicSlot, place: String) -> some View {
        if let state = state(slot), state.hidden != true {
            AbletonClipCell(state: state, enabled: connected && state.enabled == true, place: place) {
                press(slot)
            }
        } else {
            RoundedRectangle(cornerRadius: 12).fill(DeckStyle.surface.opacity(0.4))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder private func scene(_ row: Int) -> some View {
        let slot = DynamicSlot.abletonScene(row)
        if let state = state(slot), state.hidden != true {
            let queued = state.subtitle == "queued"
            let unknown = state.subtitle == "unknown"
            Button { press(slot) } label: {
                HStack(spacing: 6) {
                    Text(state.title ?? "")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: unknown ? "arrow.clockwise" : queued ? "clock" : "play.fill")
                        .font(.subheadline)
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 12).fill(DeckStyle.well))
                .overlay(alignment: .leading) {
                    if let color = state.color {
                        Capsule().fill(Color(rgb: color)).frame(width: 4).padding(.vertical, 10).padding(.leading, 3)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .disabled(!connected || state.enabled != true)
            .accessibilityLabel("Scene \(state.title ?? "")")
            .accessibilityValue(queued ? "Queued" : unknown ? "Not loaded" : "")
            .accessibilityHint(unknown ? "Loads these scenes" : "Launches the scene")
        } else {
            Color.clear
        }
    }

    @ViewBuilder private func stop(_ strip: Int) -> some View {
        let slot = DynamicSlot.abletonStopTrack(strip)
        if let state = state(slot), state.hidden != true {
            stopKey(slot, title: nil, active: state.active == true, enabled: state.enabled == true,
                    label: "Stop \(self.state(.abletonVolume(strip))?.title ?? "track")")
        } else {
            Color.clear.frame(height: 44)
        }
    }

    private var stopAll: some View {
        stopKey(.abletonStopAll, title: "Stop All", active: false,
                enabled: state(.abletonStopAll)?.enabled == true, label: "Stop all clips")
    }

    private func stopKey(_ slot: DynamicSlot, title: String?, active: Bool, enabled: Bool,
                         label: String) -> some View {
        Button { press(slot) } label: {
            HStack(spacing: 6) {
                Image(systemName: "stop.fill").font(.caption)
                if let title { Text(title).font(.subheadline.weight(.medium)).lineLimit(1) }
            }
            .foregroundStyle(active ? DeckStyle.text : DeckStyle.secondaryText)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 10).fill(DeckStyle.well))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(!connected || !enabled)
        .accessibilityLabel(label)
    }
}

/// One clip slot: Live's clip colour and name, a play mark while it plays, a clock while queued. An empty slot
/// shows a stop mark (it stops the track) or a red dot when the track is armed (it records).
private struct AbletonClipCell: View, Equatable {
    let state: ControlState
    let enabled: Bool
    /// Track and scene, for VoiceOver.
    let place: String
    let action: () -> Void

    static func == (a: Self, b: Self) -> Bool {
        a.state == b.state && a.enabled == b.enabled && a.place == b.place
    }

    private var empty: Bool { state.title == nil }
    private var playing: Bool { state.active == true }
    private var queued: Bool { state.subtitle == "queued" }
    private var recording: Bool { state.subtitle == "recording" }
    private var unknown: Bool { state.subtitle == "unknown" }

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 12)
                    .fill(empty ? DeckStyle.surface : state.color.map { Color(rgb: $0) } ?? DeckStyle.well)
                    .opacity(queued ? 0.6 : 1)
                if empty {
                    Group {
                        if unknown {
                            // Another iPad shows another part of Live's session: tap to load this one.
                            Image(systemName: "arrow.clockwise")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(DeckStyle.secondaryText)
                        } else if state.subtitle == "armed" {
                            Circle().fill(DeckStyle.danger).frame(width: 12, height: 12)
                        } else {
                            RoundedRectangle(cornerRadius: 2).fill(DeckStyle.secondaryText.opacity(0.4))
                                .frame(width: 10, height: 10)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Text(state.title ?? "")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.black.opacity(0.85))
                        .lineLimit(2)
                        .padding(10)
                    Image(systemName: recording ? "record.circle" : queued ? "clock" : "play.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(recording ? DeckStyle.danger : .black.opacity(0.85))
                        .opacity(playing || queued || recording ? 1 : 0)
                        .padding(10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
            }
            .overlay {
                if playing || recording {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(recording ? DeckStyle.danger : .white, lineWidth: 3)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel((unknown ? "Not loaded, tap to load"
                             : empty ? state.subtitle == "armed" ? "Empty slot, records" : "Empty slot"
                             : state.title ?? "") + (place.isEmpty ? "" : ", \(place)"))
        .accessibilityValue(recording ? "Recording" : playing ? "Playing" : queued ? "Queued" : "")
    }
}
