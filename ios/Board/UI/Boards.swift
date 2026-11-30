import SwiftUI

func ago(_ ms: Double) -> String {
    let date = Date(timeIntervalSince1970: ms / 1000)
    let mins = max(0, Int((-date.timeIntervalSinceNow / 60).rounded()))
    if mins < 1 { return "just now" }
    if mins < 60 { return "\(mins) min ago" }
    let hours = Int((Double(mins) / 60).rounded())
    if hours < 24 { return "\(hours) hour\(hours == 1 ? "" : "s") ago" }
    let days = Int((Double(hours) / 24).rounded())
    if days == 1 { return "yesterday" }
    if days < 7 { return "\(days) days ago" }
    let weeks = Int((Double(days) / 7).rounded())
    return weeks < 5 ? "\(weeks) week\(weeks == 1 ? "" : "s") ago" : date.formatted(date: .numeric, time: .omitted)
}

/// Every board in the project, every project, and the boards to carry onto.
struct BoardsScreen: View {
    @Bindable var chrome: Chrome
    @State private var naming: Project?
    @State private var newName = ""
    @State private var deleting: Project?
    private var e: Editor { chrome.editor }
    private var projects: Bool { chrome.boardsShowProjects }

    var body: some View {
        VStack(spacing: 0) {
            head
            ScrollView {
                VStack(spacing: 0) {
                    if projects { projectList } else { boardList }
                }
                .padding(EdgeInsets(top: 12, leading: 12, bottom: 20, trailing: 12))
                .frame(maxWidth: 904).frame(maxWidth: .infinity)
            }
            foot
        }
        .background(Color.page.ignoresSafeArea(edges: [.bottom, .horizontal]))
        .alert("Project name", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } }), presenting: naming) { p in
            TextField(Project.untitled, text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Save") { e.renameProject(p.id, newName) }
        }
        .confirmationDialog("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { p in
            Button("Delete project", role: .destructive) { e.deleteProject(p.id) }
        } message: { p in
            Text("Its \(p.boards.count) board\(p.boards.count == 1 ? "" : "s") will be deleted from this device.")
        }
    }

    private func rename(_ p: Project) {
        newName = p.name == Project.untitled ? "" : p.name
        naming = p
    }

    // MARK: the heading

    private var head: some View {
        HStack(spacing: 10) {
            if let targets = chrome.carryTargets {
                let n = e.selection.isEmpty ? e.scene.objects.count : e.selection.count
                VStack(alignment: .leading, spacing: 2) {
                    Text("Carry \(n) object\(n == 1 ? "" : "s") onto later boards").text(14.5, .semibold)
                    Text("\(targets.count) of \(chrome.laterBoards.count) boards").text(12, .regular, .soft)
                }
                Spacer()
                Button("Select all") { chrome.carryTargets = Set(chrome.laterBoards) }
                Button("Clear") { chrome.carryTargets = [] }.disabled(targets.isEmpty)
            } else {
                if !projects {
                    Button { withAnimation(.push) { chrome.boardsShowProjects = true } } label: {
                        HStack(spacing: 3) { Icon(name: "chevron-left", size: 16); Text("Projects") }
                    }
                }
                Spacer(minLength: 4)
                if projects { Text("Projects").text(15, .semibold).accessibilityAddTraits(.isHeader) } else {
                    Button { rename(e.project) } label: { Text(e.project.name).text(15, .semibold).lineLimit(1) }
                        .accessibilityHint("Rename this project")
                }
                Spacer(minLength: 4)
                Button("Done") { chrome.closeBoards() }.accessibilityIdentifier("boards-done")
            }
        }
        .buttonStyle(.press)
        .text(13.5, .regular, .soft)
        .padding(.horizontal, 14)
        .frame(minHeight: 48)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.rule).frame(height: 1) }
    }

    private var foot: some View {
        HStack(spacing: 10) {
            if let targets = chrome.carryTargets {
                Button("Cancel") { chrome.closeBoards() }
                Spacer()
                Button("Carry to \(targets.count) board\(targets.count == 1 ? "" : "s")") {
                    e.carry(to: chrome.laterBoards.filter(targets.contains))
                    chrome.closeBoards()
                }
                .disabled(targets.isEmpty).foregroundStyle(Color.action)
            } else if projects {
                Button {
                    e.newProject()
                    withAnimation(.push) { chrome.boardsShowProjects = false }
                } label: { label("plus", "New project") }
                Spacer()
                Text("\(e.library.projects.count) local").text(11, .regular, .soft)
            } else {
                Button { chrome.sheet = .addBoard(after: e.project.boards.count - 1) } label: { label("plus", "Add board") }
                Spacer()
                Button {
                    if e.project.boards.count < 2 { e.show("A project needs two boards to animate.") } else { chrome.watching = true }
                } label: { label("player-play", "View animation") }
                    .opacity(e.project.boards.count < 2 ? 0.42 : 1)
            }
        }
        .buttonStyle(Press(off: 0.42))
        .font(.system(size: 14, weight: .medium))
        .padding(.horizontal, 16)
        .frame(height: 52)
        .topRule()
    }
    private func label(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 6) { Icon(name: icon, size: 16); Text(text) }.foregroundStyle(Color.ink).frame(height: 44)
    }

    // MARK: boards

    @ViewBuilder private var boardList: some View {
        let p = e.project
        ForEach(Array(p.boards.enumerated()), id: \.element.id) { i, board in
            card(p, i, board)
            if i < p.boards.count - 1, chrome.carryTargets == nil { link(p, i) } else { Color.clear.frame(height: 8) }
        }
    }

    private func card(_ p: Project, _ i: Int, _ board: Board) -> some View {
        let on = i == e.at, carrying = chrome.carryTargets != nil
        let can = chrome.laterBoards.contains(board.id), picked = chrome.carryTargets?.contains(board.id) ?? false
        let note = board.noteBody.replacingOccurrences(of: #"(?m)^\s*([-*+]|\d+[.)])\s+|[#*_`>]"#, with: "", options: .regularExpression).trimmed
        return HStack(spacing: 9) {
            Button {
                if carrying {
                    if picked { chrome.carryTargets?.remove(board.id) } else { chrome.carryTargets?.insert(board.id) }
                } else {
                    e.open(board: i)
                    chrome.closeBoards()
                }
            } label: {
                HStack(spacing: 9) {
                    Text(p.label(i)).font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(on ? Color.page : Color.soft)
                        .frame(width: 24, height: 24)
                        .background(on ? Color.ink : Color.track, in: Circle())
                    Thumb(board: board, scene: on ? e.scene : nil)
                        .frame(width: 118)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.rule) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(p.title(i)).text(13.5, .semibold).lineLimit(1)
                        Text(note.isEmpty ? "No note" : note).text(12, .regular, .soft).italic(note.isEmpty).lineLimit(3)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.press)
            .disabled(carrying && !can)
            .accessibilityLabel("\(p.title(i)), board \(i + 1) of \(p.boards.count)")
            .accessibilityAddTraits((carrying ? picked : on) ? .isSelected : [])
            if carrying {
                if can {
                    Circle().strokeBorder(picked ? Color.action : .pill, lineWidth: 1.5)
                        .background { if picked { Circle().fill(Color.action) } }
                        .overlay { if picked { Icon(name: "check", size: 14, line: 2.4).foregroundStyle(.white) } }
                        .frame(width: 22, height: 22).allowsHitTesting(false)
                }
            } else {
                VStack(spacing: 2) {
                    tool("chevron-up", "Move up", off: i == 0) { e.moveBoard(from: i, to: i - 1) }
                    tool("chevron-down", "Move down", off: i == p.boards.count - 1) { e.moveBoard(from: i, to: i + 1) }
                    tool("trash", "Delete board", off: p.boards.count < 2) { e.removeBoard(i) }
                }
            }
        }
        .padding(8)
        .background(on ? Color.panel : Color.card, in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(on ? Color.ink : .rule) }
    }

    private func tool(_ icon: String, _ label: String, off: Bool, _ run: @escaping () -> Void) -> some View {
        Button { withAnimation(.push, run) } label: {
            Icon(name: icon, size: 16).foregroundStyle(Color.soft).frame(width: 34, height: 27)
        }
        .buttonStyle(.press).disabled(off).accessibilityLabel(label)
    }

    private func link(_ p: Project, _ i: Int) -> some View {
        HStack(spacing: 6) {
            Button { chrome.sheet = .transition(i) } label: { LinkLabel(project: p, index: i).background(Color.page, in: Capsule()) }
                .accessibilityLabel("Transition to board \(i + 2)")
            if p.boards[i].link.shownStyle(p.boards[i].scene, p.boards[i + 1].scene) != .cut {
                Button { chrome.sheet = .transition(i) } label: { chip { Text(TransitionSheet.name(p.boards[i].link.ease)) } }
                    .accessibilityLabel("Pace")
            }
            Button { chrome.sheet = .addBoard(after: i) } label: { chip { Icon(name: "plus", size: 13) } }
                .accessibilityLabel("Add a board here")
        }
        .buttonStyle(.press)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background { Rectangle().fill(Color.rule).frame(width: 1) }
    }
    private func chip(@ViewBuilder _ content: () -> some View) -> some View {
        content().text(11, .semibold, .soft).padding(.horizontal, 9).frame(height: 24)
            .background(Color.page, in: Capsule())
            .overlay { Capsule().strokeBorder(Color.pill) }
    }

    // MARK: projects

    private var projectList: some View {
        ForEach(e.library.newestFirst) { p in
            let on = p.id == e.library.currentId
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(p.name).text(13.5, .semibold).lineLimit(1)
                    Spacer()
                    Text("\(p.boards.count) · \(ago(p.updated))").text(11, .regular, .soft)
                    Menu {
                        Button("Rename") { rename(p) }
                        Button("Delete", role: .destructive) { deleting = p }.disabled(e.library.projects.count < 2)
                    } label: { Icon(name: "dots", size: 18).foregroundStyle(Color.soft).frame(width: 34, height: 30) }
                        .accessibilityLabel("More for \(p.name)")
                }
                HStack(spacing: 5) {
                    ForEach(p.boards.prefix(6)) { b in
                        Thumb(board: b).frame(maxWidth: 92)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Color.rule) }
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(8)
            .background(on ? Color.panel : Color.card, in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(on ? Color.ink : .rule) }
            .contentShape(Rectangle())
            .onTapGesture {
                e.open(project: p.id)
                withAnimation(.push) { chrome.boardsShowProjects = false }
            }
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: "Open \(p.name)") { e.open(project: p.id); chrome.boardsShowProjects = false }
            .padding(.bottom, 9)
        }
    }
}

// MARK: notes

/// A note's Markdown, set the way the website sets it.
struct NoteText: View {
    var note: String
    var size = 16.0

    private enum Kind { case heading, bullet, number(String), quote, plain }
    private var lines: [(Kind, String)] {
        note.components(separatedBy: "\n").map(\.trimmed).filter { !$0.isEmpty }.map { line in
            func after(_ pattern: String) -> String? {
                line.range(of: pattern, options: .regularExpression).map { String(line[$0.upperBound...]) }
            }
            if let text = after(#"^#{1,6}\s+"#) { return (.heading, text) }
            if let text = after(#"^[-*+]\s+"#) { return (.bullet, text) }
            if let text = after(#"^\d+[.)]\s+"#) { return (.number(String(line.prefix { $0.isNumber }) + "."), text) }
            if let text = after(#"^>\s?"#) { return (.quote, text) }
            return (.plain, line)
        }
    }

    private func styled(_ s: String) -> AttributedString {
        var out = (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
        // only web links open, whatever the note says
        for run in out.runs where run.link != nil && !["http", "https"].contains(run.link?.scheme?.lowercased() ?? "") {
            out[run.range].link = nil
        }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: size * 0.45) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                let text = Text(styled(line.1))
                switch line.0 {
                case .heading: text.text(size * 1.12, .semibold).accessibilityAddTraits(.isHeader)
                case .bullet: HStack(alignment: .firstTextBaseline, spacing: 8) { Text("•"); text }.text(size)
                case .number(let n): HStack(alignment: .firstTextBaseline, spacing: 8) { Text(n).monospacedDigit(); text }.text(size)
                case .quote:
                    text.text(size, .regular, .soft).padding(.leading, 12)
                        .overlay(alignment: .leading) { Rectangle().fill(Color.pill).frame(width: 2) }
                case .plain: text.text(size)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }
}

struct NoteEditor: View {
    @Bindable var editor: Editor
    @State private var text = ""
    @State private var boardId = ""
    @State private var preview = false
    @FocusState private var focused: Bool
    private static let limit = 5000

    var body: some View {
        let words = text.split(whereSeparator: \.isWhitespace).count
        VStack(spacing: 0) {
            HStack {
                Button("Cancel") { editor.editingNote = false }
                Spacer()
                Text("\(text.count) Characters   \(words) Words").text(12, .regular, .soft).lineLimit(1).minimumScaleFactor(0.8)
                Spacer()
                Button("Done") {
                    let note = text
                    let id = boardId
                    editor.editProject { p in
                        if let i = p.boards.firstIndex(where: { $0.id == id }) { p.boards[i].note = note }
                    }
                    editor.editingNote = false
                }
                .fontWeight(.semibold).foregroundStyle(Color.action)
                .accessibilityIdentifier("note-done")
            }
            .buttonStyle(.press).font(.system(size: 15)).foregroundStyle(Color.soft)
            .padding(.horizontal, 16).frame(height: 48)
            .overlay(alignment: .bottom) { Rectangle().fill(Color.rule).frame(height: 1) }
            if preview {
                ScrollView { NoteText(note: text).padding(20) }
            } else {
                TextEditor(text: $text)
                    .focused($focused)
                    .font(.system(size: 17))
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 14).padding(.top, 8)
                    .accessibilityIdentifier("note-text")
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text("Write in Markdown…").text(17, .regular, .soft).padding(.horizontal, 19).padding(.top, 16).allowsHitTesting(false)
                        }
                    }
                    .onChange(of: text) { _, now in if now.count > Self.limit { text = String(now.prefix(Self.limit)) } }
            }
            HStack(spacing: 20) {
                Button {
                    text = String((text + "[text](https://)").prefix(Self.limit))
                } label: { HStack(spacing: 6) { Icon(name: "link", size: 17); Text("Link") } }
                    .disabled(preview)
                Button { preview.toggle(); focused = !preview } label: {
                    HStack(spacing: 6) { Icon(name: preview ? "pencil" : "file-text", size: 17); Text(preview ? "Edit" : "Preview") }
                }
                Spacer()
            }
            .buttonStyle(.press).text(14, .medium, .soft)
            .padding(.horizontal, 16).frame(height: 46).topRule()
        }
        .frame(maxWidth: 820).frame(maxWidth: .infinity)
        .background(Color.page.ignoresSafeArea())
        .onAppear { text = editor.board.note; boardId = editor.board.id; focused = true }
    }
}

// MARK: the player

struct AnimationPlayer: View {
    @Bindable var editor: Editor
    @State private var project: Project?
    @State private var ms = 0.0
    @State private var loop: DisplayLoop?
    @State private var drag: Double?
    @State private var open = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ZStack {
            Color.page.ignoresSafeArea()
            if let p = project { player(p) }
        }
        .onAppear { editor.save(); project = editor.project; if !still { play() } }
        .onDisappear(perform: stop)
    }

    private func player(_ p: Project) -> some View {
        let f = p.frame(at: ms), i = f.current, aspect = p.exportAspect
        let notes = p.boards.contains { !$0.note.trimmed.isEmpty }
        return VStack(spacing: 0) {
            GeometryReader { geo in
                let free = geo.size.height - (notes ? max(76, min(136, geo.size.height * 0.17)) : 0)
                let width = min(geo.size.width, free / aspect)
                VStack(spacing: 0) {
                    FrameView(frame: f, aspect: aspect)
                        .frame(width: width, height: width * aspect)
                        .contentShape(Rectangle())
                        .gesture(scrub(p, width))
                        .accessibilityElement()
                        .accessibilityLabel("Board \(i + 1) of \(p.boards.count), \(p.title(i))")
                    if notes {
                        Button { stop(); open = true } label: {
                            Group {
                                if p.boards[i].note.trimmed.isEmpty { Text("No notes on this board.").text(15, .regular, .soft) }
                                else { NoteText(note: p.boards[i].note, size: 15).allowsHitTesting(false) }
                            }
                            .padding(16)
                            .frame(width: width, alignment: .topLeading)
                            .frame(maxHeight: .infinity, alignment: .topLeading)
                            .clipped()
                            .opacity(f.noteAlpha)
                        }
                        .buttonStyle(.press)
                        .accessibilityHint("Open the note")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: notes ? .top : .center)
            }
            bar(p, i)
        }
        .sheet(isPresented: $open) {
            BottomSheet(title: "Board \(i + 1) of \(p.boards.count)") {
                if p.boards[i].note.trimmed.isEmpty { Text("No notes on this board.").text(15, .regular, .soft) }
                else { NoteText(note: p.boards[i].note) }
            }
        }
    }

    private func bar(_ p: Project, _ i: Int) -> some View {
        HStack(spacing: 8) {
            button("chevron-left", "Previous board", off: i == 0) { go(p, i - 1) }
            button(loop == nil ? "player-play" : "player-pause", loop == nil ? "Play" : "Pause") { loop == nil ? play() : stop() }
            button("chevron-right", "Next board", off: i == p.boards.count - 1) { go(p, i + 1) }
            HStack(spacing: 5) {
                ForEach(p.boards.indices, id: \.self) { n in
                    Capsule().fill(n <= i ? Color.ink : .pill).frame(height: 4).frame(maxWidth: 26)
                        .contentShape(Rectangle().inset(by: -10))
                        .onTapGesture { go(p, n) }
                }
            }
            .accessibilityHidden(true)
            Text(p.title(i)).text(13, .medium).lineLimit(1)
            Spacer(minLength: 0)
            Text("\(i + 1) / \(p.boards.count)").text(12, .regular, .soft).monospacedDigit().fixedSize()
            Button("Close") { dismiss() }.buttonStyle(.press).text(14, .medium, .action).fixedSize()
                .frame(height: 44).accessibilityIdentifier("player-close")
        }
        .padding(.horizontal, 12).frame(height: 52)
        .background(Color.panel.ignoresSafeArea(edges: [.bottom, .horizontal]))
        .topRule()
    }

    private func button(_ icon: String, _ label: String, off: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Icon(name: icon, size: 20).frame(width: 34, height: 44) }
            .buttonStyle(.press).foregroundStyle(Color.ink).disabled(off).accessibilityLabel(label)
    }

    /// When a board is first still on screen.
    private func start(_ p: Project, _ i: Int) -> Double {
        Double(i) * Project.hold + p.boards[..<i].reduce(0) { $0 + $1.link.dur }
    }

    private func go(_ p: Project, _ i: Int) {
        guard p.boards.indices.contains(i) else { return }
        run(to: start(p, i), over: 0.42)
    }

    /// Slide the film to a moment, easing out.
    private func run(to end: Double, over seconds: Double) {
        stop()
        guard !still else { ms = end; return }
        let from = ms
        loop = DisplayLoop { t in
            let part = min(1, t / 1000 / seconds)
            ms = from + (end - from) * (1 - pow(1 - part, 3))
            if part == 1 { stop() }
        }
    }

    private func play() {
        guard let p = project else { return }
        stop()
        let from = ms >= p.duration - 1 ? 0 : ms
        loop = DisplayLoop { t in
            ms = min(p.duration, from + t)
            if ms >= p.duration { stop() }
        }
    }

    private func stop() { loop?.stop(); loop = nil }

    /// A drag across the board moves through the project, one board a width.
    private func scrub(_ p: Project, _ width: Double) -> some Gesture {
        func place(_ i: Double) -> Double {
            let n = min(Int(i), p.boards.count - 1), part = i - Double(n)
            guard part > 0, n < p.boards.count - 1 else { return start(p, n) }
            return start(p, n) + Project.hold + part * p.boards[n].link.dur
        }
        func moved(_ x: Double) -> Double { ((drag ?? 0) - x / width).clamped(0, Double(p.boards.count - 1)) }
        return DragGesture(minimumDistance: 8)
            .onChanged { g in
                if drag == nil { stop(); drag = Double(p.frame(at: ms).current) }
                ms = place(moved(g.translation.width))
            }
            .onEnded { g in
                let from = drag ?? 0
                let aim = moved(g.predictedEndTranslation.width).rounded().clamped(from - 1, from + 1)
                drag = nil
                run(to: start(p, Int(aim.clamped(0, Double(p.boards.count - 1)))), over: 0.35)
            }
    }
}
