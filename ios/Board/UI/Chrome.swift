import Observation
import SwiftUI

enum Room: String, CaseIterable { case settings, shapes, text, styles, slides }
enum Category: String, CaseIterable { case players, arrows, zones, equipment }

enum Sheet: Identifiable, Equatable {
    case share, export, boardSettings, teams, addBoard(after: Int), transition(Int), incoming
    var id: String { "\(self)" }
}

/// Which panels and screens are showing. None of it is saved.
@MainActor @Observable
final class Chrome {
    let editor: Editor
    var room: Room = .shapes
    var panelOpen = true
    var category: Category = .players
    /// Where the shapes panel should scroll to.
    var scrollTarget: Category?
    var picking = false
    var pickerOverride: PickTarget?
    var styleTab: String?
    var sheet: Sheet?
    var settings: SettingsPage?
    var boardsOpen = false
    var boardsShowProjects = false
    /// The boards chosen for a carry, while they are being chosen.
    var carryTargets: Set<String>?
    var incoming: Incoming?
    var moreOpen = false
    var watching = false
    var wide = false
    var photoUse: PhotoUse?
    /// Goes up when the saved backgrounds change, so lists of them redraw.
    var backgroundsChanged = 0
    var appearance: AppearancePage?
    private var roomBeforeStyles: Room = .shapes
    private var openBeforeStyles = true

    /// What the photo being chosen is for.
    enum PhotoUse: Equatable { case still, background(Bool), newBoard(after: Int) }

    enum AppearancePage { case home, font }

    init(_ editor: Editor) { self.editor = editor }

    /// What Styles would change: the one kind of thing that is selected.
    var subject: ObjType? {
        let types = Set(editor.selectedObjects.map(\.type))
        guard types.count == 1, let type = types.first,
              [.player, .arrow, .box, .text, .goal, .marker].contains(type) else { return nil }
        return type
    }

    /// In the wide layout, text is styled above the board, not beside it.
    var hasSide: Bool { room == .shapes || room == .slides }

    func openBoards(projects: Bool = false) {
        editor.stopPlaying()
        editor.select([])
        boardsShowProjects = projects
        withAnimation(.drawer) { boardsOpen = true }
    }

    /// Open Boards to choose which boards a carry lands on.
    func chooseCarry() {
        guard let next = laterBoards.first else { return }
        carryTargets = [next]
        boardsShowProjects = false
        withAnimation(.drawer) { boardsOpen = true }
    }
    func closeBoards() {
        withAnimation(.drawer) { boardsOpen = false }
        carryTargets = nil
    }

    /// A project from a link, waiting to be put somewhere.
    struct Incoming { var name: String, project: Project }

    func offer(_ name: String, _ project: Project) {
        showBoard()
        incoming = Incoming(name: name, project: project)
        sheet = .incoming
    }

    func importFile(_ url: URL) {
        showBoard()
        let open = url.startAccessingSecurityScopedResource()
        defer { if open { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), let found = BoardsFile.read(data) else {
            editor.show("That file is not a Board file.")
            return
        }
        let added = editor.importProjects(found)
        editor.show(added == 0 ? "Everything in that file is already here."
            : "Imported \(added) project\(added == 1 ? "" : "s").")
        if added > 0 { openBoards(projects: true) }
    }

    /// Leave every screen that covers the board.
    private func showBoard() {
        settings = nil
        sheet = nil
        watching = false
        editor.editingNote = false
        closeBoards()
    }

    func usePhoto(_ image: UIImage?, _ use: PhotoUse) {
        let broadcast = use != .background(false)
        guard let image, let item = Backgrounds.add(image, broadcast: broadcast) else {
            editor.show("That image could not be saved on this device.")
            return
        }
        backgroundsChanged += 1
        if case .newBoard(let after) = use {
            var blank = editor.blank(on: item.id)
            // a still is of the same match as the board it follows
            let boards = editor.project.boards
            if blank.style.live, !boards.isEmpty {
                let source = max(0, min(after, boards.count - 1))
                blank.match = source == editor.at ? editor.scene.match : boards[source].scene.match
                blank.match.showTeams = false
            }
            editor.addBoard(after: after, blank: blank)
            closeBoards()
        } else {
            editor.setPitch(item.id)
            if use == .still { editor.show("Match still added.") }
        }
    }

    func tap(_ next: Room) {
        withAnimation(.drawer) {
            picking = false
            pickerOverride = nil
            if next == room, panelOpen { panelOpen = false; return }
            show(next)
        }
    }

    func show(_ next: Room) {
        room = next
        panelOpen = true
        appearance = nil
        if next == .text { editor.select([]); editor.tool = .text; styleTab = nil }
        else if next != .styles, editor.tool == .text { editor.tool = .player }
    }

    func selectionChanged() {
        styleTab = nil
        picking = false
        pickerOverride = nil
        guard !wide else { return }
        withAnimation(.drawer) {
            if subject != nil {
                if room != .styles {
                    roomBeforeStyles = room
                    openBeforeStyles = panelOpen
                    room = .styles
                    panelOpen = true
                }
            } else if room == .styles {
                room = roomBeforeStyles
                panelOpen = openBeforeStyles
            }
        }
    }

    /// Choose a tool from the shapes panel.
    func use(_ tool: Tool, _ set: (inout Defaults) -> Void = { _ in }) {
        editor.select([])
        set(&editor.defaults)
        editor.tool = tool
    }

    func pick(_ c: Category) {
        category = c
        scrollTarget = c
        editor.select([])
        switch c {
        case .players: editor.tool = .player
        case .arrows: editor.tool = .arrow
        case .zones: editor.tool = .box
        case .equipment: editor.tool = .ball
        }
    }

    var laterBoards: [String] { Array(editor.project.boards.dropFirst(editor.at + 1).map(\.id)) }
    func carryForward() { editor.carry(to: laterBoards) }

    // MARK: colour

    /// Something that takes a colour from the picker.
    struct PickTarget { var get: () -> String; var set: (String) -> Void }

    var pickTarget: PickTarget {
        if let pickerOverride { return pickerOverride }
        let e = editor
        if room == .styles, subject == .player {
            return PickTarget(get: { e.selectedObjects.first { $0.type == .player }?.color ?? e.defaults.playerColor },
                              set: { hex in e.style { if $0.type == .player { $0.color = hex } } })
        }
        if room == .styles || room == .text || e.tool == .text {
            let tabs = styleTabs
            if let tab = tabs.first(where: { $0.id == styleTab }) ?? tabs.first { return tab.color }
        }
        switch e.tool {
        case .arrow: return PickTarget(get: { e.defaults.arrow.color }, set: { e.defaults.arrow.color = $0 })
        case .box: return PickTarget(get: { e.defaults.box.fill }, set: { e.defaults.box.fill = $0 })
        case .measure: return PickTarget(get: { e.defaults.measure.color }, set: { e.defaults.measure.color = $0 })
        default: break
        }
        if let team = e.activeTeam {
            return PickTarget(get: { e.kit(team.side) }, set: { e.setKit(team.side, $0) })
        }
        return PickTarget(get: { e.defaults.playerColor }, set: { e.defaults.playerColor = $0 })
    }

    // MARK: styles

    struct Choice: Identifiable {
        enum Art { case arrow(Dash, Bool), border(Bool), letter(Bool) }
        var id: String { title }
        var title: String, art: Art, on: Bool, run: () -> Void
    }
    struct Slide {
        var low: String, high: String
        var range: ClosedRange<Double>, step: Double, value: Double
        var unit: String?
        var set: (Double) -> Void
    }
    struct StyleTab: Identifiable {
        var id: String, label: String
        var choices: [Choice] = []
        var slide: Slide?
        var color: PickTarget
        var reset = false
    }

    func setLook(_ key: String, _ value: JSON) { editor.apply { $0.look[key] = value } }

    private func finish(_ key: String, _ value: JSON, _ set: @escaping (inout Obj) -> Void) {
        if let subject { editor.style { if $0.type == subject { set(&$0) } } } else { setLook(key, value) }
    }
    private func change(_ type: ObjType, _ set: @escaping (inout Obj) -> Void) {
        editor.style { if $0.type == type { set(&$0) } }
    }

    /// A tab for each thing that can be changed about what is selected, or
    /// about what the tool will draw next.
    var styleTabs: [StyleTab] {
        let e = editor, look = e.scene.look
        let first = subject.flatMap { type in e.selectedObjects.first { $0.type == type } }
        let kind = first?.type ?? (e.tool == .arrow || e.tool == .measure ? .arrow : e.tool == .box ? .box : e.tool == .text ? .text : nil)
        func auto(_ key: String, _ other: String) -> String { look.str(key) == "auto" ? other : look.str(key) }

        switch kind {
        case .arrow:
            let o = first, measure = o?.measure ?? (e.tool == .measure)
            let d = e.defaults.arrow
            let widths = Editor.arrowWidths(live: !measure && e.scene.style.live)
            let color = PickTarget(
                get: { o?.color ?? (measure ? e.defaults.measure.color : e.defaults.arrow.color) },
                set: { [self] hex in
                    if o != nil { change(.arrow) { $0.color = hex } }
                    else if measure { e.defaults.measure.color = hex } else { e.defaults.arrow.color = hex }
                })
            let width = Slide(low: "Thin", high: "Thick", range: widths[0]...widths[2], step: 0.5,
                              value: o?.width ?? (measure ? e.defaults.measure.width : d.width)) { [self] v in
                if o != nil { change(.arrow) { $0.width = v } }
                else if measure { e.defaults.measure.width = v } else { e.defaults.arrow.width = v }
            }
            if measure { return [StyleTab(id: "line", label: "Line", slide: width, color: color, reset: true)] }
            let dash = o?.dash ?? d.dash, head = o?.head ?? d.head
            return [
                StyleTab(id: "line", label: "Line", choices: Dash.allCases.map { v in
                    Choice(title: "\(v.rawValue.capitalized) line", art: .arrow(v, true), on: v == dash) { [self] in
                        if o != nil { change(.arrow) { $0.dash = v } } else { e.defaults.arrow.dash = v }
                    }
                }, slide: width, color: color, reset: true),
                StyleTab(id: "head", label: "Head", choices: [true, false].map { v in
                    Choice(title: v ? "Arrow head" : "No head", art: .arrow(.solid, v), on: v == head) { [self] in
                        if o != nil { change(.arrow) { $0.head = v } } else { e.defaults.arrow.head = v }
                    }
                }, slide: Slide(low: "Small", high: "Large", range: 0.3...3, step: 0.05, value: look.num("arrow.head")) { [self] in
                    setLook("arrow.head", .num($0))
                }, color: color, reset: true),
                StyleTab(id: "shadow", label: "Shadow", slide: Slide(
                    low: "Off", high: "Dark", range: 0...6, step: 0.25,
                    value: o?.shadow ?? look.num("arrow.shadow")) { [self] v in
                        finish("arrow.shadow", .num(v)) { $0.shadow = v }
                    }, color: color, reset: true),
            ]
        case .box:
            let o = first
            let fill = o?.color ?? e.defaults.box.fill
            let dashed = o?.borderDashed ?? (look.str("zone.borderStyle") == "dashed")
            return [
                StyleTab(id: "fill", label: "Fill", slide: (o?.shape ?? e.defaults.box.shape) == .outline ? nil : Slide(
                    low: "Off", high: "Opaque", range: 0.05...1, step: 0.05, value: o?.opacity ?? e.defaults.box.opacity) { [self] v in
                        if o != nil { change(.box) { $0.opacity = v } } else { e.defaults.box.opacity = v }
                    }, color: PickTarget(get: { fill }, set: { [self] hex in
                        if o != nil { change(.box) { $0.color = hex } } else { e.defaults.box.fill = hex }
                    })),
                StyleTab(id: "border", label: "Border", choices: [false, true].map { v in
                    Choice(title: v ? "Dashed border" : "Solid border", art: .border(v), on: v == dashed) { [self] in
                        finish("zone.borderStyle", .str(v ? "dashed" : "solid")) { $0.borderDashed = v }
                    }
                }, slide: Slide(low: "Off", high: "Thick", range: 0...16, step: 0.5, value: o?.border ?? look.num("zone.border")) { [self] v in
                    finish("zone.border", .num(v)) { $0.border = v }
                }, color: PickTarget(get: { auto("zone.borderColor", fill) }, set: { [self] in setLook("zone.borderColor", .str($0)) })),
            ]
        case .text:
            let o = first
            let bold = o?.bold ?? e.defaults.text.bold
            return [
                StyleTab(id: "text", label: "Text", choices: [true, false].map { v in
                    Choice(title: v ? "Bold" : "Light", art: .letter(v), on: v == bold) { [self] in
                        if o != nil { change(.text) { $0.bold = v } } else { e.defaults.text.bold = v }
                    }
                }, slide: Slide(low: "Small", high: "Large", range: 8...200, step: 1,
                                value: o?.size ?? e.defaults.text.size, unit: "px") { e.setSize(.text, $0) },
                    color: PickTarget(get: { o?.color ?? e.defaults.text.color }, set: { [self] hex in
                        if o != nil { change(.text) { $0.color = hex } } else { e.defaults.text.color = hex }
                    })),
                StyleTab(id: "halo", label: "Halo", slide: Slide(
                    low: "Off", high: "Thick", range: 0...12, step: 0.5, value: o?.halo ?? look.num("text.halo")) { [self] v in
                        finish("text.halo", .num(v)) { $0.halo = v }
                    }, color: PickTarget(get: { auto("text.haloColor", "#ffffff") }, set: { [self] in setLook("text.haloColor", .str($0)) })),
            ]
        default: return []
        }
    }

    func resetArrow() {
        let d = editor.defaults.arrow
        guard subject == .arrow else {
            let style = editor.scene.style
            editor.defaults.arrow = (.solid, style.live || editor.scene.isDark ? "#ffffff" : "#111111", style.sizes.arrow, true)
            return
        }
        change(.arrow) { o in
            if !o.measure { o.dash = d.dash; o.head = d.head }
            o.width = d.width
            o.color = d.color
            o.shadow = nil
            o.headSize = max(12, d.width * 3.2)
        }
    }
}
