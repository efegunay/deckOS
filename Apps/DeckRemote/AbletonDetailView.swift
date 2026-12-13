import DeckCore
import SwiftUI

/// The selected track's details on the Ableton Live page (protocol.md 7.5): volume, pan, sends to Live's return
/// tracks and its devices on and off. A wide window over the mixer on an iPad, a sheet on an iPhone. Display only:
/// every part sends the page's own control IDs (security.md K1).
struct AbletonDetailView: View {
    let view: RemoteViewState
    /// Changes with the selected track.
    let selected: String
    let connected: Bool
    /// The room there is. Nil in a sheet, which the content fills.
    let available: CGSize?
    /// The sheet is low and wide: an iPhone in landscape.
    var wideSheet = false
    let onFader: (DynamicSlot, FaderPhase, Double) -> Void
    let onPress: (DynamicSlot) -> Void
    let onClose: () -> Void
    /// Narrow: devices in place of the sends.
    @State private var showsDevices = false
    /// A slider is being moved: the lists hold still.
    @State private var sliding = false

    private static let padding: CGFloat = 20
    private static let gap: CGFloat = 12

    private struct Row: Identifiable {
        let index: Int
        let state: ControlState
        var id: Int { index }
    }

    private func state(_ slot: DynamicSlot) -> ControlState? { view.states[slot.controlID] }
    private func state(_ slot: AbletonDetailSlot) -> ControlState? { state(.abletonDetail(slot)) }

    private func rows(_ count: Int, _ slot: (Int) -> AbletonDetailSlot) -> [Row] {
        (0..<count).compactMap { i in
            state(slot(i)).flatMap { $0.hidden == true ? nil : Row(index: i, state: $0) }
        }
    }

    /// Live's script has answered for this track.
    private var known: Bool { state(.pan).map { $0.hidden != true } ?? false }
    private var name: String { state(.abletonSelected)?.title ?? "" }

    var body: some View {
        let sends = rows(AbletonParameter.sends) { .send($0) }
        let devices = rows(AbletonParameter.devices) { .device($0) }
        Group {
            if let available {
                let wide = available.width >= 700
                content(sends, devices, wide: wide)
                    .padding(Self.padding)
                    .frame(width: min(available.width, wide ? 820 : 440),
                           height: min(available.height, wide ? 460 : available.height))
                    .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(DeckStyle.surface)
                        .shadow(color: .black.opacity(0.4), radius: 30))
                    .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12)))
                    // A touch on the window never reaches the mixer under it.
                    .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .onTapGesture {}
            } else {
                content(sends, devices, wide: wideSheet)
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onClose)
    }

    private func content(_ sends: [Row], _ devices: [Row], wide: Bool) -> some View {
        VStack(spacing: Self.gap) {
            header
            Rectangle().fill(DeckStyle.separator).frame(height: 1)
            if wide {
                HStack(alignment: .top, spacing: 16) {
                    card {
                        main
                        if !sends.isEmpty {
                            title("Sends", sends.count).padding(.top, Self.gap)
                            list { sendRows(sends) }
                        }
                    }
                    card {
                        title("Devices", devices.count)
                        deviceList(devices)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            } else {
                main
                switcher(sends.count, devices.count)
                if showsDevices {
                    deviceList(devices)
                } else if sends.isEmpty {
                    note(known ? "No sends on this track" : "")
                } else {
                    list { sendRows(sends) }
                }
                Spacer(minLength: 0)
            }
        }
        // Another track: a drag or a value just sent never carries over.
        .id("\(selected).\(name)")
    }

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 0) { content() }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(DeckStyle.well.opacity(0.5)))
    }

    private var header: some View {
        HStack(spacing: 10) {
            Capsule()
                .fill(state(.abletonSelected)?.color.map { Color(rgb: $0) } ?? DeckStyle.well)
                .frame(width: 5, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.title3.weight(.bold)).foregroundStyle(DeckStyle.text).lineLimit(1)
                Text("Selected track, also selected in Live")
                    .font(.subheadline)
                    .foregroundStyle(DeckStyle.secondaryText)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(DeckStyle.text)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(DeckStyle.well))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .frame(height: 48)
    }

    /// Volume and pan, with Live's own text for each.
    private var main: some View {
        VStack(spacing: 0) {
            slider(.volume, title: "Volume", normal: AbletonLive.unity)
            if known {
                slider(.pan, title: DynamicText.pan, normal: 0.5, centred: true)
            } else {
                Text("""
                    Ableton Live has not sent this track's details. If this stays, install the script again on \
                    the Mac: deckOS Settings, Integrations, Ableton Live. Then restart Live.
                    """)
                    .font(.footnote)
                    .foregroundStyle(DeckStyle.secondaryText)
                    .frame(maxWidth: .infinity, minHeight: FLSlider.height, alignment: .leading)
            }
        }
    }

    private func slider(_ slot: AbletonDetailSlot, title: String, normal: Double, centred: Bool = false) -> some View {
        let state = state(slot)
        let liveText = state?.subtitle ?? ""
        return FLSlider(name: title, value: state?.value ?? normal, normal: normal, centred: centred,
                        enabled: connected && state?.enabled == true,
                        text: { v in v == state?.value && !liveText.isEmpty ? liveText : "\(Int((v * 100).rounded()))%" },
                        liveText: liveText,
                        sliding: $sliding, onChange: { onFader(.abletonDetail(slot), $0, $1) }).equatable()
    }

    private func title(_ text: String, _ count: Int) -> some View {
        HStack(spacing: 6) {
            Text(text).foregroundStyle(DeckStyle.text)
            if count > 0 { Text("\(count)").foregroundStyle(DeckStyle.secondaryText) }
            Spacer()
        }
        .font(.body.weight(.semibold))
        .frame(height: 28)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(DeckStyle.secondaryText)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    private func switcher(_ sends: Int, _ devices: Int) -> some View {
        HStack(spacing: 2) {
            ForEach([false, true], id: \.self) { isDevices in
                let selected = showsDevices == isDevices
                Button { showsDevices = isDevices } label: {
                    HStack(spacing: 6) {
                        Text(isDevices ? "Devices" : "Sends")
                        Text("\(isDevices ? devices : sends)").foregroundStyle(DeckStyle.secondaryText)
                    }
                    .font(.subheadline.weight(selected ? .semibold : .medium))
                    .foregroundStyle(selected ? DeckStyle.text : DeckStyle.secondaryText)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Capsule().fill(selected ? DeckStyle.well : .clear).padding(.vertical, 4))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
        .background(Capsule().fill(DeckStyle.well.opacity(0.6)))
    }

    private func list(@ViewBuilder _ rows: () -> some View) -> some View {
        ScrollView { VStack(spacing: 0) { rows() } }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDisabled(sliding)
    }

    private func sendRows(_ rows: [Row]) -> some View {
        ForEach(rows) { row in
            let liveText = row.state.subtitle ?? ""
            HStack(spacing: 12) {
                Capsule().fill(row.state.color.map { Color(rgb: $0) } ?? DeckStyle.well).frame(width: 4, height: 24)
                FLSlider(name: row.state.title ?? "", value: row.state.value ?? 0, normal: 1, inline: true,
                         enabled: connected && row.state.enabled == true,
                         text: { v in v == row.state.value && !liveText.isEmpty ? liveText : "\(Int((v * 100).rounded()))%" },
                         liveText: liveText,
                         sliding: $sliding, onChange: { onFader(.abletonDetail(.send(row.index)), $0, $1) })
                    .equatable()
            }
            .frame(height: 48)
            // A return track may be renamed or removed in Live.
            .id("\(row.index).\(row.state.title ?? "")")
        }
    }

    @ViewBuilder private func deviceList(_ rows: [Row]) -> some View {
        if rows.isEmpty {
            note(known ? "No devices on this track" : "")
        } else {
            list {
                ForEach(rows) { row in
                    AbletonDeviceRow(name: row.state.title.flatMap { $0.isEmpty ? nil : $0 } ?? "Device \(row.index + 1)",
                                     on: row.state.active == true, enabled: connected && row.state.enabled == true) {
                        onPress(.abletonDetail(.device(row.index)))
                    }
                    .equatable()
                }
            }
            Text("Tap to turn on or off. Settings stay on the Mac.")
                .font(.footnote)
                .foregroundStyle(DeckStyle.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
        }
    }
}

/// A device of the track: its name and Live's on/off switch, the whole row a button.
private struct AbletonDeviceRow: View, Equatable {
    let name: String
    let on: Bool
    let enabled: Bool
    let onToggle: () -> Void

    static func == (a: Self, b: Self) -> Bool { a.name == b.name && a.on == b.on && a.enabled == b.enabled }

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 12) {
                Image(systemName: "power")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(on ? Color.white : DeckStyle.secondaryText)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(on ? DeckStyle.accent : DeckStyle.well))
                Text(name)
                    .font(.body)
                    .foregroundStyle(on ? DeckStyle.text : DeckStyle.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(on ? "On" : "Off").font(.subheadline).foregroundStyle(DeckStyle.secondaryText)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 52)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(DeckStyle.surface))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .padding(.bottom, 6)
        .accessibilityLabel(name)
        .accessibilityValue(on ? "On" : "Off")
        .accessibilityHint("Turns the device on or off")
    }
}
