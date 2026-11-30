import CoreGraphics
import Foundation

enum LinkEase: String, CaseIterable, Sendable {
    case inOut = "in-out", linear, out
    func callAsFunction(_ t: Double) -> Double {
        switch self {
        case .inOut: t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
        case .linear: t
        case .out: 1 - pow(1 - t, 3)
        }
    }
}

enum LinkStyle: String, CaseIterable, Sendable { case cut, dissolve, move }

/// How a board changes to the next one. A link with no style takes the one
/// its two boards suggest.
struct BoardLink: Equatable, Sendable {
    var dur = 1200.0
    var ease: LinkEase = .inOut
    var style: LinkStyle?

    static let durations: [Double] = [300, 600, 1200, 2200]
    static let dissolve = BoardLink(dur: 600, style: .dissolve)

    init(dur: Double = 1200, ease: LinkEase = .inOut, style: LinkStyle? = nil) {
        self.dur = dur; self.ease = ease; self.style = style
    }
    init(json: JSON?) {
        if let d = json?["dur"]?.number { dur = max(120, d) }
        if let e = json?["ease"]?.string.flatMap(LinkEase.init(rawValue:)) { ease = e }
        style = json?["style"]?.string.flatMap(LinkStyle.init(rawValue:))
    }
    var json: JSON {
        var o: JSONObject = ["dur": .num(dur), "ease": .str(ease.rawValue)]
        if let style { o["style"] = .str(style.rawValue) }
        return .obj(o)
    }

    /// What a new link between two boards should be.
    static func between(_ a: BoardScene, _ b: BoardScene) -> BoardLink {
        differentStills(a, b) ? .dissolve : BoardLink()
    }
    /// Only a link nobody has chosen is changed when boards move around it.
    var isDefault: Bool {
        guard ease == .inOut else { return false }
        if dur == 1200 { return style == nil || style == .move }
        return dur == 600 && style == .dissolve
    }
    func shownStyle(_ a: BoardScene, _ b: BoardScene) -> LinkStyle {
        style ?? (differentStills(a, b) ? .dissolve : .move)
    }
}

func differentStills(_ a: BoardScene, _ b: BoardScene) -> Bool {
    a.pitch != b.pitch && a.style.live && b.style.live
}

struct Board: Equatable, Identifiable, Sendable {
    var id = uid()
    var title = ""
    var label: String?
    var view: CGRect
    var scene: BoardScene
    var note = ""
    var link = BoardLink()
    var extra: JSONObject = [:]

    init(scene: BoardScene, title: String = "") {
        self.scene = scene
        self.title = title
        view = scene.bounds
    }

    init?(json: JSON, link fallback: JSON? = nil) {
        guard let o = json.object, let raw = o["scene"], raw.object != nil || raw.array != nil else { return nil }
        scene = BoardScene(json: raw)
        if let saved = o["id"]?.string, !saved.isEmpty { id = saved }
        title = o["title"]?.string ?? ""
        if let l = o["label"]?.string, !l.isEmpty { label = l }
        if let n = o["note"]?.string { note = n } else {
            note = ["top", "left", "right", "bottom"].compactMap { o["notes"]?[$0]?.string }
                .filter { !$0.isEmpty }.joined(separator: "\n\n")
        }
        link = BoardLink(json: o["link"] ?? fallback)
        if let v = o["view"], let w = v["w"]?.number, let h = v["h"]?.number {
            view = Self.fit(CGRect(x: v["x"]?.number ?? 0, y: v["y"]?.number ?? 0, width: w, height: h), scene)
        } else {
            view = scene.bounds
        }
        let known: Set = ["id", "title", "label", "view", "scene", "note", "notes", "link"]
        extra = o.filter { !known.contains($0.key) }
    }

    var json: JSON {
        var o = extra
        o["id"] = .str(id); o["title"] = .str(title); o["note"] = .str(note)
        if let label { o["label"] = .str(label) }
        o["view"] = .obj(["x": .num(view.minX), "y": .num(view.minY), "w": .num(view.width), "h": .num(view.height)])
        o["scene"] = scene.json
        o["link"] = link.json
        return .obj(o)
    }

    /// A copy keeps every object id, which is what makes the move between them.
    func copy(keepingLink: Bool = false) -> Board {
        var b = self
        b.id = uid()
        if !keepingLink { b.link = BoardLink() }
        return b
    }

    var isFullView: Bool { view == scene.bounds }
    var shownView: CGRect { Self.fit(view, scene) }

    private static let drawnHeights = Set(Pitch.all.map(\.boardH))

    /// A saved view made safe for the board it looks at, without changing its shape.
    static func fit(_ v: CGRect, _ scene: BoardScene) -> CGRect {
        let full = scene.bounds
        let raw = [v.origin.x, v.origin.y, v.size.width, v.size.height]
        guard raw.allSatisfy(\.isFinite), v.size.width > 0, v.size.height > 0 else { return full }
        let atOrigin = abs(v.minX) < 0.5 && abs(v.minY) < 0.5 && abs(v.width - boardW) < 0.5
        if atOrigin, abs(v.height - full.height) >= 0.5,
           v.height > full.height || drawnHeights.contains(v.height.rounded()) { return full }
        let k = min(1, boardW / v.width, full.height / v.height)
        let w = v.width * k, h = v.height * k
        return CGRect(x: v.minX.clamped(0, boardW - w), y: v.minY.clamped(0, full.height - h), width: w, height: h)
    }

    /// Put a new drawing on this board, and keep showing all of it if it did before.
    mutating func setScene(_ next: BoardScene) {
        let view = isFullView ? next.bounds : Self.fit(view, next)
        scene = next
        self.view = view
    }

    /// The name written as a heading at the top of the note.
    var noteHeading: String {
        guard let line = firstNoteLine, let mark = line.range(of: #"^#{1,6}\s+(?=\S)"#, options: .regularExpression)
        else { return "" }
        return String(line[mark.upperBound...]).filter { !"*_`>".contains($0) }.trimmed
    }
    var noteBody: String {
        guard !noteHeading.isEmpty else { return note }
        let lines = note.components(separatedBy: "\n")
        let at = lines.firstIndex { !$0.trimmed.isEmpty } ?? 0
        return String(lines[(at + 1)...].joined(separator: "\n").drop { $0.isWhitespace })
    }
    private var firstNoteLine: String? {
        note.components(separatedBy: "\n").map(\.trimmed).first { !$0.isEmpty }
    }
}

struct Project: Equatable, Identifiable, Sendable {
    static let untitled = "Untitled project"
    static let hold = 700.0

    var id = uid()
    var name = Project.untitled
    var boards: [Board]
    var updated = Project.now()
    var extra: JSONObject = [:]

    static func now() -> Double { (Date().timeIntervalSince1970 * 1000).rounded() }

    init(boards: [Board], name: String = Project.untitled) {
        self.boards = boards
        self.name = name
    }

    init?(json: JSON?) {
        guard let o = json?.object, let raw = o["boards"]?.array else { return nil }
        let links = o["links"]?.array ?? []
        boards = raw.enumerated().compactMap { i, b in Board(json: b, link: i < links.count ? links[i] : nil) }
        guard !boards.isEmpty else { return nil }
        if let saved = o["id"]?.string, !saved.isEmpty { id = saved }
        if let n = o["name"]?.string, !n.trimmed.isEmpty { name = n }
        if let n = o["updated"]?.number { updated = n }
        let known: Set = ["id", "name", "boards", "updated", "links"]
        extra = o.filter { !known.contains($0.key) }
    }

    /// A saved file holds either a project or a single board's scene.
    init?(document json: JSON?) {
        if let project = Project(json: json) { self = project; return }
        guard let json, json["objects"]?.array != nil else { return nil }
        self.init(boards: [Board(scene: BoardScene(json: json))])
    }

    var json: JSON {
        var o = extra
        o["id"] = .str(id); o["name"] = .str(name)
        o["boards"] = .arr(boards.map(\.json))
        o["updated"] = .num(updated)
        return .obj(o)
    }

    /// The same boards as a project of its own, keeping their timings.
    func copy(name: String? = nil) -> Project {
        Project(boards: boards.map { $0.copy(keepingLink: true) }, name: name ?? self.name)
    }

    mutating func touch() { updated = max(Project.now(), updated + 1) }

    @discardableResult
    mutating func addBoard(after i: Int, blank: BoardScene? = nil) -> Int {
        var board = Board(scene: blank ?? boards[i].scene)
        if blank == nil { board.view = boards[i].view }
        if boards.indices.contains(i + 1) { board.link = .between(board.scene, boards[i + 1].scene) }
        if boards[i].link.isDefault { boards[i].link = .between(boards[i].scene, board.scene) }
        boards.insert(board, at: i + 1)
        return i + 1
    }

    /// `to` counts the boards with the moved one already taken out.
    mutating func moveBoard(from: Int, to: Int) {
        guard from != to, boards.indices.contains(from) else { return }
        let board = boards.remove(at: from)
        boards.insert(board, at: min(max(to, 0), boards.count))
    }

    func label(_ i: Int) -> String {
        boards[i].label ?? String(boards[...i].filter { $0.label == nil }.count)
    }

    func title(_ i: Int) -> String {
        let title = boards[i].title.trimmed
        if !title.isEmpty { return title }
        let heading = boards[i].noteHeading
        return heading.isEmpty ? "Board \(label(i))" : heading
    }

    /// Copies go on top of the target boards. An object already there is skipped.
    mutating func carry(_ ids: Set<String>?, from: String, to targets: [String])
        -> (added: [String: [String]], skipped: Int) {
        guard let source = boards.first(where: { $0.id == from }) else { return ([:], 0) }
        let moving = source.scene.objects.filter { ids?.contains($0.id) ?? true }
        var added: [String: [String]] = [:], skipped = 0
        for i in boards.indices where boards[i].id != from && targets.contains(boards[i].id) {
            let here = Set(boards[i].scene.objects.map(\.id))
            let copies = moving.filter { !here.contains($0.id) }
            skipped += moving.count - copies.count
            guard !copies.isEmpty else { continue }
            boards[i].scene.objects += copies
            added[boards[i].id] = copies.map(\.id)
        }
        if !added.isEmpty { touch() }
        return (added, skipped)
    }

    mutating func undoCarry(_ added: [String: [String]]) {
        for i in boards.indices {
            for id in added[boards[i].id] ?? [] {
                if let at = boards[i].scene.objects.lastIndex(where: { $0.id == id }) {
                    boards[i].scene.objects.remove(at: at)
                }
            }
        }
        touch()
    }

    /// Runs of neighbouring boards drawn on the same photo: one still, many steps.
    var stills: [ClosedRange<Int>] {
        var out: [ClosedRange<Int>] = []
        for (i, board) in boards.enumerated() {
            if let run = out.last, boards[run.upperBound].scene.pitch == board.scene.pitch, board.scene.style.live {
                out[out.count - 1] = run.lowerBound...i
            } else { out.append(i...i) }
        }
        return out
    }

    func transitionPlace(_ i: Int) -> String {
        let runs = stills
        let from = runs.firstIndex { $0.contains(i) } ?? 0
        let to = runs.firstIndex { $0.contains(i + 1) } ?? from
        if from == to {
            let step = i - runs[from].lowerBound + 1
            return "Slide \(from + 1), step \(step) to step \(step + 1)"
        }
        return "Slide \(from + 1) to slide \(to + 1)"
    }

    var duration: Double {
        Double(boards.count) * Self.hold + boards.dropLast().reduce(0) { $0 + $1.link.dur }
    }

    /// The one shape a film is made in: the commonest, and photos decide it.
    var exportAspect: Double {
        let shots = boards.filter { $0.scene.style.live }
        var counts: [(key: String, aspect: Double, n: Int)] = []
        for board in shots.isEmpty ? boards : shots {
            let v = board.shownView
            let aspect = v.height / v.width, key = String(format: "%.4f", aspect)
            if let i = counts.firstIndex(where: { $0.key == key }) { counts[i].n += 1 }
            else { counts.append((key, aspect, 1)) }
        }
        var best = counts[0]
        for c in counts where c.n > best.n { best = c }
        return best.aspect
    }
}

func coverView(_ v: CGRect, aspect: Double) -> CGRect {
    guard aspect > 0, v.width > 0, v.height > 0 else { return v }
    let w = min(v.width, v.height / aspect), h = min(v.height, v.width * aspect)
    return CGRect(x: v.midX - w / 2, y: v.midY - h / 2, width: w, height: h)
}

struct Library: Equatable, Sendable {
    var currentId: String
    var projects: [Project]
    var lastBoardIds: [String: String] = [:]
    var extra: JSONObject = [:]

    init(_ project: Project) {
        projects = [project]
        currentId = project.id
    }

    init?(json: JSON?) {
        guard let o = json?.object, let raw = o["projects"]?.array else { return nil }
        var seen = Set<String>()
        projects = raw.compactMap { Project(json: $0) }.filter { seen.insert($0.id).inserted }
        guard let first = projects.first else { return nil }
        currentId = o["currentId"]?.string.flatMap { seen.contains($0) ? $0 : nil } ?? first.id
        for (project, board) in o["lastBoardIds"]?.object ?? [:] where seen.contains(project) {
            if let id = board.string, !id.isEmpty { lastBoardIds[project] = id }
        }
        let known: Set = ["version", "currentId", "projects", "lastBoardIds"]
        extra = o.filter { !known.contains($0.key) }
    }

    var json: JSON {
        var o = extra
        o["version"] = .num(2)
        o["currentId"] = .str(currentId)
        o["projects"] = .arr(projects.map(\.json))
        if !lastBoardIds.isEmpty { o["lastBoardIds"] = .obj(lastBoardIds.mapValues { .str($0) }) }
        return .obj(o)
    }

    var newestFirst: [Project] { projects.sorted { $0.updated > $1.updated } }
}
