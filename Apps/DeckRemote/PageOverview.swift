import DeckCore
import SwiftUI
import UIKit

/// How the deck follows light and dark mode (HIG: Dark Mode). Kept on this iPad only.
enum DeckAppearance: String, CaseIterable, Identifiable {
    case automatic, light, dark

    static let storageKey = "deckAppearance"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    /// Nil follows the iPad's own setting.
    var colorScheme: ColorScheme? {
        switch self {
        case .automatic: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// Every page at once, like "Edit Pages" on the iPadOS Home Screen: opened by a long press on
/// the page dots. Each page is a small live drawing of the layout and states this iPad already
/// has from `snapshot`/`state.patch`; nothing new comes from the Mac. Tapping a page sends the
/// same `page.request { pageID }` as a page dot (protocol.md 7.3): a request, not an action
/// (K1). Menu pages (`PageLayout.hidden`) are left out, as they have no dot.
struct PageOverview: View {
    @ObservedObject var controller: RemoteController
    let onClose: () -> Void

    var body: some View {
        GeometryReader { geo in
            let window = geo.size.height > 0 ? geo.size.width / geo.size.height : 4 / 3
            // Upright (iPhone, iPad in portrait or a narrow window) the window's shape would squeeze
            // a wide page into a tall card: the page's own grid gives the shape then.
            let grid = controller.view?.layout.grid
            let aspect = window >= 1 ? window
                : grid.map { CGFloat(max($0.columns, 1)) / CGFloat(max($0.rows, 1)) } ?? window
            let columns = [GridItem(.adaptive(minimum: 240, maximum: 340), spacing: 36)]
            ZStack {
                Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
                VStack(spacing: 18) {
                    HStack {
                        Text("Tap a page to go to it")
                            .font(.subheadline)
                            .foregroundStyle(DeckStyle.secondaryText)
                        Spacer()
                        Button("Done", action: onClose)
                            .font(.headline)
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                    }
                    .padding(.horizontal, 16)
                    if let view = controller.view {
                        ScrollView {
                            LazyVGrid(columns: columns, spacing: 32) {
                                ForEach(view.layout.pages.filter { $0.hidden != true }, id: \.pageID) { page in
                                    tile(page, view: view, aspect: aspect)
                                }
                            }
                            // Room for the current page's ring and check mark, which sit outside
                            // the thumbnail; the scroll view clips at its edges.
                            .padding(16)
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 20)
            }
        }
        // VoiceOver's two-finger scrub closes it like Done.
        .accessibilityAction(.escape, onClose)
        .transition(.opacity)
    }

    private func tile(_ page: PageLayout, view: RemoteViewState, aspect: CGFloat) -> some View {
        let current = page.pageID == view.layout.currentPageID
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return Button {
            if !current { controller.requestPage(PageRequestBody(pageID: page.pageID)) }
            onClose()
        } label: {
            VStack(spacing: 10) {
                PageThumbnail(page: page, view: view, icons: controller.icons, stacks: controller.stacks)
                    .aspectRatio(aspect, contentMode: .fit)
                    .clipShape(shape)
                    .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
                    .overlay {
                        if current {
                            shape.inset(by: -5).stroke(DeckStyle.accent, lineWidth: 3)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if current {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title2)
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, DeckStyle.accent)
                                .offset(x: 12, y: -12)
                        }
                    }
                Text(page.title.isEmpty ? "Page" : page.title)
                    .font(.headline)
                    .foregroundStyle(DeckStyle.text)
                    .lineLimit(1)
            }
            // The thumbnail takes no touches (`allowsHitTesting(false)`), so without this only
            // the title under it was tappable: the whole tile is the button.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(page.title.isEmpty ? "Page" : page.title)
        .accessibilityAddTraits(current ? .isSelected : [])
    }
}

/// A small drawing of one page: the wallpaper, then each control as a simple shape in its grid
/// cell, with the host's icon or cover where there is one. Display only.
struct PageThumbnail: View {
    let page: PageLayout
    let view: RemoteViewState
    let icons: [String: UIImage]
    var stacks = SmartStacks()

    var body: some View {
        GeometryReader { geo in
            let grid = view.layout.grid
            let cols = CGFloat(max(grid.columns, 1)), rows = CGFloat(max(grid.rows, 1))
            let pad = geo.size.width * 0.05
            let spacing = geo.size.width * 0.018
            let cellW = max(1, (geo.size.width - 2 * pad - spacing * (cols - 1)) / cols)
            let cellH = max(1, (geo.size.height - 2 * pad - spacing * (rows - 1)) / rows)
            ZStack(alignment: .topLeading) {
                Wallpaper()
                // Of a smart stack, only the tile in front (protocol.md 7.6 "Stack").
                let behind = Set(stacks.stacks.filter { $0.key.pageID == page.pageID }.values
                    .flatMap { s in s.members.filter { $0 != s.front } })
                let shown = page.controls.filter {
                    view.states[$0.controlID]?.hidden != true && !behind.contains($0.controlID)
                }
                if FLMixerView.isMixer(page) {
                    FLMixerThumbnail().padding(pad)
                } else {
                    ForEach(shown, id: \.controlID) { c in
                        shape(c, state: view.states[c.controlID], cell: min(cellW, cellH))
                            .frame(width: cellW * CGFloat(c.colSpan) + spacing * CGFloat(c.colSpan - 1),
                                   height: cellH * CGFloat(c.rowSpan) + spacing * CGFloat(c.rowSpan - 1))
                            .offset(x: pad + CGFloat(c.col) * (cellW + spacing),
                                    y: pad + CGFloat(c.row) * (cellH + spacing))
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func shape(_ c: ControlLayout, state: ControlState?, cell: CGFloat) -> some View {
        let card = RoundedRectangle(cornerRadius: cell * 0.18, style: .continuous)
        switch c.kind {
        case .fader:
            Capsule().fill(.regularMaterial).environment(\.colorScheme, .dark)
                .padding(.horizontal, cell * 0.2)
        case .rotary:
            Circle().fill(DeckStyle.surface).padding(cell * 0.1)
        case .key:
            if let media = state?.media {
                card.fill(DeckStyle.surface).overlay(alignment: .leading) {
                    if let art = media.artworkHash.flatMap({ icons[$0] }) {
                        Image(uiImage: art).resizable().scaledToFill()
                            .frame(width: cell * 0.6, height: cell * 0.6)
                            .clipShape(RoundedRectangle(cornerRadius: cell * 0.06, style: .continuous))
                            .padding(cell * 0.12)
                    }
                }
            } else if state?.clock != nil {
                // The Lock Screen clock has no card: a big time on the wallpaper.
                TimelineView(.everyMinute) { context in
                    Text(context.date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                        .font(.system(size: cell * 0.9, weight: .semibold, design: .rounded))
                        .minimumScaleFactor(0.3)
                        .lineLimit(1)
                        .foregroundStyle(DeckStyle.text)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
            } else if state?.weather != nil {
                card.fill(LinearGradient(colors: [Color(red: 0.22, green: 0.45, blue: 0.78),
                                                  Color(red: 0.38, green: 0.6, blue: 0.86)],
                                         startPoint: .top, endPoint: .bottom))
            } else if let bars = state?.bars {
                // `mac.topApps`: short bars like Screen Time's list (protocol.md 7.6).
                card.fill(DeckStyle.surface).overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: cell * 0.06) {
                        ForEach(Array(bars.prefix(3).enumerated()), id: \.offset) { _, bar in
                            Capsule().fill(Color.blue)
                                .frame(width: cell * (0.12 + 0.6 * CGFloat(min(max(bar.value, 0), 1))),
                                       height: max(1.5, cell * 0.05))
                        }
                    }
                    .padding(cell * 0.14)
                }
            } else if state?.subtitle != nil || state?.calendar != nil {
                card.fill(DeckStyle.surface).overlay(alignment: .bottom) {
                    if state?.series != nil {
                        Capsule().fill(state?.tint?.color ?? DeckStyle.warn).frame(height: max(1.5, cell * 0.04))
                            .padding(.horizontal, cell * 0.12).padding(.bottom, cell * 0.12)
                    }
                }
            } else if let icon = state?.iconHash.flatMap({ icons[$0] }) {
                Image(uiImage: icon).resizable().scaledToFit().padding(cell * 0.18)
            } else {
                Circle().fill(DeckStyle.well).padding(cell * 0.18)
            }
        }
    }
}
