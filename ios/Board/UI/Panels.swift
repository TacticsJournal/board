import SwiftUI

// MARK: shapes

private let flipArt = "<path d=\"M1 5h16l-4-4m4 4-4 4M21 13H5l4 4m-4-4 4-4\"/>"

struct ShapesPanel: View {
    enum Form { case strip, columns }
    @Bindable var chrome: Chrome
    var form: Form
    @Environment(\.colorScheme) private var scheme
    private var e: Editor { chrome.editor }

    var body: some View {
        switch form {
        case .strip:
            VStack(spacing: 0) {
                strip
                tabs
            }
        case .columns: columns
        }
    }

    // MARK: along the bottom

    private var strip: some View {
        GeometryReader { outer in
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(Category.allCases, id: \.self) { c in
                            if c != .players { Rectangle().fill(Color.rule).frame(width: 1).padding(.vertical, 5).padding(.horizontal, 6) }
                            section(c).id(c).background {
                                GeometryReader { geo in
                                    Color.clear.preference(key: Spots.self, value: [c: geo.frame(in: .named("shapes")).minX])
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                }
                .scrollIndicators(.hidden)
                .coordinateSpace(.named("shapes"))
                .onPreferenceChange(Spots.self) { spots in
                    let line = outer.size.width * 0.28
                    if chrome.scrollTarget == nil, let on = Category.allCases.last(where: { spots[$0, default: .infinity] <= line }) {
                        chrome.category = on
                    }
                }
                .onChange(of: chrome.scrollTarget) { _, c in
                    guard let c else { return }
                    withAnimation(.drawer) { proxy.scrollTo(c, anchor: .leading) } completion: { chrome.scrollTarget = nil }
                }
            }
        }
        .frame(height: 98)
    }

    private struct Spots: PreferenceKey {
        static let defaultValue: [Category: CGFloat] = [:]
        static func reduce(value: inout [Category: CGFloat], nextValue: () -> [Category: CGFloat]) {
            value.merge(nextValue()) { $1 }
        }
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 20) {
                    ForEach(Category.allCases, id: \.self) { c in
                        let on = chrome.category == c
                        Button { chrome.pick(c) } label: {
                            Text(c.rawValue.capitalized).text(12.5, on ? .semibold : .regular, on ? .action : .soft).frame(height: 32)
                        }
                        .buttonStyle(.press)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 14)
            }
            .scrollIndicators(.hidden)
            ColorButton(chrome: chrome)
        }
        .frame(height: 32)
    }

    @ViewBuilder private func section(_ c: Category) -> some View {
        switch c {
        case .players:
            if e.scene.style.live { VStack(spacing: 6) { marker; Spacer(minLength: 0) } }
            else {
                HStack(spacing: 6) {
                    VStack(spacing: 6) { flip; swap }
                    Rectangle().fill(Color.rule).frame(width: 1).padding(.vertical, 5)
                    VStack(spacing: 6) { team(.home); team(.away) }
                    VStack(spacing: 6) { player(.home); player(.away) }
                    VStack(spacing: 6) { keeper(.home); keeper(.away) }
                    VStack(spacing: 6) { eleven(.home); eleven(.away) }
                }
            }
        case .arrows: pairs(arrows)
        case .zones: pairs(zones)
        case .equipment: pairs(equipment)
        }
    }

    private func pairs(_ items: [AnyView]) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(stride(from: 0, to: items.count, by: 2)), id: \.self) { i in
                VStack(spacing: 6) {
                    items[i]
                    if i + 1 < items.count { items[i + 1] } else { Color.clear.frame(width: 1, height: 40) }
                }
            }
        }
    }

    // MARK: down the side

    private var columns: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(spacing: 6), GridItem()], spacing: 4, pinnedViews: .sectionHeaders) {
                ForEach(Category.allCases, id: \.self) { c in
                    Section {
                        switch c {
                        case .players:
                            if e.scene.style.live { marker }
                            else {
                                flip; swap
                                team(.home); team(.away)
                                player(.home); player(.away)
                                keeper(.home); keeper(.away)
                                eleven(.home); eleven(.away)
                            }
                        case .arrows: ForEach(0..<arrows.count, id: \.self) { arrows[$0] }
                        case .zones: ForEach(0..<zones.count, id: \.self) { zones[$0] }
                        case .equipment: ForEach(0..<equipment.count, id: \.self) { equipment[$0] }
                        }
                    } header: {
                        Text(c.rawValue.capitalized).text(12, .semibold, .soft)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 6).padding(.leading, 4)
                            .background(Color.panel)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: the buttons

    private func shape(_ label: String, on: Bool = false, width: Double = 46, _ action: @escaping () -> Void,
                       @ViewBuilder art: () -> some View) -> some View {
        Button(action: action) {
            art().frame(minWidth: width).frame(height: 40)
                .frame(maxWidth: form == .columns ? .infinity : nil)
                .background {
                    if on {
                        RoundedRectangle(cornerRadius: 10).fill(Color.lit)
                            .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.14), radius: 1, y: 1)
                    }
                }
        }
        .buttonStyle(.press)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var flip: some View {
        shape("Switch sides on board", { e.flipBoard() }) {
            Drawing(flipArt, 22, 18, line: 1.5).foregroundStyle(Color.soft)
        }
    }
    private var swap: some View {
        shape("Switch home and away", { e.swapSides() }) {
            Drawing(flipArt, 22, 18, line: 1.5).rotationEffect(.degrees(90)).foregroundStyle(Color.soft)
        }
        .disabled(e.teams.count < 2)
    }
    private func team(_ side: TeamSide) -> some View {
        let team = e.team(side)
        return Button {
            guard team != nil else { e.activeSide = side; chrome.sheet = .teams; return }
            if e.activeTeam?.side == side { e.nextKit(side) } else { e.activate(side) }
        } label: {
            HStack(spacing: 8) {
                if let team {
                    ColorDot(hex: team.color, size: 16, ring: 2)
                    Text(team.code).text(11, .bold)
                } else {
                    Circle().stroke(Color.ink, style: StrokeStyle(lineWidth: 1.6, dash: [2.5, 2.5])).frame(width: 14, height: 14)
                    Text(side.label).text(13, .regular, .soft)
                }
            }
            .frame(minWidth: 70).frame(height: 40)
            .frame(maxWidth: form == .columns ? .infinity : nil)
            .background {
                if team != nil, e.activeTeam?.side == side { RoundedRectangle(cornerRadius: 10).fill(Color.lit) }
            }
        }
        .buttonStyle(.press)
        .accessibilityLabel(team.map { "\($0.name), \(side.label)" } ?? "Set the \(side.rawValue) team")
        .contextMenu {
            if team != nil {
                Button("Next kit color") { e.nextKit(side) }
                Button("Change team") { e.activeSide = side; chrome.sheet = .teams }
            }
        }
    }
    private func player(_ side: TeamSide) -> some View {
        shape("Add a \(side.rawValue) player", { e.addPlayer(side) }) { Token(hex: e.kit(side)) }
    }
    private func keeper(_ side: TeamSide) -> some View {
        shape("Add a \(side.rawValue) goalkeeper", { e.addPlayer(side, keeper: true) }) { Token(hex: side.keeper) }
    }
    private func eleven(_ side: TeamSide) -> some View {
        shape("Add the \(side.rawValue) starting XI", { e.addEleven(side) }) {
            let c = "fill=\"\(e.kit(side))\" stroke=\"#0b0b0e\" stroke-width=\"1.9\""
            Drawing("<circle cx=\"17\" cy=\"10\" r=\"5\" \(c)/><circle cx=\"9\" cy=\"24\" r=\"5\" \(c)/><circle cx=\"25\" cy=\"24\" r=\"5\" \(c)/>", 34, 34)
                .foregroundStyle(Color(hex: "#0b0b0e"))
        }
    }
    private var marker: some View {
        shape("Live player", width: 56, { e.addMarker() }) { picture("live_player", 40) }
    }

    private func picture(_ name: String, _ width: Double) -> some View {
        Group {
            if let image = name == "live_player" ? Art.marker : Art.image(name) {
                Image(uiImage: image).resizable().scaledToFit().frame(width: width, height: 28)
            }
        }
    }

    private var arrows: [AnyView] {
        let d = e.defaults.arrow
        return [(Dash.solid, true, "Solid arrow"), (.dashed, true, "Dashed arrow"), (.dotted, true, "Dotted arrow"), (.solid, false, "Line")]
            .map { dash, head, label in
                let on = e.tool == .arrow && d.head == head && (d.dash == dash || !head)
                return AnyView(shape(label, on: on, width: 76, {
                    chrome.use(.arrow) { $0.arrow.dash = dash; $0.arrow.head = head }
                }) { ArrowArt(dash: dash, head: head, color: shown(d.color, "#111111"), live: e.scene.style.live) })
            }
    }
    private var zones: [AnyView] {
        let d = e.defaults.box
        let fill = "fill=\"\(d.fill)\""
        return [
            (BoxShape.rect, "Box", "<rect x=\"4\" y=\"10\" width=\"26\" height=\"15\" rx=\"1\" \(fill)/>"),
            (.ellipse, "Circle", "<circle cx=\"17\" cy=\"17\" r=\"10\" \(fill)/>"),
            (.triangle, "Triangle", "<path d=\"M17 8 30 25H4z\" \(fill)/>"),
            (.outline, "Outline", "<rect x=\"5\" y=\"11\" width=\"24\" height=\"13\" fill=\"none\" stroke=\"c\" stroke-width=\"3\"/>"),
        ].map { kind, label, art in
            AnyView(shape(label, on: e.tool == .box && d.shape == kind, { chrome.use(.box) { $0.box.shape = kind } }) {
                Drawing(art, 34, 34).foregroundStyle(Color(hex: d.fill))
            })
        }
    }
    private var equipment: [AnyView] {
        let d = e.defaults
        return [
            AnyView(shape("Ball", on: e.tool == .ball, { chrome.use(.ball) }) { picture("ball", 26) }),
            AnyView(shape("Cone", on: e.tool == .cone, { chrome.use(.cone) }) { picture("cone", 26) }),
            AnyView(shape("Small goal", on: e.tool == .goal && !d.bigGoal, { chrome.use(.goal) { $0.bigGoal = false } }) { picture("goal-small", 30) }),
            AnyView(shape("Full goal", on: e.tool == .goal && d.bigGoal, { chrome.use(.goal) { $0.bigGoal = true } }) { picture("goal-full", 30) }),
            AnyView(shape("Measure", on: e.tool == .measure, { chrome.use(.measure) }) {
                Drawing("<path d=\"M4 17h26M4 10v14M30 10v14\"/>", 34, 34, line: 2.4)
                    .foregroundStyle(Color(hex: shown(d.measure.color, "#111827")))
            }),
        ]
    }
    /// White on a light panel, or black on a dark one, would not be seen.
    private func shown(_ hex: String, _ ink: String) -> String {
        if scheme == .light, isWhiteish(hex) { return ink }
        if scheme == .dark, hex == ink { return "#ffffff" }
        return hex
    }
}

/// An arrow as the board would draw it.
struct ArrowArt: View {
    var dash: Dash
    var head: Bool
    var color: String
    var live = false
    var width = 60.0
    var body: some View {
        Canvas { ctx, size in
            var scene = BoardScene(pitch: live ? "live" : "pitch")
            var o = Obj(.arrow)
            let y = size.height / 2
            (o.a, o.b) = (Pt(x: 4, y: y), Pt(x: size.width - 4, y: y))
            o.m = (o.a + o.b) * 0.5
            (o.dash, o.head, o.color, o.width, o.headSize) = (dash, head, color, live ? 2.4 : 3, 12)
            scene.objects = [o]
            ctx.withCGContext { Painter($0, scene, scale: 1).objects() }
        }
        .frame(width: width, height: 26)
        .accessibilityHidden(true)
    }
}

/// The colour in use and the arrow that opens the picker.
struct ColorButton: View {
    @Bindable var chrome: Chrome
    var width = 48.0
    var body: some View {
        Button { withAnimation(.drawer) { chrome.picking = true } } label: {
            HStack(spacing: 6) {
                ColorDot(hex: chrome.pickTarget.get())
                Drawing("<path d=\"M1 8.5 8 2l7 6.5\"/>", 16, 10, line: 1.8, scale: 0.78).foregroundStyle(Color.soft)
            }
            .frame(width: width, height: 34)
        }
        .buttonStyle(.press)
        .accessibilityLabel("Color")
        .accessibilityIdentifier("color-button")
    }
}

// MARK: styles

struct StylesPanel: View {
    @Bindable var chrome: Chrome
    var showsColor = true
    /// A phone on its side has room for half of a row.
    var narrow = false
    /// In the bar above the board everything is on one line.
    var inline = false
    @State private var squadOpen = false
    @State private var editingNumber = false
    private var e: Editor { chrome.editor }

    var body: some View {
        Group {
            if e.nodeEditing != nil { NodeControls(editor: e) }
            else if let o = e.selectedObjects.first, chrome.subject == .player { player(o) }
            else if let o = e.selectedObjects.first, chrome.subject == .marker { marker(o) }
            else if let o = e.selectedObjects.first, chrome.subject == .goal {
                HStack {
                    Segments(options: [(false, "Small"), (true, "Normal")], value: o.bigGoal) { v in
                        e.style { if $0.type == .goal { $0.bigGoal = v } }
                    }
                    if !inline { Spacer(); CarryButton(chrome: chrome) }
                }
                .padding(12)
            } else if chrome.styleTabs.isEmpty {
                Text(e.selection.isEmpty ? "Pick something on the board." : "Nothing to change on this one.")
                    .text(13, .regular, .soft).frame(maxWidth: .infinity, minHeight: 60)
            } else { StyleTabs(chrome: chrome, showsColor: showsColor, narrow: narrow) }
        }
        .onChange(of: e.selection) { squadOpen = false }
    }

    private func marker(_ o: Obj) -> some View {
        HStack(spacing: 8) {
            nameField(o, "Mbeumo").frame(width: inline ? 130 : nil)
            Segments(options: [(NamePos.top, "Above"), (.bottom, "Below")], value: o.namePos) { v in
                e.style { if $0.type == .marker { $0.namePos = v } }
            }
            if !inline { CarryButton(chrome: chrome) }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private func nameField(_ o: Obj, _ hint: String) -> some View {
        Field(placeholder: hint, value: o.name, limit: 24) { name in
            e.apply { s in if let i = s.index(o.id) { s.objects[i].name = name } }
        }
        .id(o.id)
        .text(15)
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.rule) }
        .accessibilityLabel("Name")
        .accessibilityIdentifier("player-name")
    }

    private func pill(_ label: String, on: Bool, tap: @escaping () -> Void, hold: @escaping () -> Void,
                      holdName: String, @ViewBuilder art: () -> some View) -> some View {
        art()
            .foregroundStyle(on ? Color.white : .ink)
            .frame(width: 40, height: 34)
            .background(on ? Color.action : .card, in: RoundedRectangle(cornerRadius: 10))
            .overlay { if !on { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.rule) } }
            .contentShape(Rectangle())
            .onTapGesture(perform: tap)
            .onLongPressGesture(minimumDuration: 0.45) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                hold()
            }
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(.default, tap)
            .accessibilityAction(named: holdName, hold)
    }

    private func player(_ o: Obj) -> some View {
        let outer = inline ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 8))
        let top = narrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return outer {
            top {
                nameField(o, "Vitinha").frame(width: inline ? 130 : nil)
                HStack(spacing: 8) {
                if editingNumber {
                    NumberField(value: o.label) { label in
                        editingNumber = false
                        e.apply { s in if let i = s.index(o.id) { s.objects[i].label = label } }
                    }
                    .id(o.id)
                } else {
                    pill("Numbers", on: o.showLabel, tap: { e.toggleNumbers() }, hold: { editingNumber = true },
                         holdName: "Edit number") { Text(o.label.isEmpty ? "#" : o.label).font(.system(size: 15, weight: .bold)) }
                }
                pill("Facing", on: e.markIsOn(.facing), tap: { e.toggleMark(.facing) },
                     hold: { e.everyoneLooksAtBall(.facing) }, holdName: "Everyone looks at the ball") { MarkArt(mark: .facing) }
                pill("Arms", on: e.markIsOn(.arms), tap: { e.toggleMark(.arms) },
                     hold: { e.everyoneLooksAtBall(.arms) }, holdName: "Everyone turns to the ball") { MarkArt(mark: .arms) }
                if !e.squad(for: o).isEmpty {
                    Button { withAnimation(.drawer) { squadOpen.toggle() } } label: {
                        Icon(name: "users-group", size: 20).foregroundStyle(squadOpen ? Color.action : .ink).frame(width: 34, height: 34)
                    }
                    .buttonStyle(.press).accessibilityLabel("Squad")
                    .popover(isPresented: Binding(get: { inline && squadOpen }, set: { squadOpen = $0 })) {
                        squad(o).frame(width: 300).presentationCompactAdaptation(.popover)
                    }
                }
                Button("Clear") { e.apply { s in if let i = s.index(o.id) { s.objects[i].name = ""; s.objects[i].label = "" } } }
                    .buttonStyle(.press).text(13.5, .regular, .action)
                }
            }
            HStack(spacing: 8) {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        Segments(options: [(NamePos.auto, "Auto"), (.top, "Above"), (.bottom, "Below")], value: o.namePos) { v in
                            e.style { if $0.type == .player { $0.namePos = v } }
                        }
                        Segments(options: [(NameDisplay.last, "Last"), (.first, "First"), (.full, "Full")], value: o.nameDisplay) { v in
                            e.style { if $0.type == .player { $0.nameDisplay = v } }
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .frame(width: inline ? 330 : nil)
                if !inline { CarryButton(chrome: chrome) }
                if showsColor { ColorButton(chrome: chrome, width: 40) }
            }
            if squadOpen, !inline { squad(o) }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .onChange(of: o.id) { editingNumber = false }
    }

    private func squad(_ o: Obj) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(e.squad(for: o).enumerated()), id: \.offset) { i, p in
                    Button {
                        e.apply { s in
                            guard let i = s.index(o.id) else { return }
                            s.objects[i].name = p.plainName
                            if !p.number.isEmpty { s.objects[i].label = p.number }
                        }
                        withAnimation(.drawer) { squadOpen = false }
                    } label: {
                        HStack(spacing: 10) {
                            Text(p.number).text(13, .semibold, .soft).monospacedDigit().frame(width: 24, alignment: .trailing)
                            ColorDot(hex: o.color, size: 12, ring: 1.5)
                            Text(p.plainName).text(14.5).lineLimit(1)
                            Spacer()
                            Text(p.position).text(12.5, .regular, .soft).lineLimit(1)
                        }
                        .frame(height: 40)
                        .overlay(alignment: .top) { if i > 0 { Rectangle().fill(Color.rule).frame(height: 1) } }
                    }
                    .buttonStyle(.press)
                }
            }
            .padding(.horizontal, 10)
        }
        .frame(maxHeight: 232)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct NumberField: View {
    var value: String
    var commit: (String) -> Void
    @State private var text = ""
    @State private var done = false
    @FocusState private var focused: Bool
    var body: some View {
        TextField("", text: $text)
            .focused($focused)
            .multilineTextAlignment(.center)
            .font(.system(size: 15, weight: .bold))
            .frame(width: 48, height: 34)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.action, lineWidth: 1.5) }
            .accessibilityLabel("Shirt number")
            .onAppear { text = value; focused = true }
            .onChange(of: text) { _, now in if now.count > 4 { text = String(now.prefix(4)) } }
            .onChange(of: focused) { _, now in if !now { finish() } }
            .onSubmit(finish)
    }
    private func finish() {
        guard !done else { return }
        done = true
        commit(text.trimmed)
    }
}

/// A token with its head or arms, always pointing right.
struct MarkArt: View {
    var mark: PlayerMark
    var body: some View {
        Canvas { ctx, size in
            let r = mark == .facing ? 6.0 : 7.0
            let shapes = mark == .facing ? [headPoints(0, r)] : [armPoints(0, 1, r), armPoints(0, -1, r)]
            let box = CGRect(enclosing: shapes.flatMap { $0 } + [Pt(x: -r, y: -r), Pt(x: r, y: r)]).insetBy(dx: -r * 0.22, dy: -r * 0.22)
            let k = min(size.width / box.width, size.height / box.height)
            ctx.translateBy(x: size.width / 2, y: size.height / 2)
            ctx.scaleBy(x: k, y: k)
            ctx.translateBy(x: -box.midX, y: -box.midY)
            for pts in shapes {
                var path = Path()
                path.addLines(pts)
                path.closeSubpath()
                ctx.fill(path, with: .foreground)
            }
            ctx.stroke(Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)), with: .foreground, lineWidth: r * 0.38)
        }
        .frame(width: 22, height: 22)
    }
}

struct CarryButton: View {
    @Bindable var chrome: Chrome
    var body: some View {
        let last = chrome.laterBoards.isEmpty
        Menu {
            Button("Every later board") { chrome.carryForward() }
            Button("Next board") { chrome.editor.carry(to: Array(chrome.laterBoards.prefix(1))) }
            Button("Choose boards…") { chrome.chooseCarry() }
        } label: {
            Drawing("<rect x=\"3\" y=\"6\" width=\"9\" height=\"12\" rx=\"1.6\"/><path d=\"M15 12h6M18.4 9l3 3-3 3\"/>", 24, 24, line: 1.8, scale: 0.92)
                .foregroundStyle(Color.soft).frame(width: 32, height: 34)
                .opacity(last ? 0.32 : 1)
        } primaryAction: { chrome.carryForward() }
        .disabled(last)
        .accessibilityLabel("Carry to every later board")
    }
}

struct StyleTabs: View {
    @Bindable var chrome: Chrome
    var showsColor = true
    var narrow = false
    private var e: Editor { chrome.editor }

    var body: some View {
        let tabs = chrome.styleTabs
        if let tab = tabs.first(where: { $0.id == chrome.styleTab }) ?? tabs.first {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(tabs) { t in
                        let on = t.id == tab.id
                        Button { chrome.styleTab = t.id } label: {
                            Text(t.label).text(13, on ? .semibold : .regular, on ? .ink : .soft)
                                .frame(maxWidth: .infinity).frame(height: 40)
                                .overlay(alignment: .bottom) { if on { Rectangle().fill(Color.action).frame(height: 2) } }
                        }
                        .buttonStyle(.press)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                    if showsColor { ColorButton(chrome: chrome, width: 52) }
                }
                .overlay(alignment: .bottom) { Rectangle().fill(Color.rule).frame(height: 1) }
                let row = narrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                row {
                    if !tab.choices.isEmpty { HStack(spacing: 2) { ForEach(tab.choices) { choice($0) } } }
                    if let s = tab.slide { slide(s, id: tab.id) } else { Spacer() }
                    if tab.reset {
                        Button { chrome.resetArrow() } label: {
                            Drawing("<path d=\"M5 12a7 7 0 1 0 2.3-5.2\"/><path d=\"M4.6 3.8v3.6h3.6\"/>", 24, 24, line: 1.8, scale: 0.92)
                                .foregroundStyle(Color.soft).frame(width: 32, height: 34)
                        }
                        .buttonStyle(.press)
                        .accessibilityLabel("Back to the default arrow")
                    }
                    if !e.selection.isEmpty { CarryButton(chrome: chrome) }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, narrow ? 10 : 0)
                .frame(height: narrow ? nil : 66)
            }
        }
    }

    private func choice(_ c: Chrome.Choice) -> some View {
        Button(action: c.run) {
            Group {
                switch c.art {
                case .arrow(let dash, let head): ArrowArt(dash: dash, head: head, color: inkHex, width: 38)
                case .border(let dashed):
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(Color.ink, style: StrokeStyle(lineWidth: 2.4, dash: dashed ? [4, 3] : []))
                        .frame(width: 24, height: 18)
                case .letter(let bold): Text("A").text(20, bold ? .bold : .regular)
                }
            }
            .frame(width: 44, height: 38)
            .background {
                if c.on { RoundedRectangle(cornerRadius: 10).fill(Color.lit).shadow(color: .black.opacity(0.14), radius: 1, y: 1) }
            }
        }
        .buttonStyle(.press)
        .accessibilityLabel(c.title)
        .accessibilityAddTraits(c.on ? .isSelected : [])
    }
    @Environment(\.colorScheme) private var scheme
    private var inkHex: String { scheme == .dark ? "#f5f5f7" : "#111111" }

    private func slide(_ s: Chrome.Slide, id: String) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(s.low).text(12, .regular, .soft)
                Spacer()
                if let unit = s.unit {
                    Field(placeholder: "", value: "\(Int(s.value.rounded()))", limit: 3) { v in
                        if let n = Double(v) { s.set(n.clamped(s.range.lowerBound, s.range.upperBound)) }
                    }
                    .keyboardType(.numbersAndPunctuation)
                    .multilineTextAlignment(.trailing)
                    .text(12, .medium, .action)
                    .frame(width: 34)
                    .accessibilityLabel("Text size")
                    Text(unit).text(12, .regular, .soft)
                } else { Text(s.high).text(12, .regular, .soft) }
            }
            Rail(label: "\(s.low) to \(s.high)", range: s.range, step: s.step, value: s.value,
                 began: e.beginGesture, ended: e.endGesture, set: s.set)
                .id("\(id)\(e.selection)")
        }
    }
}

struct NodeControls: View {
    @Bindable var editor: Editor
    var body: some View {
        let path = editor.nodePath
        let i = editor.nodeIndex.flatMap { n in path.flatMap { $0.nodes.indices.contains(n) ? n : nil } }
        HStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach([NodeCurve.corner, .smooth, .round, .free], id: \.self) { curve in
                    let on = i.map { path!.nodes[$0].c == curve } ?? false
                    Button {
                        if let i { editor.changeNodes { nodes, closed in nodes.setCurve(curve, at: i, closed: closed) } }
                    } label: {
                        Icon(name: "ui.node\(curve.rawValue.capitalized)", size: 20).frame(width: 40, height: 32)
                            .background { if on { RoundedRectangle(cornerRadius: 8).fill(Color.lit) } }
                    }
                    .buttonStyle(.press)
                    .disabled(i == nil)
                    .accessibilityLabel("\(curve.rawValue) node")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(2)
            .background(Color.track, in: RoundedRectangle(cornerRadius: 10))
            Button { editor.removeNode() } label: { Icon(name: "ui.minus", size: 18, line: 1.8).frame(width: 34, height: 34) }
                .buttonStyle(.press).disabled(!editor.canRemoveNode).accessibilityLabel("Remove node")
            Text(i.map { "Node \($0 + 1) of \(path!.nodes.count)" } ?? "Tap a node, or double tap the line to add one.")
                .text(12.5, .regular, .soft).lineLimit(2)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.ink)
        .padding(.horizontal, 12)
        .frame(minHeight: 60)
    }
}

// MARK: text

/// What the next label will look like.
struct TextPanel: View {
    @Bindable var editor: Editor
    private static let colors = ["#111111", "#ffffff", "#e02020", "#1e2f6f"]
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                Segments(options: [(true, "Bold"), (false, "Light")], value: editor.defaults.text.bold) { editor.defaults.text.bold = $0 }
                Swatches(colors: Self.colors, value: editor.defaults.text.color) { editor.defaults.text.color = $0 }
                Segments(options: [(16.0, "S"), (22, "M"), (30, "L")], value: editor.defaults.text.size) { editor.defaults.text.size = $0 }
                Text("Tap the board to write.").text(12.5, .regular, .soft)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
        }
        .scrollIndicators(.hidden)
    }
}

struct Swatches: View {
    var colors: [String]
    var value: String
    var pick: (String) -> Void
    var body: some View {
        HStack(spacing: 8) {
            ForEach(colors, id: \.self) { hex in
                let on = normalizeHex(value) == hex
                Button { pick(hex) } label: {
                    Circle().fill(Color(hex: hex))
                        .overlay { Circle().strokeBorder(Color.ink.opacity(0.35), lineWidth: 1) }
                        .frame(width: 24, height: 24)
                        .overlay { if on { Circle().stroke(Color.action, lineWidth: 2.5).frame(width: 30, height: 30) } }
                        .frame(width: 30, height: 34)
                }
                .buttonStyle(.press)
                .accessibilityLabel(hex)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

// MARK: slides

struct SlidesPanel: View {
    @Bindable var chrome: Chrome
    var vertical = false
    private var e: Editor { chrome.editor }

    var body: some View {
        let p = e.project, stills = p.stills
        let open = e.frame?.current ?? e.at
        ScrollViewReader { proxy in
            ScrollView(vertical ? .vertical : .horizontal) {
                let layout = vertical ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
                layout {
                    ForEach(Array(stills.enumerated()), id: \.offset) { n, steps in
                        if n > 0 { link(steps.lowerBound - 1) }
                        slide(steps, open: open).id(steps.lowerBound)
                    }
                    Button { chrome.sheet = .addBoard(after: e.at) } label: {
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(Color.pill, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            .overlay { Icon(name: "ui.plus", size: 18, line: 1.6).foregroundStyle(Color.soft) }
                            .frame(width: width, height: width * 3165 / 4096)
                    }
                    .buttonStyle(.press)
                    .accessibilityLabel(e.scene.style.live ? "Add still" : "Add board")
                }
                .padding(.vertical, 10).padding(.horizontal, 12)
            }
            .scrollIndicators(.hidden)
            .onAppear { jump(proxy, open) }
            .onChange(of: open) { _, now in withAnimation(.push) { jump(proxy, now) } }
        }
        .frame(height: vertical ? nil : width * 3165 / 4096 + 34)
    }
    private var width: Double { vertical ? 132 : 72 }
    private func jump(_ proxy: ScrollViewProxy, _ at: Int) {
        if let still = e.project.stills.first(where: { $0.contains(at) }) { proxy.scrollTo(still.lowerBound, anchor: .center) }
    }

    private func slide(_ steps: ClosedRange<Int>, open: Int) -> some View {
        let on = steps.contains(open), shown = on ? open : steps.lowerBound
        let board = e.project.boards[shown]
        return VStack(spacing: 5) {
            Button { e.open(board: shown) } label: {
                Thumb(board: board, scene: shown == e.at ? e.scene : nil)
                    .frame(width: width)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(on ? Color.ink : .rule, lineWidth: on ? 2 : 1) }
            }
            .buttonStyle(.press)
            .accessibilityLabel(e.project.title(shown))
            .accessibilityAddTraits(on ? .isSelected : [])
            .contextMenu {
                Button("Duplicate") { e.addBoard(after: shown) }
                if e.project.boards.count > 1 { Button("Delete", role: .destructive) { e.removeBoard(shown) } }
            }
            HStack(spacing: 4) {
                ForEach(Array(steps), id: \.self) { i in
                    Button { e.open(board: i) } label: {
                        Circle().fill(i == open ? Color.ink : .pill).frame(width: 5, height: 5).padding(3)
                    }
                    .buttonStyle(.press).accessibilityLabel("Step \(i - steps.lowerBound + 1)")
                }
            }
        }
    }

    private func link(_ i: Int) -> some View {
        Button { chrome.sheet = .transition(i) } label: {
            LinkLabel(project: e.project, index: i)
                .background(chrome.sheet == .transition(i) ? Color.lit : Color.clear, in: Capsule())
        }
        .buttonStyle(.press)
        .frame(height: vertical ? 24 : width * 3165 / 4096)
        .accessibilityLabel("Transition to board \(i + 2)")
    }
}

struct LinkLabel: View {
    var project: Project
    var index: Int
    var body: some View {
        let link = project.boards[index].link
        let style = link.shownStyle(project.boards[index].scene, project.boards[index + 1].scene)
        HStack(spacing: 4) {
            Text(style == .move ? "→" : style == .dissolve ? "◐" : "|")
            if style != .cut { Text("\((link.dur / 1000).formatted(.number.precision(.fractionLength(0...1))))s") }
            else { Text("Cut") }
        }
        .text(11, .semibold, .soft)
        .padding(.horizontal, 9).frame(height: 24)
        .overlay { Capsule().strokeBorder(Color.pill) }
    }
}

// MARK: quick settings

struct QuickSettings: View {
    @Bindable var chrome: Chrome
    var examples = true
    private var e: Editor { chrome.editor }

    var body: some View {
        if let page = chrome.appearance {
            AppearancePanel(chrome: chrome, page: page)
        } else {
            ScrollView {
                VStack(spacing: 6) {
                    Card {
                        row("Appearance", e.scene.look.isDefault ? "Board default" : "Styled", first: true) {
                            withAnimation(.push) { chrome.appearance = .home }
                        }
                        row("Teams", teams) { chrome.sheet = .teams }
                        row("Background", e.scene.style.label) { chrome.settings = .pitch }
                        Row(title: "Scoreboard", height: 38, action: { e.apply { $0.match.showScoreboard.toggle() } }) {
                            Text(e.scene.match.showScoreboard ? "On" : "Off").text(14, .regular, .soft)
                        }
                        row("Board settings", "") { chrome.sheet = .boardSettings }
                        size("Players", .player) {
                            ColorDot(hex: e.defaults.playerColor, size: max(6, e.size(.player) * 2 * scale), ring: max(1.5, e.size(.player) * 0.38 * scale))
                        }
                        size("Names", .name) { Text("Vitinha").text(max(6, e.size(.name) * scale), .bold) }
                        size("Labels", .text) { Text("Half-space").text(max(6, e.size(.text) * scale), .bold) }
                        Row(title: "Save styles as default", color: .action, weight: .semibold, height: 38, action: { e.saveStyles() }) {}
                        Row(title: "Reset", color: .soft, height: 38, action: { e.resetStyles() }) {}
                    }
                    Card { row("More settings", "", first: true) { chrome.settings = .home } }
                }
                .padding(EdgeInsets(top: 8, leading: 12, bottom: 10, trailing: 12))
            }
            .scrollIndicators(.hidden)
        }
    }
    private var scale: Double { min(1.2, e.viewport.scale * e.scene.style.k) }
    private var teams: String {
        let names = [TeamSide.home, .away].compactMap { e.team($0)?.code }
        return names.isEmpty ? "Not set" : names.joined(separator: " v ")
    }
    private func row(_ title: String, _ value: String, first: Bool = false, _ run: @escaping () -> Void) -> some View {
        Row(title, value: value, height: 38, first: first, action: run)
    }
    private func size(_ title: String, _ kind: Editor.SizeKind, @ViewBuilder example: () -> some View) -> some View {
        Row(title: title, height: 44) {
            if examples { example().lineLimit(1).frame(maxWidth: 110, maxHeight: 40, alignment: .trailing).clipped() }
            Stepped(label: title, value: "\(Int(e.size(kind).rounded()))") { e.setSize(kind, e.size(kind) + $0) }
        }
    }
}

struct AppearancePanel: View {
    @Bindable var chrome: Chrome
    var page: Chrome.AppearancePage
    @State private var group = "type"
    private var e: Editor { chrome.editor }
    private static let groups = [("type", "Type"), ("player", "Players"), ("marker", "Live"), ("arrow", "Arrows"), ("zone", "Zones"), ("text", "Labels")]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    withAnimation(.push) { chrome.appearance = page == .font ? .home : nil }
                } label: {
                    HStack(spacing: 4) { Icon(name: "chevron-left", size: 16); Text("Back") }.text(14, .regular, .soft).frame(height: 36)
                }
                .buttonStyle(.press)
                Spacer()
                Text(page == .font ? "Font" : "Appearance").text(14.5, .semibold)
                Spacer()
                Button("Reset") { e.apply { $0.look = Look() } }
                    .buttonStyle(.press).text(14, .regular, .action)
                    .disabled(e.scene.look.isDefault).opacity(page == .font ? 0 : 1)
            }
            .padding(.horizontal, 14)
            ScrollView {
                Group { if page == .font { fonts } else { home } }
                    .padding(EdgeInsets(top: 4, leading: 12, bottom: 10, trailing: 12))
            }
            .scrollIndicators(.hidden)
        }
    }

    private var home: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal) {
                Segments(options: Self.groups, value: group) { group = $0 }
            }
            .scrollIndicators(.hidden)
            Card {
                ForEach(Array(Look.properties.filter { $0.group == group }.enumerated()), id: \.element.id) { i, prop in
                    property(prop, first: i == 0)
                }
            }
        }
    }

    @ViewBuilder private func property(_ prop: Look.Property, first: Bool) -> some View {
        let label = prop.label.replacingOccurrences(of: "colour", with: "color")
        switch prop.spec {
        case .font:
            Row(label, value: BoardFont.label(e.scene.look.str("font")), height: 44, first: first) {
                withAnimation(.push) { chrome.appearance = .font }
            }
        case .number(let range, let step, _):
            Row(title: label, height: 44, first: first) {
                Rail(label: label, range: range, step: step, value: e.scene.look.num(prop.key),
                     began: e.beginGesture, ended: e.endGesture) { chrome.setLook(prop.key, .num($0)) }
                    .frame(minWidth: 90, maxWidth: 170)
                Text(e.scene.look.num(prop.key).formatted(.number.precision(.fractionLength(0...2))))
                    .text(13, .regular, .soft).monospacedDigit().frame(width: 34, alignment: .trailing)
            }
        case .color, .autoColor:
            let raw = e.scene.look.str(prop.key)
            let shown = prop.key == "player.nameColor" ? e.scene.look.nameColor(dark: e.scene.isDark) : raw
            Row(title: label, height: 44, first: first) {
                if case .autoColor = prop.spec, raw != "auto" {
                    Button("Automatic") { chrome.setLook(prop.key, .str("auto")) }.buttonStyle(.press).text(13, .regular, .action)
                }
                if raw == "auto" { Text("Automatic").text(13, .regular, .soft) }
                ColorPicker(label, selection: Binding(
                    get: { Color(hex: shown == "auto" ? "#ffffff" : shown) },
                    set: { chrome.setLook(prop.key, .str(UIColor($0).hexString)) }), supportsOpacity: false)
                    .labelsHidden()
            }
        case .choice(let all, _):
            Row(title: label, height: 44, first: first) {
                Segments(options: all.map { ($0, $0.capitalized) }, value: e.scene.look.str(prop.key)) {
                    chrome.setLook(prop.key, .str($0))
                }
            }
        }
    }

    private var fonts: some View {
        Card {
            ForEach(Array(BoardFont.all.enumerated()), id: \.element.id) { i, f in
                Row(title: f.label, height: 44, first: i == 0, action: { chrome.setLook("font", .str(f.id)) }) {
                    Text("Vitinha 10").font(Font(BoardFont.font(f.id, size: 15, bold: true))).foregroundStyle(Color.soft)
                    if e.scene.look.str("font") == f.id { Icon(name: "check", size: 18).foregroundStyle(Color.action) }
                }
            }
        }
    }
}

extension UIColor {
    var hexString: String {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        getRed(&r, green: &g, blue: &b, alpha: &a)
        func n(_ v: CGFloat) -> Int { Int((Double(v).clamped(0, 1) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", n(r), n(g), n(b))
    }
}

// MARK: colour picker

struct ColorSheet: View {
    @Bindable var chrome: Chrome
    @State private var custom = false
    @State private var hue = 0.0
    @State private var dragging = false

    private static let blocks: [(row: Int, x: Double, cells: [String])] = [
        (0, 34, ["#8c1111", "#d1442a", "#d1832a", "#e2bc3c"]), (1, 49, ["#ef2b23", "#ef913f", "#eddb52", "#f5f193"]),
        (0, 224, ["#0d1170", "#d9b3f2", "#e8a0ef", "#6d2f9c", "#b12aa5"]), (1, 239, ["#4a6ee0", "#efaebb", "#8f2fb0", "#f03bd1"]),
        (2, 34, ["#d9f2a6", "#93b756", "#2f6b36", "#4f9490", "#b3e6f5"]), (3, 49, ["#b5e63d", "#47ab5c", "#93f2c2", "#4aa6cf", "#8d93f2"]),
        (2, 224, ["#000000", "#ffffff", "#e2d3c2", "#c2a184", "#9a7558"]), (3, 239, ["#a8a8a8", "#c99f74", "#8a5c34", "#666666"]),
    ]
    private static let rows: [Double] = [21, 67, 125, 171]

    var body: some View {
        let target = chrome.pickTarget
        let value = normalizeHex(target.get()) ?? "#e02020"
        VStack(alignment: .trailing, spacing: 8) {
            HStack(spacing: 12) {
                Circle().fill(Color(hex: value)).frame(width: 16, height: 16)
                    .overlay { Circle().stroke(.white, lineWidth: 1.5) }
                Button { close() } label: {
                    Icon(name: "chevron-down", size: 18).foregroundStyle(.white).frame(width: 30, height: 28)
                }
                .buttonStyle(.press).accessibilityLabel("Close color picker")
            }
            .padding(.leading, 14).padding(.trailing, 6)
            .frame(height: 28)
            .background(Color(hex: "#333333"), in: Capsule())
            .padding(.trailing, 12)

            VStack(spacing: 0) {
                HStack(spacing: 24) {
                    tab("Custom", true)
                    tab("Swatches", false)
                }
                .frame(height: 38)
                if custom { wheel(value, target.set) } else { swatches(value, target.set) }
                HStack {
                    HexField(value: value, set: target.set)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .frame(height: 34)
            }
            .frame(height: 264, alignment: .top)
            .frame(maxWidth: .infinity)
            .background { Color(hex: "#333333").ignoresSafeArea(edges: .bottom) }
        }
        .onAppear { hue = UIColor(hex: value).hsb.h }
        .onDisappear(perform: endDrag)
    }

    /// Each drag on the wheel is one undo step.
    private func endDrag() {
        if dragging { dragging = false; chrome.editor.endGesture() }
    }

    private func close() {
        withAnimation(.drawer) { chrome.picking = false; chrome.pickerOverride = nil }
    }

    private func tab(_ title: String, _ on: Bool) -> some View {
        Button(title) { custom = on }.buttonStyle(.press)
            .font(.system(size: 16, weight: custom == on ? .semibold : .regular))
            .foregroundStyle(custom == on ? .white : Color(hex: "#9e9e9e"))
            .frame(height: 38)
            .accessibilityAddTraits(custom == on ? .isSelected : [])
    }

    private func swatches(_ value: String, _ set: @escaping (String) -> Void) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Self.blocks, id: \.cells[0]) { block in
                ForEach(Array(block.cells.enumerated()), id: \.element) { i, hex in
                    Button { set(hex) } label: {
                        Circle().fill(Color(hex: hex)).frame(width: 22, height: 22)
                            .overlay { if value == hex { Circle().stroke(.white, lineWidth: 1.5).frame(width: 27, height: 27) } }
                            .frame(width: 30, height: 40)
                    }
                    .buttonStyle(.press)
                    .accessibilityLabel(hex)
                    .accessibilityAddTraits(value == hex ? .isSelected : [])
                    .position(x: block.x + Double(i) * 30, y: Self.rows[block.row])
                }
            }
        }
        .frame(width: 378, height: 192)
    }

    private func wheel(_ value: String, _ set: @escaping (String) -> Void) -> some View {
        let now = UIColor(hex: value).hsb
        let radius = 84.0, inner = 60.0
        // the triangle's corners: the hue, white and black
        let tip = Pt(x: radius, y: radius - inner), white = tip.rotated(120, about: Pt(x: radius, y: radius))
        let black = tip.rotated(240, about: Pt(x: radius, y: radius))
        func emit(_ h: Double, _ s: Double, _ b: Double) {
            set(UIColor(hue: h, saturation: s, brightness: b, alpha: 1).hexString)
        }
        func inside(_ p: Pt) {
            let d = (white.y - black.y) * (tip.x - black.x) + (black.x - white.x) * (tip.y - black.y)
            var a = ((white.y - black.y) * (p.x - black.x) + (black.x - white.x) * (p.y - black.y)) / d
            var b = ((black.y - tip.y) * (p.x - black.x) + (tip.x - black.x) * (p.y - black.y)) / d
            var c = 1 - a - b
            (a, b, c) = (max(0, a), max(0, b), max(0, c))
            let sum = a + b + c
            let bright = (a + b) / sum
            emit(hue, bright > 0 ? a / (a + b) : 0, bright)
        }
        let spot = tip * (now.s * now.b) + white * ((1 - now.s) * now.b) + black * (1 - now.b)
        return ZStack {
            Circle().strokeBorder(AngularGradient(
                colors: stride(from: 0.0, through: 1, by: 1.0 / 12).map { Color(hue: $0, saturation: 1, brightness: 1) },
                center: .center, angle: .degrees(-90)), lineWidth: 21)
            Canvas { ctx, _ in
                var path = Path()
                path.addLines([tip, white, black])
                path.closeSubpath()
                ctx.clip(to: path)
                let box = CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2)
                ctx.fill(Path(box), with: .color(.black))
                let top = Color(hue: hue, saturation: 1, brightness: 1), foot = (white + black) * 0.5, foot2 = (tip + black) * 0.5
                ctx.blendMode = .plusLighter
                ctx.fill(Path(box), with: .linearGradient(Gradient(colors: [top, .black]), startPoint: tip, endPoint: foot))
                ctx.fill(Path(box), with: .linearGradient(Gradient(colors: [.white, .black]), startPoint: white, endPoint: foot2))
            }
            Circle().stroke(.white, lineWidth: 2).frame(width: 14, height: 14)
                .position(Pt(x: radius, y: 10.5).rotated(hue * 360, about: Pt(x: radius, y: radius)))
            Circle().stroke(.white, lineWidth: 2).frame(width: 12, height: 12).position(spot)
        }
        .frame(width: radius * 2, height: radius * 2)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { g in
            if !dragging { dragging = true; chrome.editor.beginGesture() }
            let centre = Pt(x: radius, y: radius)
            if g.startLocation.distance(centre) > inner {
                let p = g.location - centre
                hue = ((atan2(p.y, p.x) * 180 / .pi + 90).turn360) / 360
                emit(hue, max(now.s, 0.05), max(now.b, 0.05))
            } else { inside(g.location) }
        }.onEnded { _ in endDrag() })
        .frame(height: 192)
        .accessibilityElement()
        .accessibilityLabel("Hue")
        .accessibilityValue("\(Int(hue * 360)) degrees")
        .accessibilityAdjustableAction { way in
            hue = ((hue * 360 + (way == .increment ? 10 : -10)).turn360) / 360
            emit(hue, max(now.s, 0.05), max(now.b, 0.05))
        }
    }
}

struct HexField: View {
    var value: String
    var set: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        TextField("", text: $text)
            .focused($focused)
            .font(.system(size: 15)).foregroundStyle(.white)
            .textInputAutocapitalization(.characters).autocorrectionDisabled()
            .submitLabel(.done)
            .frame(width: 100, height: 34)
            .accessibilityLabel("Hex color")
            .onAppear { text = value.uppercased() }
            .onChange(of: value) { _, now in if !focused { text = now.uppercased() } }
            .onChange(of: focused) { _, now in
                guard !now else { return }
                if let hex = normalizeHex(text) { set(hex) }
                text = (normalizeHex(text) ?? value).uppercased()
            }
    }
}

extension UIColor {
    var hsb: (h: Double, s: Double, b: Double) {
        var (h, s, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return (Double(h), Double(s), Double(b))
    }
}
