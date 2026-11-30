import PhotosUI
import SwiftUI

/// The three layouts the website has.
enum Shape { case phone, side, wide
    init(_ s: CGSize) {
        if s.width >= 1024 { self = .wide }
        else if s.width >= 600, s.height <= 640, s.width >= s.height * 1.5 { self = .side }
        else { self = .phone }
    }
}

struct RootView: View {
    @Bindable var editor: Editor
    @State private var chrome: Chrome
    @State private var window = CGSize.zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(editor: Editor) {
        self.editor = editor
        _chrome = State(initialValue: Chrome(editor))
    }

    var body: some View {
        ZStack {
            Color.page
                .onGeometryChange(for: CGSize.self) { $0.size } action: { window = $0 }
                .ignoresSafeArea()
            if window != .zero { Workspace(chrome: chrome, shape: Shape(window)) }
            if chrome.boardsOpen {
                // the top bar stays in reach, as it does on the website
                BoardsScreen(chrome: chrome).padding(.top, 44).transition(.move(edge: .bottom)).zIndex(2)
            }
            ToastView(editor: editor).zIndex(5)
        }
        .background(SystemTheme { editor.systemDark = $0 })
        .preferredColorScheme(editor.theme == .system ? nil : editor.isDark ? .dark : .light)
        .tint(.action)
        .transaction { if reduceMotion { $0.animation = nil } }
        .onChange(of: editor.selection) { chrome.selectionChanged() }
        .onChange(of: window) { _, now in chrome.wide = Shape(now) == .wide }
        .sheet(item: $chrome.sheet) { SheetBody(chrome: chrome, sheet: $0) }
        .modifier(SettingsCover(chrome: chrome))
        .fullScreenCover(isPresented: $editor.editingNote) { NoteEditor(editor: editor) }
        .fullScreenCover(isPresented: $chrome.watching) { AnimationPlayer(editor: editor) }
        .modifier(PhotoChooser(chrome: chrome, use: $chrome.photoUse))
        .onOpenURL { url in Task { await Links.open(url, in: editor, chrome) } }
    }
}

/// Settings fills a phone and floats over the board on iPad.
private struct SettingsCover: ViewModifier {
    @Bindable var chrome: Chrome

    func body(content: Content) -> some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            content.sheet(item: $chrome.settings) { page in
                if #available(iOS 18, *) {
                    SettingsScreen(chrome: chrome, start: page).presentationSizing(.page)
                } else {
                    SettingsScreen(chrome: chrome, start: page)
                }
            }
        } else {
            content.fullScreenCover(item: $chrome.settings) { SettingsScreen(chrome: chrome, start: $0) }
        }
    }
}

/// Asks for a photo, and remembers what it was for until it has loaded.
struct PhotoChooser: ViewModifier {
    var chrome: Chrome
    @Binding var use: Chrome.PhotoUse?
    @State private var item: PhotosPickerItem?
    @State private var wanted: Chrome.PhotoUse?

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: Binding(get: { use != nil }, set: { if !$0 { use = nil } }),
                          selection: $item, matching: .images)
            .onChange(of: use) { _, now in if let now { wanted = now } }
            .onChange(of: item) { _, chosen in
                guard let chosen, let wanted else { return }
                item = nil
                Task {
                    let data = try? await chosen.loadTransferable(type: Data.self)
                    chrome.usePhoto(data.flatMap { UIImage(data: $0) }, wanted)
                }
            }
    }
}

/// What the device itself is set to, whichever theme the app is showing.
private struct SystemTheme: UIViewRepresentable {
    var changed: (Bool) -> Void
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) { view.changed = changed; view.read() }

    final class Probe: UIView {
        var changed: ((Bool) -> Void)?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let scene = window?.windowScene else { return }
            // the window is what preferredColorScheme changes, so ask the scene above it
            scene.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (_: UIWindowScene, _) in self?.read() }
            read()
        }
        func read() {
            guard let style = window?.windowScene?.traitCollection.userInterfaceStyle else { return }
            DispatchQueue.main.async { [weak self] in self?.changed?(style == .dark) }
        }
    }
}

struct Workspace: View {
    @Bindable var chrome: Chrome
    var shape: Shape
    @State private var canvas = CGRect.zero
    @State private var clear = CGFloat.infinity
    private var e: Editor { chrome.editor }

    private let sideWidth = 232.0, deskWidth = 180.0, rail = 52.0, bar = 44.0, options = 56.0, tabs = 34.0

    var body: some View {
        ZStack(alignment: .top) {
            board.ignoresSafeArea(.keyboard)
            controls
            if chrome.moreOpen { MoreMenu(chrome: chrome) }
        }
        .coordinateSpace(.named("work"))
        // how far down the board can be seen above a keyboard
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { clear = $0 }
    }

    private var board: some View {
        BoardCanvas(editor: e, insets: UIEdgeInsets(top: 0, left: shape == .side ? sideWidth : shape == .wide ? deskWidth : 0,
                                                     bottom: shape == .phone ? 134 : 0, right: 0),
                    margin: shape == .wide ? 16 : 0, dark: e.isDark)
            .overlay(alignment: .topLeading) {
                if let edit = e.textEdit { TextEditor_(editor: e, edit: edit).id(edit.id ?? "new") }
            }
            .overlay { StillPrompt(chrome: chrome) }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { canvas = $0 }
            .offset(y: -lift)
            .animation(.drawer, value: lift)
            .clipped()
            .padding(.top, bar + (shape == .wide ? options : 0))
            .padding(.leading, shape == .wide ? rail : 0)
            .padding(.bottom, shape == .wide ? 0 : tabs)
    }

    /// Enough to keep what is being typed above the keyboard.
    private var lift: Double {
        guard let edit = e.textEdit else { return 0 }
        let bottom = canvas.minY + e.viewport.toScreen(edit.at).y + 70
        return max(0, bottom - clear)
    }

    @ViewBuilder private var controls: some View {
        switch shape {
        case .phone: phone
        case .side: side
        case .wide: wide
        }
    }

    // MARK: phone

    private var phone: some View {
        VStack(spacing: 0) {
            TopBarView(chrome: chrome)
            VStack(spacing: 0) {
                Floating(chrome: chrome)
                if chrome.picking {
                    ColorSheet(chrome: chrome).transition(.move(edge: .bottom))
                } else if e.textEdit == nil {
                    VStack(spacing: 0) {
                        if chrome.panelOpen {
                            PanelBody(chrome: chrome, shape: shape)
                                .frame(maxWidth: .infinity)
                                .background(Color.panel)
                                .topRule()
                                .transition(.move(edge: .bottom))
                        }
                        RoomTabs(chrome: chrome)
                    }
                    .clipped()
                }
            }
        }
    }

    // MARK: a phone on its side

    private var side: some View {
        VStack(spacing: 0) {
            TopBarView(chrome: chrome)
            Floating(chrome: chrome, left: chrome.panelOpen ? sideWidth : 0)
                .overlay(alignment: .leading) {
                    if chrome.panelOpen, e.textEdit == nil {
                        VStack(spacing: 0) {
                            PanelBody(chrome: chrome, shape: shape)
                            Spacer(minLength: 0)
                        }
                        .frame(width: sideWidth)
                        .frame(maxHeight: .infinity)
                        .background(Color.panel)
                        .clipShape(.rect(bottomTrailingRadius: 14, topTrailingRadius: 14))
                        .shadow(color: .black.opacity(0.18), radius: 12, x: 8)
                        .transition(.opacity.combined(with: .offset(x: -12)))
                    }
                }
                .overlay(alignment: .bottom) {
                    if chrome.picking { ColorSheet(chrome: chrome).frame(width: 420).transition(.move(edge: .bottom)) }
                }
            if e.textEdit == nil { RoomTabs(chrome: chrome) }
        }
    }

    // MARK: iPad on its side

    private var wide: some View {
        VStack(spacing: 0) {
            TopBarView(chrome: chrome)
            HStack(spacing: 0) {
                ToolRail(chrome: chrome).frame(width: rail)
                VStack(spacing: 0) {
                    OptionsBar(chrome: chrome).frame(height: options)
                    Spacer(minLength: 0)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .overlay(alignment: .leading) {
                            if e.sideOpen, chrome.hasSide {
                                VStack(spacing: 0) {
                                    PanelBody(chrome: chrome, shape: shape).frame(maxHeight: .infinity, alignment: .top)
                                    Button { withAnimation(.drawer) { e.sideOpen = false } } label: {
                                        HStack(spacing: 6) { Icon(name: "chevron-left", size: 15); Text("Hide") }
                                            .text(12.5, .regular, .soft).frame(maxWidth: .infinity).frame(height: 32)
                                    }
                                    .buttonStyle(.press).topRule()
                                }
                                .frame(width: deskWidth)
                                .background(Color.panel)
                                .overlay(alignment: .trailing) { Rectangle().fill(Color.rule).frame(width: 1) }
                                .transition(.move(edge: .leading).combined(with: .opacity))
                            }
                        }
                        .clipped()
                }
            }
        }
    }
}

struct PanelBody: View {
    @Bindable var chrome: Chrome
    var shape: Shape
    var body: some View {
        switch chrome.room {
        case .settings:
            QuickSettings(chrome: chrome, examples: shape == .phone)
                .frame(maxHeight: shape == .phone ? 330 : .infinity)
        case .shapes: ShapesPanel(chrome: chrome, form: shape == .phone ? .strip : .columns)
        case .text: TextPanel(editor: chrome.editor)
        case .styles:
            if shape == .side { ScrollView { StylesPanel(chrome: chrome, narrow: true) }.scrollIndicators(.hidden) }
            else { StylesPanel(chrome: chrome) }
        case .slides: SlidesPanel(chrome: chrome, vertical: shape != .phone)
        }
    }
}

struct RoomTabs: View {
    @Bindable var chrome: Chrome
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Room.allCases, id: \.self) { r in
                let on = chrome.panelOpen && chrome.room == r
                Button { chrome.tap(r) } label: {
                    Text(r.rawValue.capitalized).text(12.8, on ? .semibold : .medium, on ? .ink : .soft)
                        .frame(maxWidth: .infinity).frame(height: 34)
                        .background(on ? Color.panel : .clear)
                }
                .buttonStyle(Press(off: 0.38))
                .disabled(r == .styles && chrome.subject == nil && chrome.editor.nodeEditing == nil)
                .accessibilityIdentifier("tab-\(r.rawValue)")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .background { Color.page.ignoresSafeArea(edges: [.bottom, .horizontal]) }
        .topRule()
    }
}

// MARK: the top bar

@MainActor
struct BarButton: Identifiable {
    var id: String, label: String, icon: String
    var on = false, off = false
    var run: () -> Void

    static func make(_ id: String, _ chrome: Chrome) -> BarButton {
        let e = chrome.editor
        switch id {
        case "snap": return .init(id: id, label: "Snap to alignment", icon: "ui.magnet", on: e.snapOn) { e.snapOn.toggle() }
        case "export": return .init(id: id, label: "Share", icon: "ui.export") { chrome.sheet = .share }
        case "previous-board":
            let can = e.at > 0
            return .init(id: id, label: !can ? "Previous board unavailable" : e.showPrevious ? "Hide previous board" : "Show previous board",
                         icon: "ui.previousBoard", on: can && e.showPrevious, off: !can) { e.showPrevious.toggle() }
        case "undo": return .init(id: id, label: "Undo", icon: "ui.undo", off: !e.canUndo) { e.undo() }
        case "redo": return .init(id: id, label: "Redo", icon: "ui.redo", off: !e.canRedo) { e.redo() }
        case "play": return .init(id: id, label: e.isPlaying ? "Stop" : "Play", icon: e.isPlaying ? "player-pause" : "player-play",
                                  on: e.isPlaying, off: e.project.boards.count < 2) { e.togglePlay() }
        case "boards": return .init(id: id, label: "Boards", icon: "stack") { chrome.openBoards() }
        case "note": return .init(id: id, label: "Note", icon: "note", on: !e.board.note.isEmpty) { e.editingNote = true }
        default: return .init(id: id, label: "More", icon: "dots", on: chrome.moreOpen) { chrome.moreOpen.toggle() }
        }
    }
    static func group(_ id: String) -> Int {
        ["snap", "export", "previous-board"].contains(id) ? 0 : ["undo", "play", "redo"].contains(id) ? 1 : 2
    }
}

struct TopBarView: View {
    @Bindable var chrome: Chrome
    private var e: Editor { chrome.editor }
    var body: some View {
        GeometryReader { geo in
            let narrow = geo.size.width <= 480
            let gap = narrow ? min(18, geo.size.width * 0.029) : 24
            let ids = e.topBar.visible
            HStack(spacing: gap) {
                ForEach(Array(ids.enumerated()), id: \.element) { i, id in
                    let b = BarButton.make(id, chrome)
                    Button(action: b.run) {
                        Icon(name: b.icon, size: 22, line: 1.3)
                            .foregroundStyle(b.on ? Color.action : .barIcon)
                            .frame(width: 24, height: 44)
                            .contentShape(Rectangle().inset(by: -gap / 2))
                    }
                    .buttonStyle(.press)
                    .disabled(b.off)
                    .accessibilityLabel(b.label)
                    .accessibilityIdentifier("bar-\(id)")
                    .accessibilityAddTraits(b.on ? .isSelected : [])
                    .padding(.leading, i > 0 && BarButton.group(ids[i - 1]) != BarButton.group(id) ? (narrow ? 8 : 14) : 0)
                }
                if e.scene.style.live {
                    Button { chrome.photoUse = .still } label: { Icon(name: "ui.camera", size: 22, line: 1.3).frame(width: 24, height: 44) }
                        .buttonStyle(.press).foregroundStyle(Color.barIcon).accessibilityLabel("Add a match still")
                }
            }
            .frame(maxWidth: .infinity)
        }
        .frame(height: 44)
        .background { Color.page.ignoresSafeArea(edges: [.top, .horizontal]) }
        .overlay(alignment: .bottom) { Rectangle().fill(Color.rule.opacity(0.6)).frame(height: 0.5) }
    }
}

struct MoreMenu: View {
    @Bindable var chrome: Chrome
    var body: some View {
        let hidden = chrome.editor.topBar.order.filter(chrome.editor.topBar.hidden.contains)
        ZStack(alignment: .top) {
            Color.clear.contentShape(Rectangle()).onTapGesture { chrome.moreOpen = false }
                .accessibilityLabel("Close menu").accessibilityAddTraits(.isButton)
            VStack(spacing: 0) {
                ForEach(hidden, id: \.self) { id in
                    let b = BarButton.make(id, chrome)
                    row(b.label, b.icon, off: b.off, on: b.on, b.run)
                }
                row("Tool settings", "adjustments") { chrome.settings = .tools }
                row("Settings", "settings") { chrome.settings = .home }
            }
            .padding(6)
            .frame(width: 210)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Color.rule) }
            .shadow(color: .black.opacity(0.18), radius: 20, y: 14)
            .frame(maxWidth: 420, alignment: .trailing)
            .padding(.trailing, 12)
            .padding(.top, 48)
        }
    }
    private func row(_ title: String, _ icon: String, off: Bool = false, on: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button { chrome.moreOpen = false; run() } label: {
            HStack(spacing: 10) { Icon(name: icon, size: 20, line: 1.5); Text(title).font(.system(size: 14.5)); Spacer() }
                .foregroundStyle(on ? Color.action : .ink).padding(.horizontal, 10).frame(height: 40)
        }
        .buttonStyle(.press).disabled(off)
        .accessibilityIdentifier("menu-\(title.lowercased())")
    }
}

// MARK: over the board

struct Floating: View {
    @Bindable var chrome: Chrome
    var left = 0.0
    private var e: Editor { chrome.editor }
    var body: some View {
        // clear parts let touches through to the board
        Color.clear.allowsHitTesting(false)
            .overlay(alignment: .trailing) {
                if !e.selection.isEmpty, e.nodeEditing == nil, e.textEdit == nil {
                    VStack(spacing: 7) { SelectionButtons(editor: e) }.padding(.trailing, 10)
                        .transition(.opacity.combined(with: .offset(x: 12)))
                }
            }
            .overlay(alignment: .bottomLeading) {
                Group {
                    if e.nodeEditing != nil {
                        chip("← Back") { e.nodeEditing = nil }
                    } else if e.selection.count > 1 {
                        chip(e.isGrouped ? "Ungroup" : "Group") { e.toggleGroup() }
                    }
                }
                .padding(.leading, 12 + left).padding(.bottom, 14)
            }
            .overlay(alignment: .top) {
                if let angle = e.turning { AngleChip(angle: angle).padding(.top, 10) }
            }
    }
    private func chip(_ title: String, _ run: @escaping () -> Void) -> some View {
        Button(title, action: run).buttonStyle(.press)
            .font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
            .padding(.horizontal, 14).frame(height: 36)
            .background(Color(hex: "#3a3630").opacity(0.94), in: Capsule())
    }
}

struct AngleChip: View {
    var angle: Double
    var body: some View {
        Text("\(Int(angle.rounded()))°").font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
            .padding(.horizontal, 10).frame(height: 28).background(Color.black.opacity(0.75), in: Capsule())
    }
}

struct SelectionButtons: View {
    @Bindable var editor: Editor
    var row = false
    var body: some View {
        let pair = row ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        pair {
            icon("ui.front", "Bring forward", height: 27, circle: false) { editor.reorder(forward: true) }
            icon("ui.back", "Send backward", height: 27, circle: false) { editor.reorder(forward: false) }
        }
        .background(Color.card, in: Capsule())
        .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
        if editor.canFlip { icon("ui.flipH", "Flip") { editor.flipSelection() } }
        icon("ui.dup", "Duplicate") { editor.duplicateSelection() }
        icon("ui.rotate", "Rotate 45 degrees") { editor.rotateSelection() }
        icon("ui.trash", "Delete", color: .soft) { editor.deleteSelection() }
    }
    private func icon(_ name: String, _ label: String, height: Double = 30, circle: Bool = true, color: Color = .action,
                      _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Icon(name: name, size: 16, line: 1.8).foregroundStyle(color)
                .frame(width: 30, height: height)
                .background { if circle { Circle().fill(Color.card).shadow(color: .black.opacity(0.12), radius: 3, y: 2) } }
                .contentShape(Rectangle().inset(by: -4))
        }
        .buttonStyle(.press).accessibilityLabel(label)
    }
}

/// Typing on the board, where the words will be.
private struct TextEditor_: View {
    @Bindable var editor: Editor
    var edit: Editor.TextEdit
    @FocusState private var focused: Bool
    var body: some View {
        let o = editor.scene.object(edit.id)
        let scale = editor.viewport.scale
        let size = max(12, (o?.size ?? editor.defaults.text.size) * editor.scene.style.k * scale)
        let color = o?.color ?? editor.defaults.text.color
        let p = editor.viewport.toScreen(edit.at)
        let font = Font(BoardFont.font(editor.scene.look.str("font"), size: size, bold: o?.bold ?? editor.defaults.text.bold))
        // A field that grows both ways collapses to a sliver, so an unseen copy of its words sizes it.
        Text(edit.text.isEmpty ? "Text" : edit.text.hasSuffix("\n") ? edit.text + " " : edit.text)
            .font(font)
            .fixedSize()
            .padding(.horizontal, 6)
            .frame(minWidth: 80)
            .hidden()
            .overlay {
                TextField("Text", text: Binding(get: { editor.textEdit?.text ?? "" }, set: { editor.textEdit?.text = String($0.prefix(500)) }), axis: .vertical)
                    .focused($focused)
                    .font(font)
                    .foregroundStyle(Color(hex: color))
                    .accessibilityIdentifier("board-text")
            }
            .multilineTextAlignment(.center)
            .padding(6)
            .background(Color(hex: editor.scene.shownPaper.hex).opacity(0.92), in: RoundedRectangle(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color(hex: "#4a90d9"), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])) }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { editor.finishText() }
                }
            }
            .position(p)
            .onAppear { focused = true }
            .onChange(of: focused) { _, now in if !now { editor.finishText() } }
    }
}

private struct StillPrompt: View {
    @Bindable var chrome: Chrome
    var body: some View {
        if chrome.editor.scene.pitch == "live", chrome.editor.scene.objects.isEmpty {
            VStack(spacing: 8) {
                Text("Add a match still").text(17, .semibold)
                Text("Paste a screenshot or choose an image.").text(13.5, .regular, .soft)
                HStack(spacing: 10) {
                    Button("Paste") {
                        if let image = UIPasteboard.general.image { chrome.usePhoto(image, .still) }
                        else { chrome.editor.show("There is no image to paste.") }
                    }
                    Button("Choose image") { chrome.photoUse = .still }
                }
                .buttonStyle(.press).text(14, .semibold, .action).padding(.top, 4)
            }
            .padding(20)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 14))
            .offset(y: -60)
        }
    }
}

struct ToastView: View {
    @Bindable var editor: Editor
    var body: some View {
        VStack {
            Spacer()
            if let toast = editor.toast {
                HStack(spacing: 14) {
                    Text(toast.text).font(.system(size: 14)).foregroundStyle(.white)
                    if let undo = toast.undo {
                        Button("Undo") { editor.toast = nil; undo() }
                            .buttonStyle(.press).font(.system(size: 14, weight: .semibold)).foregroundStyle(Color(hex: "#6cb4ff"))
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 11)
                .background(Color(hex: "#2a2a2c"), in: RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal, 16)
                .padding(.bottom, 180)
                .transition(.opacity.combined(with: .offset(y: 10)))
                .task(id: toast.id) {
                    AccessibilityNotification.Announcement(toast.text).post()
                    try? await Task.sleep(for: .seconds(toast.undo == nil ? 3 : 6))
                    if !Task.isCancelled, editor.toast?.id == toast.id { editor.toast = nil }
                }
            }
        }
        .animation(.push, value: editor.toast?.id)
    }
}

// MARK: iPad on its side

struct ToolRail: View {
    @Bindable var chrome: Chrome
    private var e: Editor { chrome.editor }
    var body: some View {
        VStack(spacing: 4) {
            category(.players, "shirt-sport")
            category(.arrows, "arrow-curve-right")
            category(.zones, "marquee-2")
            category(.equipment, "cone")
            tool("Text", "typography", on: chrome.room == .text) { chrome.show(.text) }
            tool("Slides", "slideshow", on: chrome.room == .slides && e.sideOpen) { side(.slides) }
            Spacer()
            tool("Settings", "ui.wrench", on: false) { chrome.settings = .home }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background { Color.panel.ignoresSafeArea(edges: [.bottom, .leading]) }
        .overlay(alignment: .trailing) { Rectangle().fill(Color.rule).frame(width: 1) }
    }
    private func side(_ room: Room) {
        withAnimation(.drawer) {
            if chrome.room == room, e.sideOpen { e.sideOpen = false } else { chrome.show(room); e.sideOpen = true }
        }
    }
    private func category(_ c: Category, _ icon: String) -> some View {
        let on = chrome.room == .shapes && chrome.category == c
        return tool(c.rawValue.capitalized, icon, on: on) {
            withAnimation(.drawer) {
                if on { e.sideOpen.toggle() } else {
                    chrome.show(.shapes)
                    chrome.pick(c)
                    e.sideOpen = true
                }
            }
        }
    }
    private func tool(_ label: String, _ icon: String, on: Bool, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Icon(name: icon, size: 21, line: 1.6).foregroundStyle(on ? Color.ink : .soft)
                .frame(width: 38, height: 38)
                .background { if on { RoundedRectangle(cornerRadius: 11).fill(Color.lit).shadow(color: .black.opacity(0.1), radius: 1, y: 1) } }
        }
        .buttonStyle(.press).accessibilityLabel(label).accessibilityIdentifier("rail-\(label.lowercased())")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The row above the board that styles what is selected or drawn next.
struct OptionsBar: View {
    @Bindable var chrome: Chrome
    private var e: Editor { chrome.editor }
    private static let palette = ["#e02020", "#1e2f6f", "#3b82f6", "#7c3aed", "#16a34a", "#facc15", "#9ca3af", "#ffffff", "#111827"]
    private static let lines = ["#111111", "#ffffff", "#facc15", "#e02020", "#1e2f6f"]

    var body: some View {
        HStack(spacing: 12) {
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    if e.nodeEditing != nil {
                        NodeControls(editor: e)
                        Button("Done") { e.nodeEditing = nil }.buttonStyle(.press).text(14, .semibold, .action)
                    } else if e.selection.isEmpty { next } else {
                        selected
                        HStack(spacing: 8) { SelectionButtons(editor: e, row: true) }
                        if e.selection.count > 1 {
                            Button(e.isGrouped ? "Ungroup" : "Group") { e.toggleGroup() }.buttonStyle(.press).text(14, .medium, .action)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 55)
            }
            .scrollIndicators(.hidden)
            if e.nodeEditing == nil, !e.scene.objects.isEmpty { carry }
        }
        .background { Color.panel.ignoresSafeArea(edges: .trailing) }
        .overlay(alignment: .bottom) { Rectangle().fill(Color.rule).frame(height: 1) }
    }

    private var carry: some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                Button("Carry forward") { chrome.carryForward() }.buttonStyle(.press).text(13.5, .semibold, .action).padding(.horizontal, 12)
                Rectangle().fill(Color.rule).frame(width: 1)
                Menu {
                    Button("Next board") { e.carry(to: Array(chrome.laterBoards.prefix(1))) }
                    Button("Choose boards…") { chrome.chooseCarry() }
                } label: { Icon(name: "chevron-down", size: 15).foregroundStyle(Color.action).frame(width: 34, height: 38) }
                    .accessibilityLabel("More ways to carry")
            }
            .frame(height: 38)
            .background(Color.card, in: Capsule())
            .overlay { Capsule().strokeBorder(Color.rule) }
            .disabled(chrome.laterBoards.isEmpty)
            .opacity(chrome.laterBoards.isEmpty ? 0.4 : 1)
            .accessibilityHint(chrome.laterBoards.isEmpty ? "Add a board after this one to carry onto" : "")
            Text(e.selection.isEmpty ? "all \(e.scene.objects.count) objects" : "\(e.selection.count) selected")
                .text(12.5, .regular, .soft).lineLimit(1).fixedSize()
        }
        .padding(.trailing, 12)
    }

    @ViewBuilder private func colors(_ list: [String], _ value: String, _ set: @escaping (String) -> Void) -> some View {
        Swatches(colors: list, value: value, pick: set)
        Text("Hex").text(12.5, .regular, .soft)
        Field(placeholder: "#e02020", value: value, limit: 7) { if let hex = normalizeHex($0) { set(hex) } }
            .boxed(84)
            .accessibilityLabel("Hex color")
    }
    private func hint(_ s: String) -> some View { Text(s).text(13, .regular, .soft) }

    // MARK: nothing selected

    @ViewBuilder private var next: some View {
        switch e.tool {
        case .player:
            if let team = e.activeTeam {
                colors(team.colours + Self.palette.filter { !team.colours.contains($0) }, e.kit(team.side)) { e.setKit(team.side, $0) }
            } else { colors(Self.palette, e.defaults.playerColor) { e.defaults.playerColor = $0 } }
        case .arrow, .measure:
            let measure = e.tool == .measure
            Swatches(colors: Self.lines, value: measure ? e.defaults.measure.color : e.defaults.arrow.color) {
                if measure { e.defaults.measure.color = $0 } else { e.defaults.arrow.color = $0 }
            }
            widths(measure ? e.defaults.measure.width : e.defaults.arrow.width, measure) {
                if measure { e.defaults.measure.width = $0 } else { e.defaults.arrow.width = $0 }
            }
            if measure { hint("Drag anywhere to measure with a straight line.") }
        case .box:
            Swatches(colors: ["#9ca3af", "#fde047", "#ef4444", "#3b82f6"], value: e.defaults.box.fill) { e.defaults.box.fill = $0 }
            if e.defaults.box.shape != .outline {
                Segments(options: [(0.25, "25%"), (0.45, "45%"), (0.65, "65%")], value: e.defaults.box.opacity) { e.defaults.box.opacity = $0 }
            }
        case .text: TextPanel(editor: e)
        case .ball: hint("Tap the board to place the ball.")
        case .cone: hint("Tap the board to place a cone.")
        case .goal: hint("Tap the board to place \(e.defaults.bigGoal ? "a full-size goal" : "a small goal").")
        }
    }

    private func widths(_ value: Double, _ measure: Bool, _ set: @escaping (Double) -> Void) -> some View {
        let w = Editor.arrowWidths(live: !measure && e.scene.style.live)
        return Segments(options: [(w[0], "S"), (w[1], "M"), (w[2], "L")], value: value, pick: set)
    }

    // MARK: something selected

    @ViewBuilder private var selected: some View {
        if let type = chrome.subject, let o = e.selectedObjects.first {
            switch type {
            case .player: StylesPanel(chrome: chrome, showsColor: false, inline: true)
                colors(Self.palette, o.color) { hex in e.style { $0.color = hex } }
            case .marker, .goal: StylesPanel(chrome: chrome, showsColor: false, inline: true)
            case .arrow:
                if !o.measure {
                    Segments(options: Dash.allCases.map { ($0, $0.rawValue.capitalized) }, value: o.dash) { v in e.style { $0.dash = v } }
                    Segments(options: [(true, "Arrow"), (false, "Line")], value: o.head) { v in e.style { $0.head = v } }
                }
                Swatches(colors: Self.lines, value: o.color) { hex in e.style { $0.color = hex } }
                widths(o.width, o.measure) { v in e.style { $0.width = v } }
                if !o.measure, o.curved {
                    Button("Straighten") {
                        e.style { $0.straighten() }
                    }.buttonStyle(.press).text(14, .medium, .action)
                }
            case .box:
                Segments(options: [(BoxShape.rect, "Box"), (.ellipse, "Circle"), (.triangle, "Triangle"), (.outline, "Outline")], value: o.shape) { v in
                    e.style { $0.become(v) }
                }
                Swatches(colors: ["#9ca3af", "#fde047", "#ef4444", "#3b82f6"], value: o.color) { hex in e.style { $0.color = hex } }
                if o.shape == .outline {
                    Field(placeholder: "Label", value: o.label, limit: 24) { v in e.style { $0.label = v } }.boxed(110).id(o.id)
                    Segments(options: Side.allCases.map { ($0, $0.rawValue.capitalized) }, value: o.labelPos) { v in e.style { $0.labelPos = v } }
                } else {
                    Segments(options: [(0.25, "25%"), (0.45, "45%"), (0.65, "65%")], value: o.opacity) { v in e.style { $0.opacity = v } }
                }
            case .text:
                Segments(options: [(true, "Bold"), (false, "Light")], value: o.bold) { v in e.style { $0.bold = v } }
                Swatches(colors: ["#111111", "#ffffff", "#e02020", "#1e2f6f"], value: o.color) { hex in e.style { $0.color = hex } }
                Stepped(label: "Text size", value: "\(Int(e.size(.text)))") { e.setSize(.text, e.size(.text) + $0) }
                if e.selected != nil { Button("Edit text") { e.editText(o.id) }.buttonStyle(.press).text(14, .medium, .action) }
            default: hint("Nothing to change on this one.")
            }
        } else { hint("Nothing to change on this one.") }
    }
}

extension View {
    func boxed(_ width: Double? = nil) -> some View {
        text(14)
            .padding(.horizontal, 10)
            .frame(width: width.map { CGFloat($0) }, height: 34)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.rule) }
    }
}
