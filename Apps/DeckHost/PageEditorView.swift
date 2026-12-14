import AppKit
import DeckCore
import SwiftUI

/// The page editor in Settings → Pages (config.md "Page Editor"): pages on the left, the page in
/// one of four layouts in the middle, the selected key on the right. Every change goes through
/// `HostController.editPages`, which validates it, saves `config.json` and sends the new layout
/// to connected devices. Keys' actions stay on the Mac (K2); scripts and Claude replies are not
/// written here (K4, security.md 5.16).
struct PageEditorView: View {
    let controller: HostController
    @State private var pageID: String?
    @State private var layout = EditorLayout.padLandscape
    @State private var selected: String?
    @State private var showRules = false
    @State private var askFLStudio = false
    @State private var askAbleton = false
    @State private var askLogic = false
    /// The app whose script was just installed: the title of the result.
    @State private var scriptApp = "FL Studio"
    /// What installing the FL Studio script did, shown once.
    @State private var flStudioResult: String?
    @State private var titleText = ""
    /// The page `titleText` was loaded from, so a switch never renames another page with it.
    @State private var titlePageID: String?
    /// A key being moved or resized with the mouse, and how far.
    @State private var gesture: TileGesture?

    private var config: HostConfig? { controller.editorConfig }
    private var page: PageConfig? {
        guard let config else { return nil }
        return config.pages.first { $0.pageID == pageID } ?? config.pages.first
    }

    var body: some View {
        // The three panes always fit: the sidebar and inspector keep their width and the canvas
        // takes the rest, down to `PageEditorView.minCenterWidth` (the window's minimum size).
        HStack(spacing: 0) {
            sidebar.frame(width: Self.sidebarWidth)
            Divider()
            center.frame(minWidth: Self.minCenterWidth, maxWidth: .infinity)
            Divider()
            ScrollView { inspector.padding(14) }.frame(width: Self.inspectorWidth)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            controller.pageEditError = nil
            controller.updateAutoPages()
            if pageID == nil { pageID = config?.pages.first?.pageID }
            loadTitle()
        }
        .onChange(of: pageID) { old, _ in
            if let old { renamePage(old) }
            selected = nil
            loadTitle()
        }
        .onChange(of: controller.editorConfig) { _, _ in
            // The page or key may be gone (Reload, Undo).
            if page?.pageID != pageID { pageID = page?.pageID }
            if let id = selected, control(id) == nil { selected = nil }
            gesture = nil  // a drag cut short by a reload leaves nothing behind
            loadTitle()
        }
        .alert("Add FL Studio Mixer?", isPresented: $askFLStudio) {
            Button("Add Page and Install Script") { addTemplate(.flStudioMixer, installScript: true) }
            Button("Add Page Only") { addTemplate(.flStudioMixer, installScript: false) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Adds a mixer page with Master and tracks 1-32. The iPad shows it in the App tab while "
                + "FL Studio is in front. The script goes to "
                + "FL Studio's Settings/Hardware folder; in FL Studio, choose \u{201C}deckOS\u{201D} in MIDI Settings (F10).")
        }
        .alert("Add Ableton Live Mixer?", isPresented: $askAbleton) {
            Button("Add Page and Install Script") { addTemplate(.abletonMixer, installScript: true) }
            Button("Add Page Only") { addTemplate(.abletonMixer, installScript: false) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Adds a mixer page with Master and up to 64 tracks. The iPad shows it in the App tab while "
                + "Ableton Live is in front. The script goes to Live's User Library (Remote Scripts); in Live, "
                + "choose \u{201C}deckOS\u{201D} as a Control Surface in Settings \u{2192} Link, Tempo & MIDI.")
        }
        .alert("Add Logic Pro Mixer?", isPresented: $askLogic) {
            Button("Add Page") { addTemplate(.logicMixer, installScript: false) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Adds a mixer page with Stereo Out and eight channel strips at a time. The iPad shows it in the "
                + "App tab while Logic Pro is in front. deckOS is a Mackie Control to Logic: in Logic, choose "
                + "Control Surfaces \u{2192} Setup, then New \u{2192} Install \u{2192} Mackie Control, with "
                + "\u{201C}deckOS Logic\u{201D} as its input and output (Logic may find it by itself).")
        }
        .alert(scriptApp, isPresented: Binding(get: { flStudioResult != nil },
                                                 set: { if !$0 { flStudioResult = nil } })) {
            Button("OK") { flStudioResult = nil }
        } message: {
            Text(flStudioResult ?? "")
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

    static let sidebarWidth: CGFloat = 210
    static let inspectorWidth: CGFloat = 290
    static let minCenterWidth: CGFloat = 540
    /// The Pages tab's smallest size: every pane in full.
    static let minWidth = sidebarWidth + minCenterWidth + inspectorWidth + 2
    static let minHeight: CGFloat = 620

    private func control(_ id: String) -> ControlConfig? {
        page?.controls.first { $0.controlID == id }
    }

    // MARK: Pages

    /// A borderless button is only as tall as its symbol: "minus" was 4 pt high, so clicks missed
    /// it. A fixed frame with a full hit shape makes every sidebar button easy to press.
    private static func toolbarIcon(_ name: String) -> some View {
        Image(systemName: name)
            .frame(width: 24, height: 22)
            .contentShape(Rectangle())
    }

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
                Button { addPage() } label: { Self.toolbarIcon("plus") }
                    .help("Add a page")
                    .accessibilityLabel("Add Page")
                Menu {
                    Button("Codex") { addTemplate(.codex, installScript: false) }
                        .disabled(config?.hasCodexPage == true)
                    Button("Antigravity") { addTemplate(.antigravity, installScript: false) }
                        .disabled(config?.hasAntigravityPage == true)
                    Divider()
                    Button("FL Studio Mixer…") { askFLStudio = true }
                        .disabled(config?.hasFLStudioPage == true)
                    Button("Ableton Live Mixer…") { askAbleton = true }
                        .disabled(config?.hasAbletonPage == true)
                    Button("Logic Pro Mixer…") { askLogic = true }
                    Button(FinalCut.appName) { addTemplate(.finalCut, installScript: false) }
                        .disabled(config?.hasLogicPage == true)
                    // Zoom, Teams and Meet: shown in the App tab during a call (security.md 5.20).
                    Button("Meeting Keys") { addTemplate(.meeting, installScript: false) }
                        .disabled(config?.hasMeetingPage == true)
                } label: { Self.toolbarIcon("square.grid.2x2") }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Add a ready-made page")
                    .accessibilityLabel("Add Ready-Made Page")
                Button { if let id = page?.pageID { controller.editPages(.removePage(pageID: id)) } } label: {
                    Self.toolbarIcon("minus")
                }
                .help("Remove this page")
                .accessibilityLabel("Remove Page")
                .disabled((config?.pages.count ?? 0) < 2)
                Spacer()
                Button { movePage(by: -1) } label: { Self.toolbarIcon("chevron.up") }
                    .help("Move up").accessibilityLabel("Move Page Up").disabled(pageIndex == 0)
                Button { movePage(by: 1) } label: { Self.toolbarIcon("chevron.down") }
                    .help("Move down").accessibilityLabel("Move Page Down").disabled(pageIndex == (config?.pages.count ?? 1) - 1)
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

    private func addTemplate(_ template: PageTemplate, installScript: Bool) {
        let before = Set(config?.pages.map(\.pageID) ?? [])
        controller.editPages(.addTemplate(template))
        // Refused (the status line says why): no script for pages that are not there.
        guard controller.pageEditError == nil else { return }
        if let new = config?.pages.first(where: { !before.contains($0.pageID) }) { pageID = new.pageID }
        guard installScript else { return }
        scriptApp = template == .abletonMixer ? AbletonLive.appName : "FL Studio"
        if template == .abletonMixer {
            controller.installAbletonScript()
            flStudioResult = controller.abletonNote
        } else {
            controller.installFLStudioScript()
            flStudioResult = controller.flStudioNote
        }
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
                    .frame(minWidth: 120, maxWidth: 240)
                    .onSubmit { if let id = page?.pageID { renamePage(id) } }
                    .disabled(page == nil)
                Spacer(minLength: 8)
                // Two small pickers instead of one four-way one, so the header fits narrow windows.
                Picker("Device", selection: Binding(
                    get: { layout.isPhone }, set: { layout = EditorLayout($0, portrait: layout.isPortrait) })) {
                    Text("iPad").tag(false)
                    Text("iPhone").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .help("Which device's layout to edit")
                Picker("Orientation", selection: Binding(
                    get: { layout.isPortrait }, set: { layout = EditorLayout(layout.isPhone, portrait: $0) })) {
                    Label("Landscape", systemImage: "rectangle").tag(false)
                    Label("Portrait", systemImage: "rectangle.portrait").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .help("Which orientation to edit")
            }
            if let page {
                if page.dynamic != nil {
                    Spacer()
                    Text("deckOS fills this page from the Mac (apps, audio or a mixer). It cannot be edited.")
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

    private func loadTitle() {
        titleText = page?.title ?? ""
        titlePageID = page?.pageID
    }

    private func renamePage(_ id: String) {
        guard titlePageID == id, let page = config?.pages.first(where: { $0.pageID == id }),
              titleText != page.title else { return }
        controller.editPages(.renamePage(pageID: id, title: titleText))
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
                    Text("Customized for \(layout.title). New keys also take the first free place on the iPad.")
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
            let screen = layout.screenSize(in: geo.size)
            let availW = screen.width - frameInset * 2, availH = screen.height - frameInset * 2
            let cell = max(20, min((availW - gap * CGFloat(grid.columns - 1)) / CGFloat(grid.columns),
                                   (availH - gap * CGFloat(grid.rows - 1)) / CGFloat(grid.rows)))
            let w = cell * CGFloat(grid.columns) + gap * CGFloat(grid.columns - 1)
            let h = cell * CGFloat(grid.rows) + gap * CGFloat(grid.rows - 1)
            ZStack(alignment: .topLeading) {
                ForEach(0 ..< grid.rows * grid.columns, id: \.self) { i in
                    let c = i % grid.columns, r = i / grid.columns
                    EmptyCell(showsAdd: !taken.contains(GridCellKey(col: c, row: r)), col: c, row: r) {
                        addKey(at: GridSlot(col: c, row: r), page: page)
                    }
                    .frame(width: cell, height: cell)
                    .offset(x: CGFloat(c) * (cell + gap), y: CGFloat(r) * (cell + gap))
                    .dropDestination(for: String.self) { ids, _ in
                        guard let id = ids.first else { return false }
                        move(id, to: c, r, page: page, slots: slots)
                        return true
                    }
                }
                if let g = gesture, let s = slots[g.id] {
                    // Where the key lands when the mouse is let go.
                    let t = target(g, from: s, cell: cell, gap: gap)
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                        .frame(width: span(t.colSpan, cell, gap), height: span(t.rowSpan, cell, gap))
                        .offset(x: CGFloat(t.col) * (cell + gap), y: CGFloat(t.row) * (cell + gap))
                        .allowsHitTesting(false)
                }
                ForEach(drawn, id: \.controlID) { c in
                    tile(c, at: slots[c.controlID]!, cell: cell, gap: gap, page: page, slots: slots)
                }
            }
            .frame(width: w, height: h, alignment: .topLeading)
            .frame(width: max(availW, w), height: max(availH, h))
            .padding(frameInset)
            .background(RoundedRectangle(cornerRadius: layout.isPhone ? 34 : 22, style: .continuous)
                .fill(Color.black.opacity(0.85)))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minHeight: 260)
        .opacity(layout.variant != nil && page.layouts[layout.variant!] == nil ? 0.75 : 1)
    }

    /// Adds a key at `slot` of the shown layout. On iPad portrait or an iPhone layout the key
    /// also needs a place on the iPad layout, the base every key has (config.md "Layouts"): it
    /// takes the first free one there.
    private func addKey(at slot: GridSlot, page: PageConfig) {
        let before = Set(page.controls.map(\.controlID))
        if let variant = layout.variant {
            let base = HostStore.grid
            let used = Set(page.controls.flatMap(\.slot.cellKeys))
            let cells = (0 ..< base.rows).flatMap { r in (0 ..< base.columns).map { GridSlot(col: $0, row: r) } }
            let free = cells.first { !used.contains(GridCellKey(col: $0.col, row: $0.row)) }
            guard let free else {
                controller.pageEditError = "The iPad layout is full. Free a place there to add a key."
                return
            }
            controller.addKey(pageID: page.pageID, variant: variant, at: slot, baseSlot: free)
        } else {
            controller.editPages(.addKey(pageID: page.pageID, at: slot, title: "New Key", action: nil))
        }
        if controller.pageEditError == nil {
            selected = self.page?.controls.first { !before.contains($0.controlID) }?.controlID
        }
    }

    /// The cell size tiles are drawn for; smaller cells shrink the whole tile.
    private static let fullCell: CGFloat = 80

    /// A key on the canvas. Drag it to move it; drag the handle at its corner to resize it.
    /// Mouse gestures, not drag and drop: with a tap gesture on the same view, `.draggable` did not
    /// start on macOS. Global coordinates, because the resize handle moves with the mouse.
    private func tile(_ c: ControlConfig, at s: GridSlot, cell: CGFloat, gap: CGFloat,
                      page: PageConfig, slots: [String: GridSlot]) -> some View {
        let id = c.controlID
        let g = gesture?.id == id ? gesture : nil
        let moving = g.map { $0.kind == .move ? $0.translation : .zero } ?? .zero
        var width = span(s.colSpan, cell, gap), height = span(s.rowSpan, cell, gap)
        if let g, g.kind == .resize {
            // Follows the mouse, kept inside the grid.
            let grid = layout.grid
            width = min(max(cell, width + g.translation.width), span(grid.columns - s.col, cell, gap))
            height = min(max(cell, height + g.translation.height), span(grid.rows - s.row, cell, gap))
        }
        // Small cells (an iPhone drawn at its real size next to the iPad) draw the tile as on a
        // full-size cell and shrink it, so icons and widget samples stay inside their cells.
        let scale = min(1, cell / Self.fullCell)
        return KeyTile(control: c, selected: selected == id, compactTitle: layout.isPhone)
            .frame(width: width / scale, height: height / scale)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: width, height: height, alignment: .topLeading)
            .contentShape(Rectangle())
            .overlay(alignment: .bottomTrailing) {
                if selected == id {
                    ResizeHandle()
                        .highPriorityGesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { gesture = TileGesture(id: id, kind: .resize, translation: $0.translation) }
                            .onEnded { v in
                                finish(TileGesture(id: id, kind: .resize, translation: v.translation),
                                       from: s, cell: cell, gap: gap)
                            })
                }
            }
            .offset(x: CGFloat(s.col) * (cell + gap) + moving.width,
                    y: CGFloat(s.row) * (cell + gap) + moving.height)
            .zIndex(g == nil ? 0 : 1)
            .shadow(color: .black.opacity(g?.kind == .move ? 0.5 : 0), radius: g?.kind == .move ? 10 : 0)
            .onTapGesture { selected = id }
            .accessibilityAddTraits(selected == id ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { selected = id }
            .accessibilityAction(named: "Move Left") { nudge(id, s, -1, 0, page, slots) }
            .accessibilityAction(named: "Move Right") { nudge(id, s, 1, 0, page, slots) }
            .accessibilityAction(named: "Move Up") { nudge(id, s, 0, -1, page, slots) }
            .accessibilityAction(named: "Move Down") { nudge(id, s, 0, 1, page, slots) }
            .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .global)
                .onChanged {
                    selected = id
                    gesture = TileGesture(id: id, kind: .move, translation: $0.translation)
                }
                .onEnded { v in
                    finish(TileGesture(id: id, kind: .move, translation: v.translation),
                           from: s, cell: cell, gap: gap)
                })
            .dropDestination(for: String.self) { ids, _ in
                guard let dropped = ids.first, dropped != id else { return false }
                move(dropped, to: s.col, s.row, page: page, slots: slots)
                return true
            }
    }

    /// The cells a move or resize ends on, snapped to the grid and kept inside it.
    private func target(_ g: TileGesture, from s: GridSlot, cell: CGFloat, gap: CGFloat) -> GridSlot {
        let grid = layout.grid
        let step = cell + gap
        switch g.kind {
        case .move:
            let w = min(s.colSpan, grid.columns), h = min(s.rowSpan, grid.rows)
            let col = Int((CGFloat(s.col) + g.translation.width / step).rounded())
            let row = Int((CGFloat(s.row) + g.translation.height / step).rounded())
            return GridSlot(col: min(max(col, 0), grid.columns - w), row: min(max(row, 0), grid.rows - h),
                            colSpan: w, rowSpan: h)
        case .resize:
            let w = Int((CGFloat(s.colSpan) + g.translation.width / step).rounded())
            let h = Int((CGFloat(s.rowSpan) + g.translation.height / step).rounded())
            return GridSlot(col: s.col, row: s.row, colSpan: min(max(w, 1), grid.columns - s.col),
                            rowSpan: min(max(h, 1), grid.rows - s.row))
        }
    }

    private func finish(_ g: TileGesture, from s: GridSlot, cell: CGFloat, gap: CGFloat) {
        gesture = nil
        let t = target(g, from: s, cell: cell, gap: gap)
        guard t != s else { return }
        controller.editPages(.moveControl(controlID: g.id, variant: layout.variant, to: t))
        selected = g.id
    }

    private func span(_ n: Int, _ cell: CGFloat, _ gap: CGFloat) -> CGFloat {
        CGFloat(n) * cell + CGFloat(max(n - 1, 0)) * gap
    }

    /// One cell over, for VoiceOver's Move actions; `move` keeps it inside the grid.
    private func nudge(_ id: String, _ s: GridSlot, _ dc: Int, _ dr: Int, _ page: PageConfig,
                       _ slots: [String: GridSlot]) {
        guard s.col + dc >= 0, s.row + dr >= 0 else { return }
        move(id, to: s.col + dc, s.row + dr, page: page, slots: slots)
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
                ScrollView(.horizontal) { HStack(spacing: 8) {
                    Text("Hidden on \(layout.title):").font(.caption).foregroundStyle(.secondary)
                    ForEach(hidden, id: \.controlID) { c in
                        Text(c.displayTitle)
                            .font(.caption)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Capsule().fill(.quaternary))
                            .draggable(c.controlID)
                            // Simultaneous, so the tap does not keep the drag from starting.
                            .simultaneousGesture(TapGesture().onEnded { selected = c.controlID })
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { selected = c.controlID }
                    }
                    Text("Drag one onto the grid to show it.").font(.caption).foregroundStyle(.tertiary)
                } }
                .scrollIndicators(.hidden)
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
enum EditorLayout: Hashable {
    case padLandscape, padPortrait, phonePortrait, phoneLandscape

    var variant: LayoutVariant? {
        switch self {
        case .padLandscape: return nil
        case .padPortrait: return .padPortrait
        case .phonePortrait: return .phonePortrait
        case .phoneLandscape: return .phoneLandscape
        }
    }

    init(_ phone: Bool, portrait: Bool) {
        switch (phone, portrait) {
        case (false, false): self = .padLandscape
        case (false, true): self = .padPortrait
        case (true, true): self = .phonePortrait
        case (true, false): self = .phoneLandscape
        }
    }

    var grid: DeckCore.Grid { variant?.grid ?? HostStore.grid }

    /// The device's screen, width over height (11-inch iPad, 6.1-inch iPhone, in points).
    var aspect: CGFloat {
        switch self {
        case .padLandscape: return 1194 / 834
        case .padPortrait: return 834 / 1194
        case .phonePortrait: return 393 / 852
        case .phoneLandscape: return 852 / 393
        }
    }

    /// The screen drawn in `space`: an iPad fills it in its shape, and an iPhone is 0.8 times
    /// the iPad of the same orientation, in its own shape.
    func screenSize(in space: CGSize) -> CGSize {
        func fitted(_ aspect: CGFloat) -> CGSize {
            let h = min(space.height, space.width / aspect)
            return CGSize(width: h * aspect, height: h)
        }
        guard isPhone else { return fitted(aspect) }
        let pad = fitted(self == .phonePortrait ? EditorLayout.padPortrait.aspect : EditorLayout.padLandscape.aspect)
        let long = max(pad.width, pad.height) * 0.8
        let size = aspect >= 1 ? CGSize(width: long, height: long / aspect) : CGSize(width: long * aspect, height: long)
        let fit = min(1, space.width / size.width, space.height / size.height)
        return CGSize(width: size.width * fit, height: size.height * fit)
    }
    var isPhone: Bool { self == .phonePortrait || self == .phoneLandscape }
    var isPortrait: Bool { self == .padPortrait || self == .phonePortrait }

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

struct TileGesture {
    enum Kind { case move, resize }
    let id: String
    let kind: Kind
    let translation: CGSize
}

/// The corner handle that resizes the selected key.
private struct ResizeHandle: View {
    var body: some View {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 20, height: 20)
            .background(Circle().fill(Color.accentColor))
            .padding(4)
            .contentShape(Rectangle())
            .help("Drag to resize")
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
    let col: Int, row: Int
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
                    .accessibilityLabel("Add Key, Column \(col + 1), Row \(row + 1)")
                }
            }
            .onHover { hovering = $0 }
    }
}

extension ControlConfig {
    /// The name the editor shows: the title, else a Dashboard tile's own name, never a raw id.
    var displayTitle: String {
        if let title, !title.isEmpty { return title }
        if show == .push, let push, !push.isEmpty { return push }
        if let show { return show.defaultTitle }
        switch kind {
        case .key: return "Untitled"
        case .fader: return "Fader"
        case .rotary: return "Knob"
        }
    }
}

/// A key as the editor draws it: an icon for its action and its title. A Dashboard tile is drawn
/// as a sketch of the tile the device shows (`WidgetPreview`), not as a key.
struct KeyTile: View {
    let control: ControlConfig
    let selected: Bool
    var compactTitle = false

    var body: some View {
        Group {
            if let source = control.show {
                WidgetPreview(source: source, title: control.displayTitle, compact: compactTitle)
            } else {
                VStack(spacing: 4) {
                    ActionIcon(control: control)
                        .frame(width: 34, height: 34)
                    Text(control.displayTitle)
                        .font(compactTitle ? .caption2 : .caption)
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                        .padding(.horizontal, 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.white.opacity(selected ? 0.22 : 0.1)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2.5))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .opacity(control.enabled ? 1 : 0.5)
        .contentShape(Rectangle())
        .accessibilityLabel(control.displayTitle)
    }
}

/// A Dashboard tile in the editor: its symbol and name at the top, and below, when there is room,
/// a sample of what the device draws there. Sample values only; nothing is read from the Mac.
struct WidgetPreview: View {
    let source: DashboardSource
    let title: String
    var compact = false

    var body: some View {
        GeometryReader { geo in
            let roomy = geo.size.height > 90 && geo.size.width > 90
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: source.editorSymbol)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(source.editorTint))
                    Text(title)
                        .font(compact ? .caption2.weight(.semibold) : .caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                }
                if roomy {
                    sample(geo.size)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else {
                    Spacer(minLength: 0)
                }
            }
            .padding(8)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
    }

    @ViewBuilder private func sample(_ size: CGSize) -> some View {
        let big = Font.system(size: min(max(size.height * 0.22, 16), 44), weight: .semibold, design: .rounded)
        switch source {
        case .clock:
            TimelineView(.everyMinute) { ctx in
                VStack(alignment: .leading, spacing: 2) {
                    Text(ctx.date, format: .dateTime.hour().minute()).font(big).monospacedDigit()
                    Text(ctx.date, format: .dateTime.weekday(.wide).day().month(.wide))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(.white)
        case .mediaNowPlaying:
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(LinearGradient(colors: [.pink, .orange], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxHeight: min(size.height * 0.45, 70))
                    .overlay(Image(systemName: "music.note").foregroundStyle(.white.opacity(0.85)))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Song title").font(.caption.weight(.semibold)).foregroundStyle(.white)
                    Text("Artist").font(.caption2).foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Image(systemName: "backward.fill")
                        Image(systemName: "playpause.fill")
                        Image(systemName: "forward.fill")
                    }
                    .font(.caption).foregroundStyle(.white.opacity(0.8)).padding(.top, 2)
                }
            }
        case .claudeFiveHour, .claudeSevenDay, .codexFiveHour, .codexSevenDay, .claudeOffMac:
            VStack(alignment: .leading, spacing: 4) {
                Text("42%").font(big).foregroundStyle(.white)
                ProgressView(value: 0.42).tint(source.editorTint)
                Text("Resets in 3 h").font(.caption2).foregroundStyle(.secondary)
            }
        case .macCPU, .macGPU, .macMemory, .macNetwork, .claudeTokenRate, .codexTokenRate:
            VStack(alignment: .leading, spacing: 4) {
                Text(source == .macNetwork ? "1.2 MB/s"
                     : [.claudeTokenRate, .codexTokenRate].contains(source) ? "850" : "23%")
                    .font(big).foregroundStyle(.white)
                SampleChart().stroke(source.editorTint, lineWidth: 1.5)
            }
        case .weather:
            HStack(spacing: 6) {
                Image(systemName: "sun.max.fill").symbolRenderingMode(.multicolor).font(big)
                Text("18°").font(big).foregroundStyle(.white)
            }
        default:
            VStack(alignment: .leading, spacing: 5) {
                ForEach(0 ..< 3, id: \.self) { i in
                    Capsule().fill(Color.white.opacity(0.18))
                        .frame(width: size.width * [0.7, 0.5, 0.6][i] - 16, height: 6)
                }
            }
        }
    }
}

/// A fixed wavy line standing in for a chart.
private struct SampleChart: Shape {
    func path(in rect: CGRect) -> Path {
        let values: [CGFloat] = [0.3, 0.45, 0.35, 0.6, 0.5, 0.7, 0.4, 0.55, 0.65, 0.5]
        var p = Path()
        for (i, v) in values.enumerated() {
            let pt = CGPoint(x: rect.minX + rect.width * CGFloat(i) / CGFloat(values.count - 1),
                             y: rect.maxY - rect.height * v)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        return p
    }
}

extension DashboardSource {
    /// The symbol the editor draws for this tile.
    var editorSymbol: String {
        switch self {
        case .claudeFiveHour, .claudeSevenDay, .claudeOffMac: return "gauge.with.dots.needle.50percent"
        case .claudeRings: return "circle.circle"
        case .claudeSessions, .claudeSessionList: return "terminal"
        case .claudeTokenRate: return "waveform.path.ecg"
        case .deckosConnection: return "wifi"
        case .mediaNowPlaying: return "music.note"
        case .weather: return "sun.max.fill"
        case .macCPU: return "cpu"
        case .macGPU: return "square.stack.3d.up"
        case .macMemory: return "memorychip"
        case .macNetwork: return "network"
        case .calendarNext: return "calendar"
        case .clock: return "clock"
        case .macTopApps: return "list.number"
        case .codexFiveHour, .codexSevenDay: return "chevron.left.forwardslash.chevron.right"
        case .codexRings: return "circle.circle"
        case .codexSessionList: return "terminal"
        case .codexTokenRate: return "waveform.path.ecg"
        case .codexToday: return "sum"
        case .antigravityRings: return "circle.circle"
        case .antigravitySessionList: return "terminal"
        case .antigravityTokenRate: return "waveform.path.ecg"
        case .antigravityToday: return "sum"
        case .homeNeedsYou: return "bell.badge"
        case .push: return "arrow.down.circle"
        }
    }

    var editorTint: Color {
        switch self {
        case .claudeFiveHour, .claudeSevenDay, .claudeOffMac, .claudeSessions, .claudeSessionList,
             .claudeTokenRate, .claudeRings: return .orange
        case .mediaNowPlaying: return .pink
        case .weather: return .cyan
        case .macCPU, .macGPU, .macMemory, .macNetwork, .macTopApps: return .green
        case .calendarNext: return .red
        case .clock: return .indigo
        case .codexFiveHour, .codexSevenDay, .codexRings, .codexSessionList, .codexTokenRate,
             .codexToday: return .teal
        case .antigravityRings, .antigravitySessionList, .antigravityTokenRate, .antigravityToday: return .indigo
        case .deckosConnection, .push: return .blue
        case .homeNeedsYou: return .red
        }
    }
}

/// The app's own icon for Open App and for a shortcut sent to an app, a symbol for the rest.
struct ActionIcon: View {
    let control: ControlConfig

    var body: some View {
        if let id = appID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().interpolation(.high)
        } else {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint))
        }
    }

    /// Open App, or a keyboard shortcut sent to a chosen app: that app's icon, as on the device.
    private var appID: String? {
        switch control.action {
        case .openApp(let id, _)?: return id
        case .keyboardShortcut(let s)?: return s.bundleID
        default: return nil
        }
    }

    private var symbol: String {
        if let source = control.show { return source.editorSymbol }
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
        if let source = control.show { return source.editorTint }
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
