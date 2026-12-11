import AppKit
import DeckCore
import SwiftUI
import UniformTypeIdentifiers

/// The page editor in Settings → Pages (config.md "Page Editor"): pages on the left, the page in
/// one of four layouts in the middle, the selected key on the right. Every change goes through
/// `HostController.editPages`, which validates it, saves `config.json` and sends the new layout
/// to connected devices. Keys' actions stay on the Mac (K2); scripts and Claude replies are not
/// written here (K4, security.md 5.16).
struct PageEditorView: View {
    @ObservedObject var controller: HostController
    @State private var pageID: String?
    @State private var layout = EditorLayout.padLandscape
    @State private var selected: String?
    @State private var showRules = false
    @State private var titleText = ""

    private var config: HostConfig? { controller.editorConfig }
    private var page: PageConfig? {
        guard let config else { return nil }
        return config.pages.first { $0.pageID == pageID } ?? config.pages.first
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 190)
            Divider()
            center.frame(maxWidth: .infinity)
            Divider()
            ScrollView { inspector.padding(14) }.frame(width: 280)
        }
        .onAppear {
            controller.pageEditError = nil
            controller.updateAutoPages()
            if pageID == nil { pageID = config?.pages.first?.pageID }
            titleText = page?.title ?? ""
        }
        .onChange(of: pageID) { _, _ in
            selected = nil
            titleText = page?.title ?? ""
        }
        .onChange(of: controller.editorConfig) { _, _ in
            // The page or key may be gone (Reload, Undo).
            if page?.pageID != pageID { pageID = page?.pageID }
            if let id = selected, control(id) == nil { selected = nil }
            titleText = page?.title ?? ""
        }
        .sheet(isPresented: $showRules) {
            VStack(spacing: 0) {
                Form { AutoPagesSections(controller: controller) }.formStyle(.grouped)
                HStack {
                    Spacer()
                    Button("Done") { showRules = false }.keyboardShortcut(.defaultAction)
                }
                .padding(12)
            }
            .frame(width: 480, height: 560)
        }
    }

    private func control(_ id: String) -> ControlConfig? {
        page?.controls.first { $0.controlID == id }
    }

    // MARK: Pages

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Pages").font(.headline).padding(.horizontal, 10).padding(.top, 10)
            List(selection: $pageID) {
                ForEach(Array((config?.pages ?? []).enumerated()), id: \.element.pageID) { i, p in
                    HStack {
                        Text("\(i + 1)").foregroundStyle(.secondary).monospacedDigit().frame(width: 16)
                        Text(p.title).lineLimit(1)
                        Spacer()
                        if p.dynamic != nil { Text("Automatic").font(.caption).foregroundStyle(.secondary) }
                    }
                    .tag(p.pageID)
                }
            }
            .listStyle(.sidebar)
            HStack(spacing: 4) {
                Button { addPage() } label: { Image(systemName: "plus") }
                    .help("Add a page")
                Button { if let id = page?.pageID { controller.editPages(.removePage(pageID: id)) } } label: {
                    Image(systemName: "minus")
                }
                .help("Remove this page")
                .disabled((config?.pages.count ?? 0) < 2)
                Spacer()
                Button { movePage(by: -1) } label: { Image(systemName: "chevron.up") }
                    .help("Move up").disabled(pageIndex == 0)
                Button { movePage(by: 1) } label: { Image(systemName: "chevron.down") }
                    .help("Move down").disabled(pageIndex == (config?.pages.count ?? 1) - 1)
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 10)
            Text("Every device opens the first page first.")
                .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 10)
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Text("Automatic Pages").font(.subheadline.weight(.semibold))
                Text(rulesSummary).font(.caption).foregroundStyle(.secondary)
                Button("Edit Rules…") { showRules = true }.controlSize(.small)
            }
            .padding(10)
        }
    }

    private var pageIndex: Int? { config?.pages.firstIndex { $0.pageID == page?.pageID } }

    private var rulesSummary: String {
        let n = controller.autoPageRules.count
        let rules = n == 0 ? "No rules" : "\(n) rule\(n == 1 ? "" : "s")"
        let idle = controller.idleHomeMinutes == 0 ? "no return to the first page"
            : "first page after \(controller.idleHomeMinutes) min untouched"
        return "\(rules), \(idle)"
    }

    private func addPage() {
        let before = Set(config?.pages.map(\.pageID) ?? [])
        controller.editPages(.addPage(title: "New Page"))
        if let new = config?.pages.first(where: { !before.contains($0.pageID) }) { pageID = new.pageID }
    }

    private func movePage(by delta: Int) {
        guard let id = page?.pageID, let i = pageIndex else { return }
        controller.editPages(.movePage(pageID: id, to: i + delta))
    }

    // MARK: Canvas

    private var center: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                TextField("Title", text: $titleText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
                    .onSubmit { renamePage() }
                    .disabled(page == nil)
                Spacer()
                Picker("Layout", selection: $layout) {
                    ForEach(EditorLayout.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            if let page {
                if page.dynamic != nil {
                    Spacer()
                    Text("deckOS fills this page from the Mac (open apps or audio). It cannot be edited.")
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    Spacer()
                } else {
                    layoutStatus(page)
                    canvas(page)
                    hiddenTray(page)
                }
            }
            statusLine
        }
        .padding(14)
    }

    private func renamePage() {
        guard let page, titleText != page.title else { return }
        controller.editPages(.renamePage(pageID: page.pageID, title: titleText))
    }

    @ViewBuilder private func layoutStatus(_ page: PageConfig) -> some View {
        if let variant = layout.variant {
            HStack {
                if page.layouts[variant] == nil {
                    Text(layout.automaticNote).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Customize") { controller.editPages(.customize(pageID: page.pageID, variant: variant)) }
                        .controlSize(.small)
                } else {
                    Text("Customized for \(layout.title). Keys you add on the iPad layout go to the first free place.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Reset to Automatic") {
                        controller.editPages(.resetLayout(pageID: page.pageID, variant: variant))
                    }
                    .controlSize(.small)
                }
            }
        } else {
            Text("iPad landscape is the base layout. Other layouts follow it until you customize them.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    /// Each control's place in the chosen layout; an automatic variant shows what customizing
    /// it would start from. Hidden controls are left out.
    private func places(_ page: PageConfig) -> [String: GridSlot] {
        guard let variant = layout.variant else {
            return Dictionary(page.controls.map { ($0.controlID, $0.slot) }, uniquingKeysWith: { a, _ in a })
        }
        var preview = page
        if preview.layouts[variant] == nil { preview.layouts[variant] = [:] }
        var result: [String: GridSlot] = [:]
        for (id, slot) in preview.resolvedLayout(variant) ?? [:] {
            if case .at(let s) = slot { result[id] = s }
        }
        return result
    }

    private func canvas(_ page: PageConfig) -> some View {
        let grid = layout.grid
        let slots = places(page)
        // A smart stack is drawn once, by its first member.
        var seenStacks = Set<String>()
        let drawn = page.controls.filter { c in
            guard slots[c.controlID] != nil else { return false }
            guard let s = c.stack else { return true }
            return seenStacks.insert(s).inserted
        }
        let taken = Set(slots.values.flatMap(\.cellKeys))
        return GeometryReader { geo in
            let gap: CGFloat = 8
            let frameInset: CGFloat = layout.isPhone ? 18 : 16
            let availW = geo.size.width - frameInset * 2, availH = geo.size.height - frameInset * 2
            let cell = max(20, min((availW - gap * CGFloat(grid.columns - 1)) / CGFloat(grid.columns),
                                   (availH - gap * CGFloat(grid.rows - 1)) / CGFloat(grid.rows)))
            let w = cell * CGFloat(grid.columns) + gap * CGFloat(grid.columns - 1)
            let h = cell * CGFloat(grid.rows) + gap * CGFloat(grid.rows - 1)
            ZStack(alignment: .topLeading) {
                ForEach(0 ..< grid.rows * grid.columns, id: \.self) { i in
                    let c = i % grid.columns, r = i / grid.columns
                    EmptyCell(showsAdd: !taken.contains(GridCellKey(col: c, row: r)) && layout.variant == nil) {
                        let before = Set(page.controls.map(\.controlID))
                        controller.editPages(.addKey(pageID: page.pageID, at: GridSlot(col: c, row: r),
                                                     title: "New Key", action: nil))
                        selected = self.page?.controls.first { !before.contains($0.controlID) }?.controlID
                    }
                    .frame(width: cell, height: cell)
                    .offset(x: CGFloat(c) * (cell + gap), y: CGFloat(r) * (cell + gap))
                    .dropDestination(for: String.self) { ids, _ in
                        guard let id = ids.first else { return false }
                        move(id, to: c, r, page: page, slots: slots)
                        return true
                    }
                }
                ForEach(drawn, id: \.controlID) { c in
                    let s = slots[c.controlID]!
                    KeyTile(control: c, selected: selected == c.controlID, compactTitle: layout.isPhone)
                        .frame(width: span(s.colSpan, cell, gap), height: span(s.rowSpan, cell, gap))
                        .offset(x: CGFloat(s.col) * (cell + gap), y: CGFloat(s.row) * (cell + gap))
                        .onTapGesture { selected = c.controlID }
                        .draggable(c.controlID)
                        .dropDestination(for: String.self) { ids, _ in
                            guard let id = ids.first, id != c.controlID else { return false }
                            move(id, to: s.col, s.row, page: page, slots: slots)
                            return true
                        }
                }
            }
            .frame(width: w, height: h, alignment: .topLeading)
            .padding(frameInset)
            .background(RoundedRectangle(cornerRadius: layout.isPhone ? 34 : 22, style: .continuous)
                .fill(Color.black.opacity(0.85)))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minHeight: 260)
        .opacity(layout.variant != nil && page.layouts[layout.variant!] == nil ? 0.75 : 1)
    }

    private func span(_ n: Int, _ cell: CGFloat, _ gap: CGFloat) -> CGFloat {
        CGFloat(n) * cell + CGFloat(max(n - 1, 0)) * gap
    }

    /// Drops keep the control's size in this layout, cut to fit.
    private func move(_ id: String, to col: Int, _ row: Int, page: PageConfig, slots: [String: GridSlot]) {
        guard let c = page.controls.first(where: { $0.controlID == id }) else { return }
        let size = slots[id] ?? c.slot
        let grid = layout.grid
        let w = min(size.colSpan, grid.columns), h = min(size.rowSpan, grid.rows)
        let target = GridSlot(col: min(col, grid.columns - w), row: min(row, grid.rows - h), colSpan: w, rowSpan: h)
        controller.editPages(.moveControl(controlID: id, variant: layout.variant, to: target))
        selected = id
    }

    @ViewBuilder private func hiddenTray(_ page: PageConfig) -> some View {
        // Resolved: a key that no longer fits is hidden without an entry of its own.
        if let variant = layout.variant, let given = page.resolvedLayout(variant) {
            let hidden = page.controls.filter { given[$0.controlID] == .hidden }
            if !hidden.isEmpty {
                HStack(spacing: 8) {
                    Text("Hidden on \(layout.title):").font(.caption).foregroundStyle(.secondary)
                    ForEach(hidden, id: \.controlID) { c in
                        Text(c.title ?? c.controlID)
                            .font(.caption)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Capsule().fill(.quaternary))
                            .draggable(c.controlID)
                            .onTapGesture { selected = c.controlID }
                    }
                    Text("Drag one onto the grid to show it.").font(.caption).foregroundStyle(.tertiary)
                }
            }
        }
    }

    private var statusLine: some View {
        HStack(spacing: 8) {
            if let error = controller.pageEditError {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(error).foregroundStyle(.secondary)
            } else {
                Text("Changes are saved to config.json and sent to connected devices at once.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Undo") { controller.undoPageEdit() }.disabled(!controller.canUndoPageEdit)
            Button("Open config.json") { controller.editConfig() }
        }
        .font(.caption)
        .controlSize(.small)
    }

    // MARK: Inspector

    @ViewBuilder private var inspector: some View {
        if let id = selected, let c = control(id), let page {
            KeyInspector(controller: controller, control: c, page: page, config: config,
                         layout: layout, onDelete: { selected = nil })
                .id(c.controlID)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("No key selected").font(.headline)
                Text("Click a key to change it, click + on an empty place to add one, and drag keys to "
                     + "move them. Choose a layout above to arrange the iPad in portrait or the iPhone.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

/// The four layouts the editor shows (config.md "Layouts").
enum EditorLayout: Hashable, CaseIterable {
    case padLandscape, padPortrait, phonePortrait, phoneLandscape

    var variant: LayoutVariant? {
        switch self {
        case .padLandscape: return nil
        case .padPortrait: return .padPortrait
        case .phonePortrait: return .phonePortrait
        case .phoneLandscape: return .phoneLandscape
        }
    }

    var grid: DeckCore.Grid { variant?.grid ?? HostStore.grid }
    var isPhone: Bool { self == .phonePortrait || self == .phoneLandscape }

    var title: String {
        switch self {
        case .padLandscape: return "iPad Landscape"
        case .padPortrait: return "iPad Portrait"
        case .phonePortrait: return "iPhone Portrait"
        case .phoneLandscape: return "iPhone Landscape"
        }
    }

    var automaticNote: String {
        switch self {
        case .phonePortrait:
            return "Automatic: the iPhone shows a scrolling column in iPad order. Drag a key to make your own."
        default:
            return "Automatic: follows the iPad layout. Drag a key to make your own."
        }
    }
}

struct GridCellKey: Hashable {
    let col: Int
    let row: Int
}

extension GridSlot {
    var cellKeys: [GridCellKey] {
        (row ..< row + max(rowSpan, 0)).flatMap { r in (col ..< col + max(colSpan, 0)).map { GridCellKey(col: $0, row: r) } }
    }
}

private struct EmptyCell: View {
    let showsAdd: Bool
    let add: () -> Void
    @State private var hovering = false

    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Color.white.opacity(hovering ? 0.35 : 0.15), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            .overlay {
                if showsAdd {
                    Button(action: add) {
                        Image(systemName: "plus").font(.title3).foregroundStyle(.white.opacity(0.5))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Add a key here")
                }
            }
            .onHover { hovering = $0 }
    }
}

/// A key as the editor draws it: an icon for its action and its title.
struct KeyTile: View {
    let control: ControlConfig
    let selected: Bool
    var compactTitle = false

    var body: some View {
        VStack(spacing: 4) {
            ActionIcon(control: control)
                .frame(width: 34, height: 34)
            Text(control.title ?? (control.show != nil ? control.show!.rawValue : "Untitled"))
                .font(compactTitle ? .caption2 : .caption)
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
                .padding(.horizontal, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.white.opacity(selected ? 0.22 : 0.1)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2.5))
        .opacity(control.enabled ? 1 : 0.5)
        .contentShape(Rectangle())
        .accessibilityLabel(control.title ?? control.controlID)
    }
}

/// The app's own icon for Open App, a symbol for the rest.
struct ActionIcon: View {
    let control: ControlConfig

    var body: some View {
        if case .openApp(let id, _)? = control.action,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().interpolation(.high)
        } else {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint))
        }
    }

    private var symbol: String {
        if control.show != nil { return "chart.bar.fill" }
        if control.kind != .key { return "slider.vertical.3" }
        switch control.action {
        case nil: return "square.dashed"
        case .keyboardShortcut?: return "command"
        case .appleShortcut?: return "square.on.square"
        case .openURL?: return "link"
        case .mediaKey?: return "playpause.fill"
        case .page?: return "chevron.right.2"
        case .system?: return "power"
        case .mixrOutputMute?, .mixrOutputVolume?, .systemVolume?, .systemMute?: return "speaker.wave.2.fill"
        case .mixrInputMute?, .mixrInputTalk?: return "mic.fill"
        case .openApp?: return "app.dashed"
        default: return "gearshape.fill"
        }
    }

    private var tint: Color {
        switch control.action {
        case nil: return .gray.opacity(0.5)
        case .keyboardShortcut?: return .gray
        case .appleShortcut?: return .pink
        case .openURL?: return .blue
        case .mediaKey?, .mixrOutputMute?, .mixrOutputVolume?, .mixrInputMute?, .mixrInputTalk?: return .green
        case .page?: return .indigo
        case .system?: return .red
        default: return .purple
        }
    }
}
