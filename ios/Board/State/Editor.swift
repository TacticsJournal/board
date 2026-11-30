import Observation
import SwiftUI

enum Tool: Equatable { case player, arrow, box, text, ball, cone, goal, measure }
enum Theme: String, CaseIterable { case system, light, dark }

struct Toast: Identifiable {
    let id = UUID()
    var text: String
    var undo: (() -> Void)?
}

/// What the next object starts as.
struct Defaults: Equatable {
    var playerColor = "#e02020"
    var nameSize = 18.0, playerSize = 13.0
    var showNumbers = true, facing = false, arms = false
    var arrow = (dash: Dash.solid, color: "#111111", width: 4.5, head: true)
    var measure = (color: "#111827", width: 3.0)
    var box = (shape: BoxShape.rect, fill: "#9ca3af", opacity: 0.25)
    var text = (bold: true, size: 22.0, color: "#111111")
    var bigGoal = false

    static func == (a: Defaults, b: Defaults) -> Bool { a.json == b.json }

    var json: JSON {
        .obj(["playerColor": .str(playerColor), "nameSize": .num(nameSize), "playerSize": .num(playerSize),
              "showNumbers": .bool(showNumbers),
              "arrow": .obj(["dash": .str(arrow.dash.rawValue), "color": .str(arrow.color),
                             "width": .num(arrow.width), "head": .bool(arrow.head)]),
              "measure": .obj(["color": .str(measure.color), "width": .num(measure.width)]),
              "box": .obj(["shape": .str(box.shape.rawValue), "fill": .str(box.fill), "opacity": .num(box.opacity)]),
              "text": .obj(["bold": .bool(text.bold), "size": .num(text.size), "color": .str(text.color)]),
              "goal": .str(bigGoal ? "normal" : "small")])
    }

    mutating func apply(_ j: JSON) {
        playerColor = normalizeHex(j["playerColor"]?.string) ?? playerColor
        nameSize = finite(j["nameSize"], nameSize, 8, 96)
        playerSize = finite(j["playerSize"], playerSize, 2, 100)
        showNumbers = !(j["showNumbers"]?.isFalse ?? false)
        arrow.dash = Dash(rawValue: j["arrow"]?["dash"]?.string ?? "") ?? arrow.dash
        arrow.color = normalizeHex(j["arrow"]?["color"]?.string) ?? arrow.color
        arrow.width = finite(j["arrow"]?["width"], arrow.width, 1, 30)
        arrow.head = !(j["arrow"]?["head"]?.isFalse ?? false)
        measure.color = normalizeHex(j["measure"]?["color"]?.string) ?? measure.color
        measure.width = finite(j["measure"]?["width"], measure.width, 1, 30)
        box.shape = BoxShape(rawValue: j["box"]?["shape"]?.string ?? "") ?? box.shape
        box.fill = normalizeHex(j["box"]?["fill"]?.string) ?? box.fill
        box.opacity = finite(j["box"]?["opacity"], box.opacity, 0, 1)
        text.bold = !(j["text"]?["bold"]?.isFalse ?? false)
        text.size = finite(j["text"]?["size"], text.size, 8, 200)
        text.color = normalizeHex(j["text"]?["color"]?.string) ?? text.color
        bigGoal = j["goal"]?.string == "normal"
    }
}

/// Everything the app is holding: the projects on this device, the board that
/// is open, what is selected on it, and what the next object will look like.
@MainActor @Observable
final class Editor {
    private(set) var library: Library
    /// Which board of the open project is on the canvas.
    private(set) var at = 0
    /// The open board's drawing. It is written back to its board as it changes.
    private(set) var scene: BoardScene { didSet { canvasChanged?() } }
    private(set) var selection: [String] = [] { didSet { canvasChanged?() } }
    var nodeEditing: String? { didSet { nodeIndex = nil } }
    var tool: Tool = .player
    var defaults = Defaults()
    var snapOn = true { didSet { savePrefs() } }
    var showPrevious = false { didSet { canvasChanged?() } }
    var toast: Toast?
    /// The angle being turned to, while a finger is on the handle.
    var turning: Double?
    var textEdit: TextEdit? { didSet { canvasChanged?() } }
    var editingNote = false
    /// The node being edited, when a line or zone's nodes are showing.
    var nodeIndex: Int? { didSet { canvasChanged?() } }
    var viewport = Viewport()

    // playback
    private(set) var frame: PlayFrame? { didSet { canvasChanged?() } }
    var isPlaying: Bool { frame != nil }
    @ObservationIgnored private var playLink: DisplayLoop?

    // teams
    var teams: [Team] = []
    var activeSide: TeamSide = .home

    // preferences
    var theme: Theme = .system { didSet { savePrefs(); themeChanged() } }
    var followTheme = true { didSet { savePrefs(); themeChanged() } }
    var systemDark = false { didSet { if systemDark != oldValue { themeChanged() } } }
    var sideOpen = false { didSet { savePrefs() } }
    var topBar = TopBar() { didSet { savePrefs() } }
    private(set) var pitchStyles: [String: JSON] = [:]

    @ObservationIgnored var canvasChanged: (() -> Void)?
    /// The library as it was when it last reached the disk is kept until a
    /// write succeeds, so a full disk never costs anyone a board.
    private(set) var saveFailed = false

    struct TextEdit: Identifiable, Equatable {
        var id: String?
        var at: Pt
        var text: String
    }

    private struct History {
        var undo: [BoardScene] = []
        var redo: [BoardScene] = []
    }
    private var histories: [String: History] = [:]
    @ObservationIgnored private var gesture: BoardScene?
    @ObservationIgnored private var gestureDepth = 0
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var lastAngle: [String: [PlayerMark: Double]] = [:]
    @ObservationIgnored private var loadingPrefs = true

    private static let libraryFile = "library.json", prefsFile = "prefs.json"

    init() {
        Backgrounds.load()
        let saved = Disk.read(Self.libraryFile)
        // a library that cannot be read is set aside rather than written over
        if Library(json: saved) == nil { Disk.setAside(Self.libraryFile) }
        let library = Library(json: saved) ?? Library(Project(boards: [Board(scene: BoardScene())]))
        self.library = library
        let project = library.projects.first { $0.id == library.currentId } ?? library.projects[0]
        let at = project.boards.firstIndex { $0.id == library.lastBoardIds[project.id] } ?? 0
        self.at = at
        scene = project.boards[at].scene
        loadPrefs()
        loadingPrefs = false
        syncDefaults(wasDark: false, wasLive: false, first: true)
    }

    // MARK: projects and boards

    private var projectIndex: Int { library.projects.firstIndex { $0.id == library.currentId } ?? 0 }
    var project: Project { library.projects[projectIndex] }
    var board: Board { project.boards[at] }
    var previousScene: BoardScene? { at > 0 ? project.boards[at - 1].scene : nil }

    func editProject(_ body: (inout Project) -> Void) {
        body(&library.projects[projectIndex])
        library.projects[projectIndex].touch()
        scheduleSave()
        canvasChanged?()
    }

    func editLibrary(_ body: (inout Library) -> Void) {
        body(&library)
        scheduleSave()
    }

    /// Put the open board's drawing back where its project keeps it.
    private func stash() {
        guard project.boards[at].scene != scene else { return }
        library.projects[projectIndex].boards[at].setScene(scene)
        library.projects[projectIndex].touch()
    }

    /// Finish whatever is under way while its own board is still open.
    private func settle() {
        endAllGestures()
        stash()
    }

    private func load() {
        library.lastBoardIds[library.currentId] = board.id
        let wasDark = scene.isDark, wasLive = scene.style.live
        selection = []
        nodeEditing = nil
        textEdit = nil
        scene = followedPaper(board.scene)
        syncDefaults(wasDark: wasDark, wasLive: wasLive)
        stash()
        scheduleSave()
    }

    func open(board index: Int) {
        guard project.boards.indices.contains(index) else { return }
        stopPlaying()
        guard index != at else { return }
        settle()
        at = index
        load()
    }

    func open(project id: String, board index: Int? = nil) {
        guard let next = library.projects.first(where: { $0.id == id }) else { return }
        stopPlaying()
        settle()
        library.currentId = id
        at = index.flatMap { next.boards.indices.contains($0) ? $0 : nil }
            ?? next.boards.firstIndex { $0.id == library.lastBoardIds[id] } ?? 0
        load()
    }

    /// Add a project and open it.
    func install(_ project: Project, board index: Int = 0) {
        stopPlaying()
        settle()
        library.projects.removeAll { $0.id == project.id }
        library.projects.append(project)
        library.currentId = project.id
        at = project.boards.indices.contains(index) ? index : 0
        load()
    }

    func newProject() {
        teams = []
        savePrefs()
        install(Project(boards: [Board(scene: blank(on: scene.pitch))]))
    }

    /// A blank board takes this one's paper, then follows the theme.
    func blank(on pitch: String) -> BoardScene {
        var s = BoardScene(pitch: pitch)
        s.paper = scene.paper
        s.look = scene.look
        return followedPaper(s)
    }

    func addBoard(after index: Int, blank: BoardScene? = nil) {
        stopPlaying()
        settle()
        var next = index
        editProject { next = $0.addBoard(after: index, blank: blank) }
        at = next
        load()
    }

    func removeBoard(_ index: Int) {
        guard project.boards.count > 1, project.boards.indices.contains(index) else { return }
        stopPlaying()
        settle()
        let before = project, opened = at
        library.projects[projectIndex].boards.remove(at: index)
        library.projects[projectIndex].touch()
        let reopened = index == opened
        if index < at || at >= project.boards.count { at -= 1 }
        if reopened { load() } else { scheduleSave(); canvasChanged?() }
        show("Board deleted.") { [weak self] in
            guard let self, project.id == before.id else { return }
            stopPlaying()
            settle()
            library.projects[projectIndex].boards.insert(before.boards[index], at: min(index, project.boards.count))
            at = min(index, project.boards.count - 1)
            library.projects[projectIndex].touch()
            load()
        }
    }

    func moveBoard(from: Int, to: Int) {
        stopPlaying()
        settle()
        let id = board.id
        library.projects[projectIndex].moveBoard(from: from, to: to)
        library.projects[projectIndex].touch()
        at = project.boards.firstIndex { $0.id == id } ?? 0
        scheduleSave()
        canvasChanged?()
    }

    func deleteProject(_ id: String) {
        stopPlaying()
        settle()
        library.projects.removeAll { $0.id == id }
        library.lastBoardIds[id] = nil
        if library.projects.isEmpty {
            library.projects = [Project(boards: [Board(scene: BoardScene())])]
        }
        if !library.projects.contains(where: { $0.id == library.currentId }) {
            library.currentId = library.newestFirst[0].id
            at = project.boards.firstIndex { $0.id == library.lastBoardIds[project.id] } ?? 0
            load()
        } else { scheduleSave() }
    }

    /// Add boards to the end of a project and open the first of them.
    func append(_ boards: [Board], to id: String) {
        guard let i = library.projects.firstIndex(where: { $0.id == id }), !boards.isEmpty else { return }
        stopPlaying()
        settle()
        let first = library.projects[i].boards.count
        if library.projects[i].boards[first - 1].link.isDefault {
            library.projects[i].boards[first - 1].link = .between(library.projects[i].boards[first - 1].scene, boards[0].scene)
        }
        library.projects[i].boards += boards.map { $0.copy(keepingLink: true) }
        library.projects[i].touch()
        open(project: id, board: first)
    }

    /// Add projects from a file, leaving out any that are already here.
    func importProjects(_ found: [Project]) -> Int {
        settle()
        func content(_ p: Project) -> [Board] { p.boards.map { var b = $0; b.id = ""; return b } }
        var added = 0
        for var project in found {
            let same = library.projects.filter { $0.name == project.name || $0.name.hasPrefix(project.name + " (") }
            if same.contains(where: { content($0) == content(project) }) { continue }
            let base = project.name
            var n = 2
            while library.projects.contains(where: { $0.name == project.name }) { project.name = "\(base) (\(n))"; n += 1 }
            library.projects.append(project)
            added += 1
        }
        if added > 0 { scheduleSave() }
        return added
    }

    func renameProject(_ id: String, _ name: String) {
        guard let i = library.projects.firstIndex(where: { $0.id == id }) else { return }
        let name = String(name.trimmed.prefix(80))
        library.projects[i].name = name.isEmpty ? Project.untitled : name
        library.projects[i].touch()
        scheduleSave()
    }

    func carry(to targets: [String]) {
        let ids = selection.isEmpty ? nil : Set(selection)
        let n = ids?.count ?? scene.objects.count
        guard n > 0, !targets.isEmpty else { return }
        settle()
        let projectId = project.id
        let result = library.projects[projectIndex].carry(ids, from: board.id, to: targets)
        scheduleSave()
        guard !result.added.isEmpty else { show("Those objects are already on those boards."); return }
        let boards = result.added.count
        show("Carried \(n) object\(n == 1 ? "" : "s") to \(boards) board\(boards == 1 ? "" : "s"). They stay on this board too.") { [weak self] in
            guard let self, let i = library.projects.firstIndex(where: { $0.id == projectId }) else { return }
            settle()
            library.projects[i].undoCarry(result.added)
            if projectId == library.currentId, result.added[board.id] != nil { scene = board.scene }
            scheduleSave()
            show("Carry undone.")
        }
    }

    // MARK: changing the board

    var canUndo: Bool { !(histories[board.id]?.undo.isEmpty ?? true) }
    var canRedo: Bool { !(histories[board.id]?.redo.isEmpty ?? true) }

    private func record(_ before: BoardScene) {
        var h = histories[board.id] ?? History()
        h.undo.append(before)
        if h.undo.count > 100 { h.undo.removeFirst() }
        h.redo = []
        histories[board.id] = h
    }

    /// One change. Inside a gesture, the whole gesture is the undo step.
    func apply(_ body: (inout BoardScene) -> Void) {
        var next = scene
        body(&next)
        guard next != scene else { return }
        if gestureDepth == 0 { record(scene) }
        put(next)
    }

    private func put(_ next: BoardScene) {
        let wasDark = scene.isDark, wasLive = scene.style.live, wasPitch = scene.pitch
        scene = next
        pruneSelection()
        if wasDark != next.isDark || wasPitch != next.pitch { syncDefaults(wasDark: wasDark, wasLive: wasLive) }
        scheduleSave()
    }

    private func pruneSelection() {
        let ids = Set(scene.objects.map(\.id))
        if selection.contains(where: { !ids.contains($0) }) { selection = selection.filter(ids.contains) }
        if let n = nodeEditing, !ids.contains(n) { nodeEditing = nil }
    }

    func beginGesture() {
        if gestureDepth == 0 { gesture = scene; gestureBoards = [:] }
        gestureDepth += 1
    }

    func endGesture() {
        guard gestureDepth > 0 else { return }
        gestureDepth -= 1
        guard gestureDepth == 0, let before = gesture else { return }
        gesture = nil
        if before != scene { record(before) }
    }

    /// Put the board back as it was when the gesture began.
    func cancelGesture() {
        guard gestureDepth > 0, let before = gesture else { return }
        gestureDepth = 0
        gesture = nil
        put(before)
    }

    private func endAllGestures() {
        gestureDepth = min(gestureDepth, 1)
        endGesture()
    }

    func undo() { step(\.undo, \.redo) }
    func redo() { step(\.redo, \.undo) }

    private func step(_ from: WritableKeyPath<History, [BoardScene]>, _ to: WritableKeyPath<History, [BoardScene]>) {
        stopPlaying()
        endAllGestures()
        guard var h = histories[board.id], let next = h[keyPath: from].popLast() else { return }
        h[keyPath: to].append(scene)
        histories[board.id] = h
        put(next)
    }

    // MARK: selection

    var selected: Obj? { selection.count == 1 ? scene.object(selection[0]) : nil }
    var selectedObjects: [Obj] {
        let ids = Set(selection)
        return scene.objects.filter { ids.contains($0.id) }
    }

    /// Choosing one of a group chooses all of it.
    func select(_ ids: [String], whole: Bool = true) {
        var next = ids
        if whole {
            let groups = Set(scene.objects.filter { ids.contains($0.id) }.compactMap(\.group))
            if !groups.isEmpty {
                next = scene.objects.filter { ids.contains($0.id) || $0.group.map(groups.contains) ?? false }.map(\.id)
            }
        }
        if next != selection { selection = next }
        if nodeEditing != nil, next != [nodeEditing!] { nodeEditing = nil }
    }

    func toggle(_ id: String) {
        let group = scene.object(id)?.group
        let ids = group == nil ? [id] : scene.objects.filter { $0.group == group }.map(\.id)
        select(selection.contains(id) ? selection.filter { !ids.contains($0) } : selection + ids, whole: false)
    }

    /// Change every selected object in one undo step.
    func style(_ body: (inout Obj) -> Void) {
        let ids = Set(selection)
        apply { s in
            for i in s.objects.indices where ids.contains(s.objects[i].id) { body(&s.objects[i]) }
        }
    }

    func add(_ o: Obj) {
        apply { $0.objects.insertByTier(o); $0.objects.trackBall() }
        select([o.id])
    }

    func deleteSelection() {
        let ids = Set(selection)
        apply { s in s.objects.removeAll { ids.contains($0.id) } }
        select([])
    }

    func duplicateSelection() {
        let ids = Set(selection)
        var groups: [String: String] = [:], made: [String] = []
        apply { s in
            var out: [Obj] = []
            for o in s.objects {
                out.append(o)
                guard ids.contains(o.id) else { continue }
                var copy = o
                copy.id = uid()
                copy.mirrorOf = nil
                copy.onPitch = nil
                if let g = o.group {
                    let next = groups[g] ?? uid("g")
                    groups[g] = next
                    copy.group = next
                }
                copy.move(Pt(x: 16, y: 16))
                out.append(copy)
                made.append(copy.id)
            }
            s.objects = out
        }
        select(made)
    }

    func nudge(_ d: Pt) {
        let ids = Set(selection)
        apply { s in
            for i in s.objects.indices where ids.contains(s.objects[i].id) { s.objects[i].move(d) }
            s.objects.trackBall()
        }
    }

    func reorder(forward: Bool) {
        let ids = Set(selection)
        apply { s in
            let n = s.objects.count
            guard n > 1 else { return }
            for i in forward ? Array((0..<(n - 1)).reversed()) : Array(1..<n) {
                let j = forward ? i + 1 : i - 1
                if ids.contains(s.objects[i].id), !ids.contains(s.objects[j].id) { s.objects.swapAt(i, j) }
            }
        }
    }

    var canFlip: Bool { selection.count > 1 || selected?.type == .arrow || selected?.type == .box }

    private func selectionCentre() -> Pt {
        CGRect(enclosing: selectedObjects.map(\.centre)).centre
    }

    func flipSelection() {
        let c = selectionCentre(), ids = Set(selection)
        apply { s in
            for i in s.objects.indices where ids.contains(s.objects[i].id) { s.objects[i].mirrorX(c.x) }
            s.objects.trackBall()
        }
    }

    func rotateSelection(_ deg: Double = 45) {
        let c = selectionCentre(), ids = Set(selection)
        apply { s in
            for i in s.objects.indices where ids.contains(s.objects[i].id) { s.objects[i].rotate(deg, about: c) }
            s.objects.trackBall()
        }
    }

    var isGrouped: Bool {
        guard let g = selectedObjects.first?.group else { return false }
        return selectedObjects.allSatisfy { $0.group == g }
    }

    func toggleGroup() {
        guard selection.count > 1 else { return }
        let id = isGrouped ? nil : uid("g")
        style { $0.group = id }
    }

    // MARK: placing and typing

    /// What a tap on an empty part of the board does.
    func place(_ p: Pt) {
        switch tool {
        case .ball, .cone, .goal:
            var o = Obj(tool == .ball ? .ball : tool == .cone ? .cone : .goal, at: p)
            o.size = tool == .ball ? 20 : tool == .cone ? 30 : defaults.bigGoal ? 160 : 55
            o.bigGoal = tool == .goal && defaults.bigGoal
            if tool != .goal { tool = .player }
            add(o)
        case .text: textEdit = TextEdit(id: nil, at: p, text: "")
        default: break
        }
    }

    func editText(_ id: String) {
        guard let o = scene.object(id), o.type == .text else { return }
        textEdit = TextEdit(id: id, at: o.p, text: o.text)
    }

    func finishText() {
        guard let edit = textEdit else { return }
        textEdit = nil
        let text = boundedText(edit.text, 500).trimmed
        if let id = edit.id {
            apply { s in
                guard let i = s.index(id) else { return }
                if text.isEmpty { s.objects.remove(at: i) } else { s.objects[i].text = text }
            }
        } else if !text.isEmpty {
            var o = Obj(.text, at: edit.at)
            o.text = text
            (o.bold, o.size, o.color) = defaults.text
            add(o)
        }
    }

    // MARK: nodes

    var nodePath: (nodes: [PathNode], closed: Bool)? {
        guard let o = scene.object(nodeEditing) else { return nil }
        return o.type == .arrow ? (o.arrowNodes, false) : o.type == .box ? (o.boxNodes, true) : nil
    }

    func editNodes() {
        guard let o = selected, o.type == .arrow || o.type == .box else { return }
        nodeEditing = o.id
    }

    func changeNodes(_ body: (inout [PathNode], Bool) -> Void) {
        guard let path = nodePath, let id = nodeEditing else { return }
        var nodes = path.nodes
        body(&nodes, path.closed)
        guard nodes != path.nodes else { return }
        apply { s in
            guard let i = s.index(id) else { return }
            if path.closed { s.objects[i].corners = nodes; s.objects[i].syncBox() }
            else { s.objects[i].points = nodes; s.objects[i].syncArrow() }
        }
    }

    func addNode(at hit: PathHit) {
        guard nodePath != nil, selected?.measure != true else { return }
        var at: Int?
        changeNodes { nodes, _ in at = nodes.insert(at: hit) }
        nodeIndex = at
    }

    var canRemoveNode: Bool {
        guard let path = nodePath, let i = nodeIndex, path.nodes.indices.contains(i),
              selected?.measure != true else { return false }
        return path.nodes.count > 3 // the website's least for both a line and a zone
    }

    func removeNode() {
        guard canRemoveNode, let i = nodeIndex else { return }
        changeNodes { nodes, _ in nodes.remove(at: i) }
        nodeIndex = nil
    }

    // MARK: project-wide sizes and marks

    enum SizeKind { case player, name, text }

    func size(_ kind: SizeKind) -> Double {
        func first(_ type: ObjType, _ value: (Obj) -> Double) -> Double? {
            let chosen = selected.flatMap { $0.type == type ? $0 : nil }
            return (chosen ?? scene.objects.first { $0.type == type }).map(value)
        }
        switch kind {
        case .player: return first(.player, \.r) ?? defaults.playerSize
        case .name: return first(.player, \.nameSize) ?? defaults.nameSize
        case .text: return first(.text, \.size) ?? defaults.text.size
        }
    }

    func setSize(_ kind: SizeKind, _ raw: Double) {
        let old = size(kind)
        switch kind {
        case .player:
            let v = raw.rounded().clamped(2, 100)
            guard v != old else { return }
            let ratio = v / old
            func scaled(_ n: Double, _ lo: Double, _ hi: Double) -> Double {
                ((n * ratio * 100).rounded() / 100).clamped(lo, hi)
            }
            defaults.playerSize = v
            defaults.arrow.width = scaled(defaults.arrow.width, 1, 30)
            defaults.measure.width = scaled(defaults.measure.width, 1, 30)
            changeEveryBoard("Every player in this project matches now.") { o in
                switch o.type {
                case .player: o.r = v
                case .ball, .cone: o.size = scaled(o.size, 6, 120)
                case .goal: o.size = scaled(o.size, 10, 400)
                case .marker: o.w = scaled(o.w, 12, 240)
                case .arrow: o.width = scaled(o.width, 1, 30)
                default: break
                }
            }
        case .name:
            let v = raw.rounded().clamped(8, 96)
            defaults.nameSize = v
            changeEveryBoard("Every name in this project matches now.") { if $0.type == .player { $0.nameSize = v } }
        case .text:
            let v = raw.rounded().clamped(8, 200)
            defaults.text.size = v
            changeEveryBoard("Every label in this project matches now.") { if $0.type == .text { $0.size = v } }
        }
    }

    /// The open board takes one undo step. The others change where they are,
    /// and the message that says so can put them all back.
    private func changeEveryBoard(_ message: String, _ change: (inout Obj) -> Void) {
        let projectId = project.id, openId = board.id, before = scene
        // a message from the same drag keeps the boards as they were before it
        let earlier = gestureDepth > 0 ? gestureBoards : [:]
        apply { $0.objects.mutateEach(change) }
        let after = scene
        var changed = earlier
        for i in project.boards.indices where i != at {
            let old = project.boards[i].scene
            var next = old
            next.objects.mutateEach(change)
            guard next != old else { continue }
            let id = project.boards[i].id
            changed[id] = (changed[id]?.before ?? old, next)
            library.projects[projectIndex].boards[i].scene = next
        }
        if gestureDepth > 0 { gestureBoards = changed } else { gestureBoards = [:] }
        guard !changed.isEmpty else { return }
        library.projects[projectIndex].touch()
        scheduleSave()
        let start = gestureDepth > 0 ? gesture ?? before : before
        show(message) { [weak self] in
            guard let self, let p = library.projects.firstIndex(where: { $0.id == projectId }) else { return }
            settle()
            for i in library.projects[p].boards.indices {
                let id = library.projects[p].boards[i].id
                if id == openId, library.projects[p].boards[i].scene == after {
                    library.projects[p].boards[i].scene = start
                } else if let c = changed[id], library.projects[p].boards[i].scene == c.after {
                    library.projects[p].boards[i].scene = c.before
                }
            }
            if projectId == library.currentId, board.scene != scene { record(scene); put(board.scene) }
            scheduleSave()
        }
    }
    @ObservationIgnored private var gestureBoards: [String: (before: BoardScene, after: BoardScene)] = [:]

    func toggleNumbers() {
        let on = !(selected?.type == .player ? selected!.showLabel : defaults.showNumbers)
        defaults.showNumbers = on
        changeEveryBoard("Numbers are \(on ? "on" : "off") for this project.") { if $0.type == .player { $0.showLabel = on } }
    }

    func markIsOn(_ mark: PlayerMark) -> Bool {
        if let s = selected, s.type == .player { return s[mark] != nil }
        return mark == .facing ? defaults.facing : defaults.arms
    }

    private func startAngle(_ o: Obj, _ mark: PlayerMark, _ pitch: String) -> Double {
        let away = teams.first { $0.side == .away }?.name
        return o[mark] ?? lastAngle[o.id]?[mark]
            ?? attackAngle(Pitch.find(pitch), away: o.team != nil && o.team == away)
    }

    func toggleMark(_ mark: PlayerMark) {
        let on = !markIsOn(mark)
        if mark == .facing { defaults.facing = on } else { defaults.arms = on }
        let word = mark == .facing ? (on ? "has a head" : "Heads are off") : (on ? "has arms" : "Arms are off")
        let pitch = scene.pitch
        var remembered = lastAngle
        changeEveryBoard(on ? "Every player in this project \(word) now." : "\(word) for this project.") { [self] o in
            guard o.type == .player else { return }
            if on { o[mark] = startAngle(o, mark, pitch) } else {
                if let angle = o[mark] { remembered[o.id, default: [:]][mark] = angle }
                o[mark] = nil
                o.trackBall.removeAll { $0 == mark }
            }
        }
        lastAngle = remembered
    }

    /// Point one player at the ball, and keep them looking at it.
    func lookAtBall(_ id: String) {
        guard scene.objects.contains(where: { $0.type == .ball }) else { show("Put a ball on the board first."); return }
        guard let i = scene.index(id), scene.objects[i].type == .player else { return }
        let marks = PlayerMark.allCases.filter { scene.objects[i][$0] != nil }
        guard !marks.isEmpty else { show("Turn on facing or arms first."); return }
        apply { $0.objects[i].trackBall = marks; $0.objects.trackBall() }
        show("Player is looking at the ball.") { [weak self] in self?.undo() }
    }

    func everyoneLooksAtBall(_ mark: PlayerMark) {
        guard scene.objects.contains(where: { $0.type == .ball }) else { show("Put a ball on the board first."); return }
        let n = scene.objects.filter { $0.type == .player }.count
        guard n > 0 else { return }
        if mark == .facing { defaults.facing = true } else { defaults.arms = true }
        let pitch = scene.pitch
        apply { s in
            for i in s.objects.indices where s.objects[i].type == .player {
                s.objects[i][mark] = startAngle(s.objects[i], mark, pitch)
                if !s.objects[i].trackBall.contains(mark) { s.objects[i].trackBall.append(mark) }
            }
            s.objects.trackBall()
        }
        show("\(n) player\(n == 1 ? "" : "s") looking at the ball.") { [weak self] in self?.undo() }
    }

    // MARK: pitch, paper and the styles they start with

    private func stylesKey(_ s: BoardScene) -> String { s.isDark ? "\(s.pitch)@dark" : s.pitch }

    func sizes(_ id: String) -> BoardSizes {
        let base = Pitch.find(id).sizes
        guard let saved = pitchStyles[id] else { return base }
        var d = Defaults()
        (d.playerSize, d.nameSize, d.arrow.width, d.measure.width, d.text.size) =
            (base.player, base.name, base.arrow, base.measure, base.text)
        d.apply(saved)
        return BoardSizes(player: d.playerSize, name: d.nameSize, arrow: d.arrow.width, measure: d.measure.width, text: d.text.size)
    }

    func setPitch(_ id: String) {
        guard id != scene.pitch else { return }
        apply { $0.setPitch(id, from: sizes($0.pitch), to: sizes(id)) }
    }

    func setPaper(_ paper: Paper) { apply { $0.setPaper(paper) } }

    static func arrowWidths(live: Bool) -> [Double] { live ? [2, 3, 4.5] : [3, 4.5, 6.5] }

    private func syncDefaults(wasDark: Bool, wasLive: Bool, first: Bool = false) {
        let dark = scene.isDark, live = scene.style.live
        if dark != wasDark {
            let text = defaults.text.color, measure = defaults.measure.color
            if text == (dark ? "#111111" : "#ffffff") { defaults.text.color = dark ? "#ffffff" : "#111111" }
            if measure == (dark ? "#111827" : "#ffffff") { defaults.measure.color = dark ? "#ffffff" : "#111827" }
        }
        if let saved = pitchStyles[stylesKey(scene)] { defaults.apply(saved); return }
        let s = scene.style.sizes
        defaults.playerSize = s.player
        defaults.nameSize = s.name
        defaults.text.size = s.text
        let light = live || dark
        if defaults.arrow.color == (light ? "#111111" : "#ffffff") { defaults.arrow.color = light ? "#ffffff" : "#111111" }
        if first { defaults.arrow.width = s.arrow } else if live != wasLive {
            let at = Self.arrowWidths(live: wasLive).firstIndex(of: defaults.arrow.width) ?? 1
            defaults.arrow.width = Self.arrowWidths(live: live)[at]
        }
    }

    func saveStyles() {
        pitchStyles[stylesKey(scene)] = defaults.json
        savePrefs()
        show("New boards on \(scene.style.label) will start with these styles.")
    }

    func resetStyles() {
        guard pitchStyles[stylesKey(scene)] != nil || defaults != originalStyles else {
            show("This pitch is already on the original styles.")
            return
        }
        pitchStyles[stylesKey(scene)] = nil
        defaults = originalStyles
        savePrefs()
        show("\(scene.style.label) is back to the original styles.")
    }

    private var originalStyles: Defaults {
        var d = Defaults()
        let s = scene.style.sizes
        (d.playerSize, d.nameSize, d.arrow.width, d.text.size) = (s.player, s.name, s.arrow, s.text)
        if scene.isDark || scene.style.live { d.arrow.color = "#ffffff" }
        if scene.isDark { d.text.color = "#ffffff"; d.measure.color = "#ffffff" }
        d.facing = defaults.facing
        d.arms = defaults.arms
        return d
    }

    // MARK: theme

    var isDark: Bool { theme == .system ? systemDark : theme == .dark }

    /// Only boards on white or dark paper move with the theme.
    private func followedPaper(_ s: BoardScene) -> BoardScene {
        guard followTheme, s.style.hasPapers, s.paper == .white || s.paper == .dark else { return s }
        var next = s
        next.setPaper(isDark ? .dark : .white)
        return next
    }

    private func themeChanged() {
        guard !loadingPrefs else { return }
        let next = followedPaper(scene)
        if next != scene { put(next) }
    }

    // MARK: playback

    func togglePlay() { isPlaying ? stopPlaying() : play() }

    private func play() {
        settle()
        guard project.boards.count > 1 else { return }
        select([])
        let p = project, start = Double(at) * Project.hold + p.boards[..<at].reduce(0) { $0 + $1.link.dur }
        let from = at == p.boards.count - 1 ? 0 : start
        playLink = DisplayLoop { [weak self] ms in
            guard let self else { return }
            let t = from + ms
            if t >= p.duration {
                stopPlaying()
                open(board: p.boards.count - 1)
            } else { frame = p.frame(at: t) }
        }
    }

    func stopPlaying() {
        playLink?.stop()
        playLink = nil
        if frame != nil { frame = nil }
    }

    // MARK: messages

    func show(_ text: String, undo: (() -> Void)? = nil) { toast = Toast(text: text, undo: undo) }

    // MARK: saving

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    func save() {
        saveTask?.cancel()
        // a drag is not finished work, so it is saved when it ends
        if gestureDepth > 0 { scheduleSave(); return }
        stash()
        writeLibrary()
    }

    /// The app is going away, so a drag is saved as it stands.
    func saveNow() {
        saveTask?.cancel()
        stash()
        writeLibrary()
    }

    private func writeLibrary() {
        let ok = Disk.write(Self.libraryFile, library.json)
        if !ok, !saveFailed { show("This board could not be saved. Free up some space on this device.") }
        saveFailed = !ok
    }

    func savePrefs() {
        guard !loadingPrefs else { return }
        Disk.write(Self.prefsFile, .obj([
            "snap": .bool(snapOn), "theme": .str(theme.rawValue), "followTheme": .bool(followTheme),
            "sideOpen": .bool(sideOpen), "topBar": topBar.json, "pitchStyles": .obj(pitchStyles),
            "teams": .arr(teams.map(\.json)),
        ]))
    }

    private func loadPrefs() {
        guard let j = Disk.read(Self.prefsFile) else { return }
        snapOn = !(j["snap"]?.isFalse ?? false)
        theme = Theme(rawValue: j["theme"]?.string ?? "") ?? .system
        followTheme = !(j["followTheme"]?.isFalse ?? false)
        sideOpen = j["sideOpen"]?.isTrue ?? false
        topBar = TopBar(json: j["topBar"])
        pitchStyles = j["pitchStyles"]?.object ?? [:]
        var sides = Set<TeamSide>()
        teams = (j["teams"]?.array ?? []).compactMap { Team(json: $0) }.filter { sides.insert($0.side).inserted }
    }
}

/// Calls back on every screen refresh with the milliseconds since it started.
@MainActor
final class DisplayLoop: NSObject {
    private var link: CADisplayLink?
    private var start: CFTimeInterval?
    private let tick: (Double) -> Void

    init(_ tick: @escaping (Double) -> Void) {
        self.tick = tick
        super.init()
        link = CADisplayLink(target: self, selector: #selector(fire))
        link?.add(to: .main, forMode: .common)
    }
    @objc private func fire(_ link: CADisplayLink) {
        if start == nil { start = link.timestamp }
        tick((link.timestamp - start!) * 1000)
    }
    func stop() { link?.invalidate(); link = nil }
}

/// The buttons above the board. This belongs to the device, not to a project.
struct TopBar: Equatable {
    static let shipped = ["snap", "export", "previous-board", "undo", "play", "redo", "boards", "more", "note"]
    var order = TopBar.shipped
    var hidden: Set<String> = []

    init() {}
    init(json: JSON?) {
        guard let saved = json?["order"]?.array?.compactMap(\.string) else { return }
        var seen = Set<String>()
        order = saved.filter { Self.shipped.contains($0) && seen.insert($0).inserted }
        hidden = Set(json?["hidden"]?.array?.compactMap(\.string) ?? []).intersection(Self.shipped).subtracting(["more"])
        for (i, id) in Self.shipped.enumerated() where !seen.contains(id) {
            seen.insert(id)
            let after = Self.shipped[..<i].last { order.contains($0) }.flatMap { order.firstIndex(of: $0) }
            order.insert(id, at: after.map { $0 + 1 } ?? order.count)
        }
    }
    var json: JSON {
        .obj(["version": .num(1), "order": .arr(order.map { .str($0) }), "hidden": .arr(order.filter(hidden.contains).map { .str($0) })])
    }
    var visible: [String] { order.filter { !hidden.contains($0) } }

    mutating func move(_ id: String, _ delta: Int) {
        guard let i = order.firstIndex(of: id), order.indices.contains(i + delta) else { return }
        order.swapAt(i, i + delta)
    }
}
