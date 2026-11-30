import SwiftUI

enum SettingsPage: String, Identifiable {
    case home, teams, pitch, device, tools, howTo, privacy, feedback, selfHost
    var id: String { rawValue }
    var title: String {
        switch self {
        case .home: "Settings"
        case .teams: "Teams"
        case .pitch: "Pitch"
        case .device: "Move to another device"
        case .tools: "Tool settings"
        case .howTo: "How to use"
        case .privacy: "Privacy and data"
        case .feedback: "Feedback"
        case .selfHost: "Self-host"
        }
    }
}

struct SettingsScreen: View {
    @Bindable var chrome: Chrome
    @State private var page: SettingsPage
    private let start: SettingsPage
    private var e: Editor { chrome.editor }

    init(chrome: Chrome, start: SettingsPage) {
        self.chrome = chrome
        self.start = start
        _page = State(initialValue: start)
    }

    var body: some View {
        VStack(spacing: 0) {
            if page == .home {
                HStack {
                    Text("Settings").text(28, .bold).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Done") { chrome.settings = nil }.buttonStyle(.press).text(15, .regular, .soft).frame(height: 44)
                        .accessibilityIdentifier("settings-done")
                }
                .padding(.horizontal, 20).padding(.top, 8)
                .frame(maxWidth: 720)
            } else {
                ScreenBar(title: page.title,
                          back: start == .home ? ("Settings", { withAnimation(.push) { page = .home } }) : nil,
                          done: { chrome.settings = nil })
            }
            if page == .teams { TeamsPage(editor: e) { chrome.settings = nil } } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) { content }
                        .padding(16)
                        .frame(maxWidth: 720).frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .id(page)
            }
        }
        .frame(maxWidth: .infinity)
        .background(Color.settingsPage.ignoresSafeArea())
        .overlay { ToastView(editor: e) }
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .home: home
        case .pitch: PitchPage(chrome: chrome)
        case .device: DevicePage(chrome: chrome)
        case .tools: tools
        case .howTo: words(Self.howTo)
        case .privacy: words(Self.privacy)
        case .feedback: FeedbackPage()
        case .selfHost:
            words(["Board is open source. Except for identified third-party materials, the software and bundled non-trademark assets are MIT licensed, so you can build the board and serve it from your own machine or domain."])
            Link("github.com/TacticsJournal/board", destination: URL(string: "https://github.com/TacticsJournal/board")!).font(.system(size: 15))
        case .teams: EmptyView()
        }
    }

    private func go(_ next: SettingsPage) { withAnimation(.push) { page = next } }

    // MARK: the first page

    @ViewBuilder private var home: some View {
        Card(title: "Board") {
            Row(icon: "settings", "Board settings", first: true) {
                chrome.settings = nil
                chrome.sheet = .boardSettings
            }
            ForEach(TeamSide.allCases, id: \.self) { side in
                Row(dot: e.team(side)?.color ?? side.fallback, side.label, value: e.team(side)?.name ?? "Not set") {
                    e.activeSide = side
                    go(.teams)
                }
            }
            Row(icon: "soccer-field", "Pitch and background", value: e.scene.style.label) { go(.pitch) }
            Row(icon: "sun-moon", title: "Theme") {
                Segments(options: Theme.allCases.map { ($0, $0.rawValue.capitalized) }, value: e.theme) { e.theme = $0 }
            }
            Row(icon: "soccer-field", title: "Dark board in dark mode",
                note: "Boards on White switch to Dark when the theme is dark, and back. Other backgrounds stay as they are.") {
                Toggle("Dark board in dark mode", isOn: Binding(get: { e.followTheme }, set: { e.followTheme = $0 })).labelsHidden()
            }
        }
        Card(title: "Editor") {
            Row(icon: "adjustments", "Tool settings", value: "\(e.topBar.visible.count) of \(e.topBar.order.count)", first: true) { go(.tools) }
        }
        Card(title: "Projects") {
            Row(icon: "layout-grid", "Saved projects",
                value: "\(e.library.projects.count) · \(ago(e.library.newestFirst[0].updated))", first: true) {
                chrome.settings = nil
                chrome.openBoards(projects: true)
            }
            Row(icon: "arrows-exchange", "Move to another device") { go(.device) }
        }
        Card(title: "Help") {
            Row(icon: "help-circle", "How to use", first: true) { go(.howTo) }
            Row(icon: "copyright", "Privacy, data and terms") { go(.privacy) }
            Row(icon: "stack", "Self-host") { go(.selfHost) }
            Row(icon: "message-report", "Feedback") { go(.feedback) }
        }
    }

    // MARK: tool settings

    @ViewBuilder private var tools: some View {
        Text("The controls above the board, in the order they appear there. Anything switched off moves into the menu rather than away, and the menu itself stays put.")
            .text(13, .regular, .soft)
        Card {
            ForEach(Array(e.topBar.order.enumerated()), id: \.element) { i, id in
                let b = BarButton.make(id, chrome), label = id == "previous-board" ? "Previous board" : id == "play" ? "Play" : b.label
                Row(icon: id == "play" ? "player-play" : b.icon, title: label, first: i == 0) {
                    mover("chevron-up", "Move \(label) earlier", off: i == 0) { e.topBar.move(id, -1) }
                    mover("chevron-down", "Move \(label) later", off: i == e.topBar.order.count - 1) { e.topBar.move(id, 1) }
                    Toggle(label, isOn: Binding(
                        get: { !e.topBar.hidden.contains(id) },
                        set: { if $0 { e.topBar.hidden.remove(id) } else { e.topBar.hidden.insert(id) } }))
                        .labelsHidden().disabled(id == "more")
                }
            }
        }
        Card {
            Row(title: "Reset to the default bar", color: .action, first: true, action: { e.topBar = TopBar() }) {}
                .disabled(e.topBar == TopBar())
        }
    }
    private func mover(_ icon: String, _ label: String, off: Bool, _ run: @escaping () -> Void) -> some View {
        Button { withAnimation(.push, run) } label: { Icon(name: icon, size: 18).foregroundStyle(Color.soft).frame(width: 30, height: 44) }
            .buttonStyle(.press).disabled(off).accessibilityLabel(label)
    }

    // MARK: words

    private func words(_ all: [String]) -> some View {
        ForEach(all, id: \.self) { text in
            Text((try? AttributedString(markdown: text)) ?? AttributedString(text))
                .text(15).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
    }

    private static let howTo = [
        "**Players.** Open Shapes, then tap Player for a single dot or XI for a full lineup. Set your clubs under Teams in Settings to load real squads and kit colors.",
        "**Edit a dot.** Tap a player to pick a name from the squad, set the shirt number, and change its color. Drag any piece to move it.",
        "**Arrows, zones, equipment, text.** Pick one, then tap or drag on the board. Equipment → Measure draws a straight measuring line anywhere. Tap the pencil beside an arrow or zone to change its shape.",
        "**View.** Pinch to zoom, and drag the empty pitch to pan. Hold on the empty pitch, then drag, to select several pieces. On a live board, paste a screenshot or choose an image to add a still.",
        "**Slides.** Slides shows the project as a strip, and Play runs it on the board.",
        "**Boards.** Keep as many projects and boards as you like on this device. Open Boards above the pitch to order and delete them. Use Move to another device to keep a copy as a file.",
    ]

    private static let privacy = [
        "**Your boards stay here.** Board is free and has no accounts. Projects, boards, backgrounds and settings are kept on this device and are never sent to Tactics Journal unless you share them. Your device may include them in its own backups. Deleting the app deletes them, so use Move to another device to keep a copy as a file.",
        "**What leaves this device.** Copy link sends the board or project you chose, with a preview image for a board, to Tactics Journal, which keeps it for 24 hours so the link can open. Feedback sends the name, email, issue, device and app details you submit. Team search sends what you type to TheSportsDB, and loading a squad sends the team’s name to Wikipedia and may also use TheSportsDB.",
        "**Privacy.** Board collects no usage data. There is no analytics, telemetry, advertising, or tracking.",
        "**Data sources.** Team search and kit colors use TheSportsDB public API. Squad names, shirt numbers and positions are read from current squad sections on Wikipedia through the Wikipedia API. Third-party data may be incomplete, delayed or inaccurate; verify it before publishing.",
        "**Copyright.** Except for identified third-party materials, the software and bundled assets are available under the MIT license. Club names, player names, colors and other source data remain the property of their respective owners and data providers. Tactics Journal and Tactics Board names and logos are reserved trademarks.",
        "**Interface icons.** The icons in Settings and the menus are [Tabler Icons](https://tabler.io/icons), copyright Paweł Kuna, used under the MIT license. Read the [full license](https://board.tacticsjournal.com/LICENSE-icons).",
        "**Using what you make.** You may use exported board images for editorial, educational, social, internal and commercial work. Where an export uses Tactics Journal pitch artwork, the Tactics Journal watermark must remain visible. An export built on your own background adds no branding to the image itself. If you add the Tactics Journal scoreboard, that scoreboard includes its logo and domain. Use of the hosted service is subject to the [Terms of Service](https://tacticsjournal.com/terms/) and [Privacy Policy](https://tacticsjournal.com/privacy/).",
    ]
}

// MARK: pitch and background

struct PitchPage: View {
    @Bindable var chrome: Chrome
    @State private var photo: Chrome.PhotoUse?
    @State private var asking = false
    @State private var renaming: String?
    @State private var newName = ""
    private var e: Editor { chrome.editor }
    private let three = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        let style = e.scene.style
        Text("Background").text(13, .regular, .soft)
        LazyVGrid(columns: three, spacing: 10) {
            ForEach(Paper.allCases) { paper in
                Button { change("Background", paper.label) { e.setPaper(paper) } } label: {
                    PitchTile(pitch: style.hasPapers ? style : Pitch.all[0], paper: paper, name: paper.label,
                              chosen: style.hasPapers && e.scene.paper == paper)
                }
                .buttonStyle(.press).accessibilityLabel(paper.label)
                .accessibilityAddTraits(e.scene.paper == paper ? .isSelected : [])
            }
        }
        note(!style.hasPapers
            ? "This board is on your own background, which keeps its own picture. The choice applies when it is on one of our pitches."
            : "Saved with the board, so it exports and shares the way you see it. " + (e.followTheme
                ? "White and Dark follow the app theme; turn that off under Dark board in dark mode."
                : "It does not follow the app theme."))
        Text("Pitch styles").text(13, .regular, .soft)
        LazyVGrid(columns: pitchColumns, spacing: 10) {
            ForEach(Pitch.offered) { p in
                Button { change("Pitch", p.label) { e.setPitch(p.id) } } label: {
                    PitchTile(pitch: p, paper: e.scene.paper, caption: "800 × \(Int(p.boardH))", chosen: e.scene.pitch == p.id)
                }
                .buttonStyle(.press)
                .accessibilityAddTraits(e.scene.pitch == p.id ? .isSelected : [])
            }
        }
        Card(title: "Styles on this pitch") {
            Row(title: "Save these styles as the default", color: .action, first: true, action: { e.saveStyles() }) {}
            Row(title: "Reset to the original", action: { e.resetStyles() }) {}
        }
        note("Colors, thicknesses and sizes are remembered per pitch, so a broadcast board can start white while a drawn pitch starts dark. A pitch keeps a separate set for its dark backgrounds. New boards on this pitch start here; the ones you have drawn stay as they are.")
        backgrounds
            .id(chrome.backgroundsChanged)
            .modifier(PhotoChooser(chrome: chrome, use: $photo))
            .confirmationDialog("Add a background", isPresented: $asking, titleVisibility: .visible) {
                Button("Pitch") { photo = .background(false) }
                Button("Broadcast") { photo = .background(true) }
            } message: { Text("You can change this later from the tile.") }
            .alert("Background name", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { id in
                TextField("Name", text: $newName)
                Button("Cancel", role: .cancel) {}
                Button("Save") { Backgrounds.rename(id, newName); changed() }
            }
    }

    private func note(_ s: String) -> some View {
        Text(s).text(12.5, .regular, .soft).fixedSize(horizontal: false, vertical: true)
    }
    private func changed() { chrome.backgroundsChanged += 1; e.canvasChanged?() }

    private func change(_ what: String, _ label: String, _ body: () -> Void) {
        let before = e.scene, id = e.board.id
        body()
        guard e.scene != before else { return }
        let after = e.scene
        e.show("\(what) changed to \(label)") {
            guard e.board.id == id, e.scene == after else { return }
            e.undo()
            e.show("\(what) change undone")
        }
    }

    @ViewBuilder private var backgrounds: some View {
        let items = Backgrounds.items
        VStack(alignment: .leading, spacing: 10) {
            Text(items.isEmpty ? "Your backgrounds"
                : "Your backgrounds — \(items.count) saved, \(Backgrounds.bytes.formatted(.byteCount(style: .file)))").text(13, .regular, .soft)
            LazyVGrid(columns: pitchColumns, spacing: 10) {
                ForEach(items) { item in
                    Button { change("Pitch", item.name) { e.setPitch(item.id) } } label: {
                        PitchTile(pitch: Pitch.find(item.id), caption: "\(item.broadcast ? "Broadcast" : "Pitch") · 800 × \(Int(item.boardH))",
                                  chosen: e.scene.pitch == item.id)
                    }
                    .buttonStyle(.press)
                    .overlay(alignment: .topLeading) { menu(item) }
                }
                Button { asking = true } label: { AddPhotoTile(title: "Add background") }.buttonStyle(.press)
            }
            note(items.isEmpty
                ? "Add a photo, a broadcast still or a training-ground shot. Each one is saved here, and the board takes its shape."
                : "Backgrounds stay on this device. Copy link and project files carry only background ids, never the images.")
        }
    }

    private func menu(_ item: Backgrounds.Item) -> some View {
        Menu {
            if item.broadcast { Button("Use as pitch") { Backgrounds.setBroadcast(item.id, false); changed() } }
            else { Button("Use as broadcast") { Backgrounds.setBroadcast(item.id, true); changed() } }
            Button("Rename") { newName = item.name; renaming = item.id }
            Button("Duplicate") {
                if Backgrounds.duplicate(item.id) == nil { e.show("That image could not be saved on this device.") }
                changed()
            }
            Button("Delete", role: .destructive) {
                if e.scene.pitch == item.id { e.setPitch("pitch") }
                Backgrounds.remove(item.id)
                changed()
                e.show("Deleted \"\(item.name)\". Your other backgrounds are untouched.")
            }
        } label: {
            Icon(name: "dots", size: 16).foregroundStyle(.white).frame(width: 30, height: 26)
                .background(.black.opacity(0.6), in: Capsule()).padding(6)
        }
        .accessibilityLabel("More for \(item.name)")
    }
}

// MARK: moving to another device

struct DevicePage: View {
    @Bindable var chrome: Chrome
    @State private var importing = false
    @State private var link = ""
    private var e: Editor { chrome.editor }

    var body: some View {
        Card {
            Row(icon: "upload", "Export all boards", first: true) {
                e.save()
                do { SystemShare.show([try BoardsFile.write(e.library)]) }
                catch { e.show("That export did not work on this device.") }
            }
            Row(icon: "download", "Import from a file") { importing = true }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result { chrome.importFile(url) }
        }
        Text("Export the file here, then import it from this screen on the other device. The website reads and writes the same file.")
            .text(12.5, .regular, .soft).fixedSize(horizontal: false, vertical: true)
        Card(title: "Open a link") {
            Row(title: "", first: true) {
                TextField("Paste a Board link", text: $link)
                    .text(15).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    .accessibilityIdentifier("open-link")
                Button("Open") {
                    guard let url = URL(string: link.trimmed) else { e.show(LinkError.invalid.errorDescription!); return }
                    Task { await Links.open(url, in: e, chrome) }
                }
                .buttonStyle(.press).text(15, .semibold, .action).disabled(link.trimmed.isEmpty)
            }
        }
        Card(title: "Boards on this device") {
            ForEach(Array(e.library.newestFirst.enumerated()), id: \.element.id) { i, p in
                Row(p.name, value: "\(p.boards.count) · \(ago(p.updated))", first: i == 0) {
                    e.open(project: p.id)
                    chrome.settings = nil
                }
            }
        }
    }
}

// MARK: feedback

struct FeedbackPage: View {
    @State private var name = ""
    @State private var email = ""
    @State private var issue = ""
    @State private var device = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
    @State private var system = "Board app, iOS \(UIDevice.current.systemVersion)"
    @State private var status = ""
    @State private var sending = false
    @State private var sent = false

    var body: some View {
        if sent {
            Text("Feedback sent").text(20, .semibold)
            Text("Thank you for the feedback! We'll send you an email soon if we have questions or make any changes.").text(15)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("Tell me what happened").text(20, .semibold)
                Text("Describe the problem and what you expected to happen.").text(14, .regular, .soft)
            }
            field("Name", "Your name", $name, 120).textContentType(.name)
            field("Email", "you@example.com", $email, 254)
                .textContentType(.emailAddress).keyboardType(.emailAddress).textInputAutocapitalization(.never)
            field("What's the issue?", "What happened? What did you expect?", $issue, 4000, lines: 6)
            field("Device", "For example, iPhone 15", $device, 120)
            field("App", "For example, the Board app", $system, 120)
            Button { Task { await send() } } label: {
                Text(sending ? "Sending…" : "Send feedback").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 46)
                    .background(Color.action, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.press).disabled(sending || !ready)
            if !status.isEmpty { Text(status).text(14, .regular, .soft) }
        }
    }

    private var ready: Bool {
        ![name, email, issue, device, system].contains { $0.trimmed.isEmpty }
            && email.trimmed.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil
    }

    private func field(_ title: String, _ hint: String, _ text: Binding<String>, _ limit: Int, lines: Int = 1) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).text(13, .medium)
            TextField(hint, text: Binding(get: { text.wrappedValue }, set: { text.wrappedValue = String($0.prefix(limit)) }),
                      axis: lines > 1 ? .vertical : .horizontal)
                .lineLimit(lines...max(lines, 12))
                .text(15).padding(12)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.rule) }
                .accessibilityLabel(title)
        }
    }

    private func send() async {
        sending = true
        status = ""
        defer { sending = false }
        let body = JSON.obj(["name": .str(name.trimmed), "email": .str(email.trimmed), "issue": .str(issue.trimmed),
                             "device": .str(device.trimmed), "browser": .str(system.trimmed), "website": .str(""),
                             "page_url": .str(Links.origin + "/")])
        var request = URLRequest(url: URL(string: "https://tacticsjournal.com/api/feedback")!)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(Links.origin, forHTTPHeaderField: "Origin")
        request.httpBody = try? body.data()
        guard let (data, response) = try? await URLSession.shared.data(for: request) else {
            status = "Could not send feedback. Check your connection and try again."
            return
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(code) { sent = true; return }
        let reply = try? JSON.parse(data)
        status = reply?["error"]?.string ?? reply?["detail"]?.string ?? "Could not send feedback (\(code))."
    }
}
