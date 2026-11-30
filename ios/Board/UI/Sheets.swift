import SwiftUI

/// A sheet only as tall as what is in it, with its name and a way out.
struct BottomSheet<Content: View>: View {
    var title: String
    var close = "Close"
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss
    @State private var height = 320.0

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).text(17, .semibold).lineLimit(1).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(close) { dismiss() }.buttonStyle(.press).text(15, .medium, .action).frame(height: 44)
            }
            .padding(.horizontal, 18).padding(.top, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) { content }
                    .padding(EdgeInsets(top: 4, leading: 18, bottom: 18, trailing: 18))
                    .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color.settingsPage.ignoresSafeArea())
        .presentationDetents([.height(min(height, 760) + 54)])
        .presentationCornerRadius(18)
    }
}

/// One thing a sheet can do, and what it means.
struct Option: View {
    var icon: String?
    var title: String
    var note = ""
    var chosen: Bool?
    var chevron = false
    var run: () -> Void
    var body: some View {
        Button(action: run) {
            HStack(spacing: 12) {
                if let icon { Icon(name: icon, size: 21, line: 1.6).foregroundStyle(Color.soft) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).text(15, .semibold)
                    if !note.isEmpty { Text(note).text(13, .regular, .soft).fixedSize(horizontal: false, vertical: true) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if chevron { Icon(name: "chevron-right", size: 16).foregroundStyle(Color.soft) }
                if chosen == true { Icon(name: "check", size: 18).foregroundStyle(Color.action) }
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(chosen == true ? Color.action : .rule) }
        }
        .buttonStyle(.press)
        .accessibilityAddTraits(chosen == true ? .isSelected : [])
    }
}

struct SheetBody: View {
    @Bindable var chrome: Chrome
    var sheet: Sheet
    var body: some View {
        switch sheet {
        case .share: ShareSheet(chrome: chrome)
        case .export: ExportScreen(chrome: chrome)
        case .boardSettings: BoardSettings(editor: chrome.editor)
        case .teams: TeamsSheet(editor: chrome.editor)
        case .addBoard(let after): AddBoard(chrome: chrome, after: after)
        case .transition(let i): TransitionSheet(editor: chrome.editor, index: i)
        case .incoming: IncomingSheet(chrome: chrome)
        }
    }
}

// MARK: share

struct ShareSheet: View {
    @Bindable var chrome: Chrome
    @State private var linking = false
    @State private var scope = Links.Scope.board
    @State private var link: URL?
    @State private var problem = ""
    @State private var copied = false
    private var e: Editor { chrome.editor }

    var body: some View {
        BottomSheet(title: linking ? "Copy link" : "Share") {
            if linking {
                Button { linking = false } label: {
                    HStack(spacing: 4) { Icon(name: "chevron-left", size: 16); Text("Back") }.text(14, .regular, .soft).frame(height: 30)
                }
                .buttonStyle(.press)
                Option(title: "This board", note: boardName, chosen: scope == .board) { scope = .board }
                Option(title: "Whole project", note: "\(n) board\(n == 1 ? "" : "s")", chosen: scope == .project) { scope = .project }
                Text(status).text(13, .regular, .soft).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.updatesFrequently)
                Button {
                    UIPasteboard.general.url = link
                    copied = true
                } label: {
                    Text(copied ? "Copied" : "Copy link").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 44)
                        .background(Color.action, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.press).disabled(link == nil)
            } else {
                Option(icon: "link", title: "Copy link", note: "A copy of this board, or of the whole project", chevron: true) { linking = true }
                Option(icon: "upload", title: "Export…", note: "This board or the project as images, a GIF, or a video", chevron: true) {
                    chrome.sheet = .export
                }
            }
        }
        // a link is made as soon as there is something to make one of
        .task(id: linking ? scope.rawValue : "") {
            guard linking else { return }
            (link, problem, copied) = (nil, "", false)
            e.save()
            do {
                let made: URL
                if scope == .board {
                    let project = Project(boards: [e.board.copy()], name: boardName)
                    made = try await Links.make(.board, name: boardName, project: project)
                } else {
                    made = try await Links.make(.project, name: String(e.project.name.prefix(40)), project: e.project)
                }
                if !Task.isCancelled { link = made }
            } catch {
                guard !Task.isCancelled else { return }
                let found = error as? LinkError
                problem = found?.tooLarge == true && scope == .project
                    ? "This project is too large for a link. Export it as a file instead."
                    : found?.errorDescription ?? "This \(scope.rawValue) could not be linked."
            }
        }
    }

    private var n: Int { e.project.boards.count }
    private var boardName: String {
        let title = e.project.title(e.at)
        return String((e.project.name == Project.untitled ? title : "\(e.project.name) — \(title)").prefix(40)).trimmed
    }
    private var status: String {
        if !problem.isEmpty { return problem }
        if scope == .board {
            return link == nil ? "Making a link for “\(boardName)”…"
                : "Copies “\(boardName)” only. It can be added to a new or existing project. The link expires after 24 hours."
        }
        return link == nil ? "Making a link for all \(n) boards…"
            : "Copies all \(n) board\(n == 1 ? "" : "s") in “\(e.project.name)” as a new project. The link expires after 24 hours."
    }
}

/// The system's share sheet, over whatever is showing.
enum SystemShare {
    @MainActor static func show(_ urls: [URL]) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        guard var top = scene?.keyWindow?.rootViewController else { return }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        let share = UIActivityViewController(activityItems: urls, applicationActivities: nil)
        share.popoverPresentationController?.sourceView = top.view
        share.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
        share.popoverPresentationController?.permittedArrowDirections = []
        top.present(share, animated: true)
    }
}

struct ExportScreen: View {
    private enum Kind { case board, images, gif, video }
    @Bindable var chrome: Chrome
    @Environment(\.dismiss) private var dismiss
    @State private var kind = Kind.board
    @State private var look = ExportLook()
    @State private var notes = true
    @State private var status = ""
    @State private var work: Task<Void, Never>?
    private var e: Editor { chrome.editor }

    var body: some View {
        let project = e.project, n = project.boards.count
        let scene = look.apply(e.scene, sizes: e.sizes)
        VStack(spacing: 0) {
            ZStack {
                Text("Export").text(16, .semibold).accessibilityAddTraits(.isHeader)
                HStack {
                    Button("Cancel") { work?.cancel(); dismiss() }.buttonStyle(.press).text(15, .regular, .soft)
                    Spacer()
                    Button("Export", action: run).buttonStyle(.press).text(15, .semibold, .action).disabled(work != nil)
                        .accessibilityIdentifier("export-run")
                }
            }
            .padding(.horizontal, 18).frame(height: 52)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !status.isEmpty { Text(status).text(14, .medium, .ink).accessibilityAddTraits(.updatesFrequently) }
                    Group {
                        Option(icon: "photo", title: "This board", note: "A PNG of the pitch you have open.", chosen: kind == .board) { kind = .board }
                        Option(icon: "stack", title: "All project images", note: "\(n) PNG\(n == 1 ? "" : "s"), one for every board.", chosen: kind == .images) { kind = .images }
                        Group {
                            Option(icon: "gif", title: "The project as a GIF", note: "Loops the whole move. Drops into a message or a post.", chosen: kind == .gif) { kind = .gif }
                            Option(icon: "movie", title: "The project as a video", note: "Full quality, for slides or a longer edit.", chosen: kind == .video) { kind = .video }
                        }
                        .disabled(n < 2)
                        Text(n < 2 ? "This project has one board, so there is nothing to animate yet."
                            : "The GIF and the video follow the timing on each link.").text(12.5, .regular, .soft)
                        Thumb(board: Board(scene: scene), aspect: boardW / scene.h)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.rule) }
                            .frame(maxWidth: 420, maxHeight: 280).frame(maxWidth: .infinity)
                        Card {
                            Row(title: "Pitch", first: true) {
                                Picker("Pitch", selection: $look.pitch) {
                                    Text("As drawn").tag(String?.none)
                                    ForEach(Pitch.offered) { Text($0.label).tag(String?.some($0.id)) }
                                }
                            }
                            Row(title: "Background") {
                                Picker("Background", selection: $look.paper) {
                                    Text("As drawn").tag(Paper?.none)
                                    ForEach(Paper.allCases) { Text($0.label).tag(Paper?.some($0)) }
                                }
                            }
                            if kind == .gif || kind == .video {
                                Row(title: "Include the note on each board") { Toggle("Include the note on each board", isOn: $notes).labelsHidden() }
                            }
                        }
                        .disabled(!ExportLook.canRestyle(e.scene) && kind == .board)
                        ForEach(hints, id: \.self) { Text($0).text(12.5, .regular, .soft) }
                    }
                    .disabled(work != nil)
                }
                .padding(EdgeInsets(top: 4, leading: 18, bottom: 24, trailing: 18))
            }
        }
        .background(Color.settingsPage.ignoresSafeArea())
        .interactiveDismissDisabled(work != nil)
        .onDisappear { work?.cancel() }
    }

    private var hints: [String] {
        let boards = kind == .board ? [e.scene] : e.project.boards.map(\.scene)
        var out: [String] = []
        if boards.contains(where: { !ExportLook.canRestyle($0) }) { out.append("A board on your own background is exported as drawn.") }
        if look.pitch != nil, kind == .gif || kind == .video {
            out.append("On another pitch each board is shown whole, so the animation does not follow the zoom set on each board.")
        }
        return out
    }

    private func run() {
        e.save()
        let project = look.apply(e.project, sizes: e.sizes), at = e.at, kind = kind, notes = notes
        status = switch kind {
        case .board: "Drawing the board…"
        case .images: "Building the project images…"
        case .gif: "Building the GIF…"
        case .video: "Recording the video…"
        }
        let n = project.boards.count
        let progress: Exporter.Progress = { part in
            Task { @MainActor in
                guard work != nil else { return }
                switch kind {
                case .board: break
                case .images: status = "Building the project images… \(Int((part * Double(n)).rounded())) of \(n)"
                case .gif: status = "Building the GIF… \(Int(part * 100))%"
                case .video: status = "Recording the video… \(Int(part * 100))%"
                }
            }
        }
        work = Task {
            let job = Task.detached(priority: .userInitiated) { () throws -> [URL] in
                switch kind {
                case .board: [try Exporter.png(project.boards[at].scene, name: project.title(at))]
                case .images: try Exporter.images(project, progress)
                case .gif: [try Exporter.gif(project, notes: notes, progress)]
                case .video: [try await Exporter.video(project, notes: notes, progress)]
                }
            }
            let result = await withTaskCancellationHandler { await job.result } onCancel: { job.cancel() }
            work = nil
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let urls): status = ""; SystemShare.show(urls)
            case .failure(let error): status = error is CancellationError ? "" : ExportError.failed.errorDescription!
            }
        }
    }
}

// MARK: something opened from a link

struct IncomingSheet: View {
    @Bindable var chrome: Chrome
    @State private var choosing = false
    @Environment(\.dismiss) private var dismiss
    private var e: Editor { chrome.editor }

    var body: some View {
        if let found = chrome.incoming {
            let n = found.project.boards.count, projects = e.library.newestFirst
            let boards = "\(n) board\(n == 1 ? "" : "s")"
            BottomSheet(title: choosing ? "Choose a project" : "Add “\(found.name)”", close: "Cancel") {
                if choosing {
                    ForEach(projects) { p in
                        Option(title: p.name, note: "\(p.boards.count) board\(p.boards.count == 1 ? "" : "s")") {
                            e.append(found.project.boards, to: p.id)
                            dismiss()
                        }
                    }
                } else {
                    if let board = found.project.boards.first {
                        Thumb(board: board).clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.rule) }
                            .frame(maxWidth: 300).frame(maxWidth: .infinity)
                    }
                    Option(icon: "file-plus", title: "New project",
                           note: n == 1 ? "Creates a project named “\(found.name)”" : "Creates “\(found.name)” with \(boards)") {
                        e.install(found.project.copy(name: found.name))
                        dismiss()
                    }
                    Option(icon: "layout-grid", title: "Existing project",
                           note: (n == 1 ? "Choose from " : "Adds all \(boards) to one of ") + "\(projects.count) project\(projects.count == 1 ? "" : "s")",
                           chevron: true) { choosing = true }
                }
            }
        }
    }
}

// MARK: board settings

struct BoardSettings: View {
    @Bindable var editor: Editor
    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    private var m: Match { editor.scene.match }

    var body: some View {
        BottomSheet(title: "Board settings") {
            Card {
                team("Home team", \.home, \.homeScore, first: true)
                team("Away team", \.away, \.awayScore)
            }
            Card {
                Row(title: "Clock", first: true) {
                    Field(placeholder: "24:19", value: m.clock, limit: 8) { v in
                        editor.apply { $0.match.clock = v; $0.match.showScoreboard = true }
                    }
                    .multilineTextAlignment(.trailing).text(15)
                }
                Row(title: "Date") {
                    if let date {
                        Button("Clear") { editor.apply { $0.match.date = "" } }.buttonStyle(.press).text(13, .regular, .soft)
                        DatePicker("Date", selection: Binding(get: { date }, set: set), displayedComponents: .date).labelsHidden()
                    } else {
                        Button("Add") { set(.now) }.buttonStyle(.press).text(14, .medium, .action)
                    }
                }
            }
            Card {
                toggle("Scoreboard", \.showScoreboard, first: true)
                toggle("Team names", \.showTeams)
            }
        }
    }

    private func team(_ label: String, _ name: WritableKeyPath<Match, String>, _ score: WritableKeyPath<Match, String>, first: Bool = false) -> some View {
        let value = Int(m[keyPath: score]) ?? 0
        return Row(title: "", first: first) {
            Field(placeholder: label, value: m[keyPath: name], limit: 20) { v in
                editor.apply { s in
                    s.match[keyPath: name] = v
                    if !s.style.live { s.match.showTeams = true }
                }
            }
            .text(15).accessibilityLabel(label)
            Stepped(label: "\(label) score", value: "\(value)") { by in
                editor.apply {
                    $0.match[keyPath: score] = String(Int((Double(value) + by).clamped(0, 99)))
                    $0.match.showScoreboard = true
                }
            }
        }
    }

    private func toggle(_ title: String, _ key: WritableKeyPath<Match, Bool>, first: Bool = false) -> some View {
        Row(title: title, first: first) {
            Toggle(title, isOn: Binding(get: { m[keyPath: key] }, set: { v in editor.apply { $0.match[keyPath: key] = v } })).labelsHidden()
        }
    }

    // The date is saved as words, such as "15 Sep 2024", in every language.
    private var date: Date? {
        let parts = m.date.split(separator: " ").map(String.init)
        guard parts.count == 3, let day = Int(parts[0]), let year = Int(parts[2]),
              let month = Self.months.firstIndex(where: { parts[1].lowercased().hasPrefix($0.lowercased()) }) else { return nil }
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month + 1, day: day))
    }
    private func set(_ date: Date) {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        editor.apply {
            $0.match.date = "\(c.day!) \(Self.months[c.month! - 1]) \(c.year!)"
            $0.match.showScoreboard = true
        }
    }
}

// MARK: teams

struct TeamsSheet: View {
    @Bindable var editor: Editor
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 0) {
            ScreenBar(title: "Teams", done: { dismiss() })
            TeamsPage(editor: editor, close: { dismiss() })
        }
        .background(Color.settingsPage.ignoresSafeArea())
        .presentationCornerRadius(18)
    }
}

struct TeamsPage: View {
    @Bindable var editor: Editor
    var close: () -> Void
    @State private var side: TeamSide = .home
    @State private var query = ""
    @State private var found: [Club] = []
    @State private var status = ""
    @State private var empty = ""
    @State private var added = false
    @State private var loading: Task<Void, Never>?

    var body: some View {
        let team = editor.team(side)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) { ForEach(TeamSide.allCases, id: \.self, content: pick) }
                TextField(team == nil ? "Search a club or national team" : "Search to change the \(side.rawValue) team", text: $query)
                    .autocorrectionDisabled().submitLabel(.search)
                    .boxed().frame(maxWidth: .infinity)
                    .accessibilityIdentifier("team-search")
                if !status.isEmpty { Text(status).text(13, .regular, .soft).fixedSize(horizontal: false, vertical: true) }
                if !found.isEmpty {
                    Card {
                        ForEach(Array(found.enumerated()), id: \.element.id) { i, club in
                            Row(dot: club.colours.first ?? side.fallback, club.name, value: club.league, first: i == 0) { load(club) }
                        }
                    }
                } else if !empty.isEmpty { Text(empty).text(14, .regular, .soft) }
                if let team {
                    Card(title: "\(team.name) · \(side.label)") {
                        Row(title: "Dots use", first: true) {
                            Swatches(colors: team.colours, value: team.color) { editor.setKit(side, $0) }
                        }
                        Row(icon: "users-group", title: added ? "Starting XI" : "Add starting XI", action: {
                            editor.addEleven(side)
                            added = true
                            close()
                        }) { Text(added ? "Added" : "11 players").text(14, .regular, .soft) }
                        Row(icon: "trash", title: "Clear \(side.rawValue) team", action: { editor.clearTeam(side); status = prompt }) {}
                    }
                } else if query.isEmpty {
                    Text("No \(side.rawValue) team yet.\nSearch above to set one.").text(14, .regular, .soft)
                }
                Card(title: "Board") {
                    Row(icon: "arrows-exchange", title: "Swap home and away", first: true, action: { editor.swapSides() }) {
                        if editor.teams.count < 2 { Text("Set both teams first").text(13, .regular, .soft) }
                    }
                    .disabled(editor.teams.count < 2)
                    Row(icon: "flip-horizontal", title: "Flip board", action: { editor.flipBoard(); close() }) {}
                }
            }
            .padding(16)
            .frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.immediately)
        .onAppear { side = editor.activeSide; if editor.team(side) != nil, editor.team(side.other) == nil { side = side.other }; status = prompt }
        .onDisappear { loading?.cancel() }
        .task(id: query) { await search() }
    }

    private var prompt: String {
        guard let team = editor.team(side) else {
            return "\(side.label) team is not set. Search a club or national team to load it."
        }
        return "\(team.name) is \(side.rawValue). Choose a kit color or search to replace it."
    }

    private func pick(_ s: TeamSide) -> some View {
        let team = editor.team(s), on = s == side
        return Button {
            loading?.cancel()
            side = s
            query = ""
            added = false
            status = prompt
        } label: {
            HStack(spacing: 10) {
                ColorDot(hex: team?.color ?? s.fallback, size: 20, ring: 3).opacity(team == nil ? 0.4 : 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.label).text(12, .regular, .soft)
                    Text(team?.name ?? "Not set").text(14.5, .semibold).lineLimit(1)
                    Text(team.map { "\($0.roster.count) players" } ?? "Tap to set").text(12, .regular, .soft)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(on ? Color.action : .rule, lineWidth: on ? 1.5 : 1) }
        }
        .buttonStyle(.press)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func search() async {
        let q = query.trimmed
        empty = ""
        guard !q.isEmpty else { found = []; return }
        loading?.cancel()
        let known = Array(TeamSearch.known(q).prefix(8))
        found = known
        if !known.isEmpty { status = "Pick the \(side.rawValue) team:" }
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled else { return }
        do {
            let more = try await TeamSearch.search(q)
            guard !Task.isCancelled else { return }
            var seen = Set(known.map(\.id))
            found = Array((known + more.filter { seen.insert($0.id).inserted }).prefix(8))
            if found.isEmpty { status = prompt; empty = "No clubs or national teams match that search." }
            else { status = "Pick the \(side.rawValue) team:" }
        } catch {
            guard !Task.isCancelled else { return }
            if !known.isEmpty { status = "Showing known clubs; the full search is unavailable right now." }
            else if error is TeamSearch.Busy { empty = "Too many searches in a row. Wait a moment and try again." }
            else { empty = "Could not search teams. Check your connection and try again." }
        }
    }

    private func load(_ club: Club) {
        loading?.cancel()
        let side = side
        status = "Loading \(club.name) squad ..."
        loading = Task {
            do {
                let squad = try await TeamSearch.squad(club)
                guard !Task.isCancelled else { return }
                query = ""
                guard !squad.players.isEmpty else {
                    status = "\(club.name): no squad list available for this club."
                    return
                }
                let colours = club.colours.isEmpty ? [side.fallback] : club.colours
                let fresh = editor.setTeam(Team(name: club.name, short: club.short, color: colours[0], colours: colours,
                                                roster: squad.players, side: side))
                status = "\(club.name) loaded as \(side.label) from \(squad.source). \(fresh ? "Starting XI added." : "Existing dots updated.")"
                if editor.team(side.other) == nil {
                    self.side = side.other
                    status += " Now choose \(side.other.label)."
                }
            } catch {
                if !Task.isCancelled { status = "Could not load that squad. Check your connection and try again." }
            }
        }
    }
}

// MARK: adding a board

/// A pitch or photo, as a picture of the board it makes.
struct PitchTile: View {
    var pitch: Pitch
    var paper: Paper = .white
    var caption: String?
    var name: String?
    var chosen = false
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Color(hex: pitch.hasPapers ? paper.hex : "#2a2a2c")
                .aspectRatio(4 / 3, contentMode: .fit)
                .overlay {
                    if let art = Art.background(pitch, paper) { Image(uiImage: art).resizable().scaledToFit() }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(chosen ? Color.action : .rule, lineWidth: chosen ? 2 : 1) }
                .overlay(alignment: .topTrailing) {
                    if chosen {
                        Icon(name: "check", size: 14, line: 2.4).foregroundStyle(.white).padding(3)
                            .background(Color.action, in: Circle()).padding(6)
                    }
                }
            Text(name ?? pitch.label).text(13, .medium).lineLimit(1)
            if let caption { Text(caption).text(11.5, .regular, .soft).lineLimit(1) }
        }
        .contentShape(Rectangle())
    }
}

struct AddPhotoTile: View {
    var title: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.pill, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .overlay { Icon(name: "plus", size: 22).foregroundStyle(Color.soft) }
                .aspectRatio(4 / 3, contentMode: .fit)
            Text(title).text(13, .medium).lineLimit(1)
            Text("Photo or screenshot").text(11.5, .regular, .soft).lineLimit(1)
        }
        .contentShape(Rectangle())
    }
}

let pitchColumns = [GridItem(.adaptive(minimum: 132), spacing: 10)]

struct AddBoard: View {
    @Bindable var chrome: Chrome
    var after: Int
    @State private var photo: Chrome.PhotoUse?
    @Environment(\.dismiss) private var dismiss
    private var e: Editor { chrome.editor }

    var body: some View {
        let items = Backgrounds.items
        BottomSheet(title: "Add a board") {
            Option(title: "Copy this board", note: "Same players, same positions.") { add(nil) }
            Option(title: "New board on \(source.scene.style.label)", note: "Empty, the pitch you are drawing on now.") { add(source.scene.pitch) }
            Text("Start on another pitch").text(13, .regular, .soft)
            LazyVGrid(columns: pitchColumns, spacing: 10) {
                ForEach(Pitch.offered) { p in
                    Button { add(p.id) } label: { PitchTile(pitch: p, paper: source.scene.paper) }.buttonStyle(.press)
                }
            }
            Text(items.isEmpty ? "Your own image" : "Your backgrounds").text(13, .regular, .soft)
            LazyVGrid(columns: pitchColumns, spacing: 10) {
                ForEach(items) { item in
                    Button { add(item.id) } label: { PitchTile(pitch: Pitch.find(item.id)) }.buttonStyle(.press)
                }
                Button { photo = .newBoard(after: after) } label: { AddPhotoTile(title: "Add background") }.buttonStyle(.press)
            }
        }
        .modifier(PhotoChooser(chrome: chrome, use: $photo))
        .onChange(of: chrome.backgroundsChanged) { dismiss() }
    }

    private var source: Board { e.project.boards[min(after, e.project.boards.count - 1)] }

    private func add(_ pitch: String?) {
        e.addBoard(after: after, blank: pitch.map { e.blank(on: $0) })
        chrome.closeBoards()
        dismiss()
    }
}

// MARK: transitions

struct TransitionSheet: View {
    @Bindable var editor: Editor
    var index: Int
    @State private var start = Date.now
    @Environment(\.accessibilityReduceMotion) private var still

    private static let notes: [LinkStyle: String] = [
        .cut: "The next slide replaces this one at once, like a broadcast cut.",
        .dissolve: "The slides blend into each other. Drawings fade out, then in.",
        .move: "Drawings slide to their spots on the next slide. Best when the camera barely moved.",
    ]
    static func name(_ ease: LinkEase) -> String { ease == .inOut ? "Smooth" : ease == .linear ? "Even" : "Settle" }

    var body: some View {
        let p = editor.project
        if p.boards.indices.contains(index + 1) {
            let a = p.boards[index], b = p.boards[index + 1], link = a.link
            let style = link.shownStyle(a.scene, b.scene)
            let length = BoardLink.durations.min { abs($0 - link.dur) < abs($1 - link.dur) } ?? 1200
            BottomSheet(title: "Transition", close: "Done") {
                TimelineView(.animation(minimumInterval: still ? 0.5 : 1 / 60)) { time in
                    FrameView(frame: frame(p, link, style, time.date), aspect: a.shownView.height / a.shownView.width)
                }
                .frame(maxWidth: 360).clipShape(RoundedRectangle(cornerRadius: 10)).frame(maxWidth: .infinity)
                .accessibilityHidden(true)
                Text("\(p.transitionPlace(index)) · \(style.rawValue.capitalized)\(style == .cut ? "" : ", \(seconds(length))")")
                    .text(13, .regular, .soft).frame(maxWidth: .infinity)
                group("Style") {
                    Segments(options: [(LinkStyle.cut, "Cut"), (.dissolve, "Dissolve"), (.move, "Move")], value: style) { v in change { $0.style = v } }
                }
                Text(Self.notes[style] ?? "").text(12.5, .regular, .soft).fixedSize(horizontal: false, vertical: true)
                if style != .cut {
                    group("Length") {
                        Segments(options: BoardLink.durations.map { ($0, seconds($0)) }, value: length) { v in change { $0.dur = v } }
                    }
                    group("Pace") {
                        Segments(options: [.inOut, .linear, .out].map { ($0, Self.name($0)) }, value: link.ease) { v in change { $0.ease = v } }
                    }
                }
            }
        }
    }

    private func seconds(_ ms: Double) -> String { String(format: "%.1fs", ms / 1000) }
    private func group(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        HStack { Text(title).text(14); Spacer(); content() }
    }
    private func change(_ body: @escaping (inout BoardLink) -> Void) {
        editor.editProject { body(&$0.boards[index].link) }
        start = .now
    }

    private func frame(_ p: Project, _ link: BoardLink, _ style: LinkStyle, _ now: Date) -> PlayFrame {
        let ms = max(0, now.timeIntervalSince(start) * 1000)
        if still { return p.frame(from: index, p: ms.truncatingRemainder(dividingBy: 3000) < 1500 ? 0 : 1) }
        let move = style == .cut ? 0 : link.dur
        let t = ms.truncatingRemainder(dividingBy: 800 + move + 1200)
        if t < 800 { return p.frame(from: index, p: 0) }
        return p.frame(from: index, p: move > 0 ? link.ease(min(1, (t - 800) / move)) : 1)
    }
}

/// One moment of a project.
struct FrameView: View {
    var frame: PlayFrame
    /// Height over width.
    var aspect: Double
    var body: some View {
        Canvas(opaque: true) { ctx, size in
            ctx.withCGContext { cg in
                FrameView.draw(frame, in: cg, size: size)
            }
        }
        .aspectRatio(1 / aspect, contentMode: .fit)
    }

    /// Draws the board over all of `size`. Players and exports both use it.
    static func draw(_ f: PlayFrame, in ctx: CGContext, size: CGSize) {
        let view = coverView(f.view, aspect: size.height / size.width)
        let scale = size.width / view.width
        ctx.saveGState()
        ctx.clip(to: CGRect(origin: .zero, size: size))
        ctx.setFillColor(UIColor(hex: f.scene.shownPaper.hex).cgColor)
        ctx.fill(CGRect(origin: .zero, size: size))
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -view.minX, y: -view.minY)
        let painter = Painter(ctx, f.scene, scale: scale, alpha: f.alpha)
        painter.background()
        if let b = f.blend, b.alpha > 0 {
            ctx.saveGState()
            ctx.setAlpha(b.alpha.clamped(0, 1))
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            Painter(ctx, b.scene, scale: scale).background()
            ctx.endTransparencyLayer()
            ctx.restoreGState()
        }
        painter.objects()
        painter.overlay()
        ctx.restoreGState()
    }
}
