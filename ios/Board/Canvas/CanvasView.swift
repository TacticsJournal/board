import SwiftUI
import UIKit

/// Where the board sits on screen.
struct Viewport: Equatable {
    var origin = CGPoint.zero
    var scale = 1.0
    func toScreen(_ p: Pt) -> CGPoint { CGPoint(x: origin.x + p.x * scale, y: origin.y + p.y * scale) }
    func toBoard(_ p: CGPoint) -> Pt { Pt(x: (p.x - origin.x) / scale, y: (p.y - origin.y) / scale) }
}

struct BoardCanvas: UIViewRepresentable {
    let editor: Editor
    var insets: UIEdgeInsets
    var margin: Double = 0
    var dark: Bool

    func makeUIView(context: Context) -> CanvasView { CanvasView(editor) }
    func updateUIView(_ view: CanvasView, context: Context) {
        view.overrideUserInterfaceStyle = dark ? .dark : .light
        view.darkTheme = dark
        view.setLayout(insets, margin: margin)
    }
}

/// A view that draws itself with a closure.
private final class DrawView: UIView {
    var paint: ((CGContext) -> Void)?
    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ rect: CGRect) {
        if let ctx = UIGraphicsGetCurrentContext() { paint?(ctx) }
    }
}

/// The board itself. The pitch is a picture the GPU moves, so panning a large
/// one stays smooth. The pieces are drawn over it, and the selection over them.
final class CanvasView: UIView {
    private let editor: Editor
    private let paper = UIView()
    private let pitch = UIImageView()
    private let under = DrawView()
    private let blend = UIImageView()
    private let pieces = DrawView()
    private let marks = DrawView()

    private var view = Viewport() { didSet { if view != oldValue { editor.viewport = view; refresh() } } }
    private var zoom = 1.0
    private var insets = UIEdgeInsets.zero
    private var margin = 0.0
    private var fitted: (size: CGSize, content: Double, side: Double, margin: Double)?
    private var note = NoteBand("", dark: false)
    private var noteKey = ""
    var darkTheme = false {
        didSet {
            backgroundColor = UIColor(hex: darkTheme ? "#000000" : "#f5f5f7")
            if darkTheme != oldValue { noteKey = ""; refresh() }
        }
    }

    init(_ editor: Editor) {
        self.editor = editor
        super.init(frame: .zero)
        clipsToBounds = true
        isMultipleTouchEnabled = true
        backgroundColor = UIColor(hex: "#f5f5f7")
        paper.layer.shadowOpacity = 0.16
        paper.layer.shadowOffset = .zero
        paper.isUserInteractionEnabled = false
        for image in [pitch, blend] {
            image.layer.minificationFilter = .trilinear
            image.contentMode = .scaleToFill
        }
        [paper, pitch, blend, under, pieces, marks].forEach(addSubview)
        under.paint = { [unowned self] in paintUnder($0) }
        pieces.paint = { [unowned self] in paintPieces($0) }
        marks.paint = { [unowned self] in paintMarks($0) }
        editor.canvasChanged = { [weak self] in self?.refresh() }

        let scroll = UIPanGestureRecognizer(target: self, action: #selector(scrolled))
        scroll.allowedScrollTypesMask = .all
        scroll.allowedTouchTypes = []
        addGestureRecognizer(scroll)
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(trackpadPinched))
        pinch.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
        addGestureRecognizer(pinch)
        accessibilityIdentifier = "board-canvas"
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: layout

    func setLayout(_ insets: UIEdgeInsets, margin: Double) {
        self.insets = insets
        self.margin = margin
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for v in [under, pieces, marks] where v.frame != bounds { v.frame = bounds }
        syncNote()
        fitIfNeeded()
        refresh()
    }

    private var contentH: Double { editor.scene.h + note.height }

    private func syncNote() {
        let current = editor.frame.map { editor.project.boards[$0.current].note } ?? editor.board.note
        let key = "\(darkTheme)\(current)"
        guard key != noteKey else { return }
        noteKey = key
        note = NoteBand(current, dark: darkTheme)
    }

    /// Opening the panel under the board never moves it, so only the size of
    /// the canvas and what is on it are followed here.
    private func fitIfNeeded() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let now = (size: bounds.size, content: editor.isPlaying ? fitted?.content ?? contentH : contentH,
                   side: Double(insets.left), margin: margin)
        if let f = fitted, f.size == now.size, f.content == now.content, f.side == now.side, f.margin == now.margin { return }
        fitted = now
        fit()
    }

    private var sideInset: Double { bounds.width - insets.left > 200 ? insets.left : 0 }

    private func baseScale() -> Double {
        let w = max(40, bounds.width - margin * 2 - sideInset)
        let h = max(120, bounds.height - margin * 2 - insets.bottom)
        return min(w / boardW, h / contentH)
    }

    private func fit() {
        zoom = 1
        let s = baseScale(), w = boardW * s, h = contentH * s
        // centred in the window, and moved along only as far as the panel needs
        let x = min(max((bounds.width - w) / 2, sideInset + margin), bounds.width - margin - w)
        view = Viewport(origin: CGPoint(x: x, y: max(margin, (bounds.height - insets.bottom - h) / 2)), scale: s)
    }

    private func clamped(_ v: Viewport) -> Viewport {
        let see = (min(bounds.width, bounds.height) * 0.08).clamped(28, 80)
        func keep(_ at: Double, _ size: Double, _ room: Double) -> Double {
            at.clamped(min(room - see, see - size), max(room - see, see - size))
        }
        var out = v
        out.origin.x = keep(v.origin.x, boardW * v.scale, bounds.width)
        out.origin.y = keep(v.origin.y, contentH * v.scale, bounds.height)
        return out
    }

    private func zoom(to next: Double, holding p: Pt, at screen: CGPoint) {
        zoom = next.clamped(0.25, 6)
        let s = baseScale() * zoom
        view = clamped(Viewport(origin: CGPoint(x: screen.x - p.x * s, y: screen.y - p.y * s), scale: s))
    }

    @objc private func scrolled(_ g: UIPanGestureRecognizer) {
        let d = g.translation(in: self)
        g.setTranslation(.zero, in: self)
        guard !editor.isPlaying else { return }
        view = clamped(Viewport(origin: view.origin + d, scale: view.scale))
    }

    @objc private func trackpadPinched(_ g: UIPinchGestureRecognizer) {
        guard !editor.isPlaying else { return }
        let at = g.location(in: self)
        zoom(to: zoom * g.scale, holding: view.toBoard(at), at: at)
        g.scale = 1
    }

    // MARK: drawing

    private func refresh() {
        syncNote()
        fitIfNeeded()
        let scene = shownScene, v = shownView
        let rect = CGRect(x: v.origin.x, y: v.origin.y, width: boardW * v.scale, height: scene.h * v.scale)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        paper.frame = rect
        paper.backgroundColor = UIColor(hex: scene.shownPaper.hex)
        paper.layer.shadowRadius = 7
        paper.layer.shadowPath = CGPath(rect: CGRect(origin: .zero, size: rect.size), transform: nil)
        pitch.frame = rect
        let art = Art.background(scene.style, scene.shownPaper)
        if pitch.image !== art { pitch.image = art }
        if let b = editor.frame?.blend {
            let image = Art.background(b.scene.style, b.scene.shownPaper)
            if blend.image !== image { blend.image = image }
            blend.backgroundColor = UIColor(hex: b.scene.shownPaper.hex)
            blend.alpha = b.alpha
            blend.frame = CGRect(x: v.origin.x, y: v.origin.y, width: boardW * v.scale, height: b.scene.h * v.scale)
            blend.isHidden = false
        } else { blend.isHidden = true }
        CATransaction.commit()
        under.setNeedsDisplay()
        pieces.setNeedsDisplay()
        marks.setNeedsDisplay()
    }

    private var shownScene: BoardScene { editor.frame?.scene ?? editor.scene }

    /// While the project plays, the board's own view fills the space the board had.
    private var shownView: Viewport {
        guard let f = editor.frame else { return view }
        let room = CGRect(x: sideInset + margin, y: margin, width: bounds.width - sideInset - margin * 2,
                          height: bounds.height - insets.bottom - margin * 2)
        let s = min(room.width / f.view.width, room.height / (f.view.height + note.height))
        return Viewport(origin: CGPoint(x: room.midX - f.view.midX * s,
                                        y: room.midY - (f.view.midY + note.height / 2) * s), scale: s)
    }

    private func enter(_ ctx: CGContext) -> Double {
        let v = shownView
        ctx.translateBy(x: v.origin.x, y: v.origin.y)
        ctx.scaleBy(x: v.scale, y: v.scale)
        return v.scale
    }

    private func paintUnder(_ ctx: CGContext) {
        let scale = enter(ctx)
        if shownScene.style.missing { Painter(ctx, shownScene, scale: scale).background() }
        guard editor.frame == nil, editor.showPrevious, let before = editor.previousScene else { return }
        ctx.saveGState()
        ctx.setAlpha(0.38)
        ctx.setStrokeColor(UIColor(hex: "#6b7280").cgColor)
        ctx.setLineWidth(2)
        ctx.setLineCap(.round)
        ctx.setLineDash(phase: 0, lengths: [7, 6])
        for move in Obj.movements(before, editor.scene) {
            ctx.move(to: move.from)
            ctx.addLine(to: move.to)
            ctx.strokePath()
        }
        ctx.restoreGState()
        ctx.setAlpha(0.22)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        Painter(ctx, before, scale: scale).objects()
        ctx.endTransparencyLayer()
    }

    private func paintPieces(_ ctx: CGContext) {
        let scale = enter(ctx)
        var scene = shownScene
        // the label being typed is drawn by its text field
        if let id = editor.textEdit?.id { scene.objects.removeAll { $0.id == id } }
        let painter = Painter(ctx, scene, scale: scale, alpha: editor.frame?.alpha ?? [:])
        painter.objects()
        painter.overlay()
        note.draw(ctx, y: scene.h, alpha: editor.frame?.noteAlpha ?? 1)
    }

    private static let blue = UIColor(hex: "#4a90d9")

    private struct Handles {
        var box: CGRect
        var turn: Pt?
        var pencil: Pt?
        var corners: [Pt] = []
    }

    private var handles: Handles? {
        let chosen = editor.selectedObjects
        guard let first = chosen.first, editor.nodeEditing == nil, editor.textEdit == nil else { return nil }
        let scene = editor.scene
        var box = scene.outline(first)
        for o in chosen.dropFirst() { box = box.union(scene.outline(o)) }
        var out = Handles(box: box.insetBy(dx: -5, dy: -5))
        guard chosen.count == 1 else { return out }
        if first.type != .player || first.facing != nil || first.arms != nil {
            out.turn = Pt(x: out.box.maxX, y: out.box.minY)
        }
        if first.type == .arrow || first.type == .box { out.pencil = Pt(x: out.box.maxX, y: out.box.maxY) }
        if first.type == .text {
            out.corners = scene.textCorners(first, pad: 4)
            let top = (out.corners[0] + out.corners[1]) * 0.5, low = (out.corners[2] + out.corners[3]) * 0.5
            let up = top - low
            out.turn = top + up * (28 / view.scale / max(1, up.length))
        }
        return out
    }

    private func paintMarks(_ ctx: CGContext) {
        guard !editor.isPlaying else { return }
        ctx.translateBy(x: view.origin.x, y: view.origin.y)
        ctx.scaleBy(x: view.scale, y: view.scale)
        let px = 1 / view.scale
        func knob(_ p: Pt, _ r: Double) {
            ctx.setLineDash(phase: 0, lengths: [])
            let rect = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.setStrokeColor(Self.blue.cgColor)
            ctx.setLineWidth(min(2, r * 0.3))
            ctx.addEllipse(in: rect)
            ctx.drawPath(using: .fillStroke)
        }
        for line in guides { paint(line, ctx, px) }
        if let box = marquee {
            ctx.setFillColor(Self.blue.withAlphaComponent(0.12).cgColor)
            ctx.setStrokeColor(Self.blue.cgColor)
            ctx.setLineWidth(px)
            ctx.addRect(box)
            ctx.drawPath(using: .fillStroke)
        }
        if let h = handles {
            ctx.setStrokeColor(Self.blue.cgColor)
            ctx.setLineWidth(1.5 * px)
            if h.corners.isEmpty {
                ctx.setLineDash(phase: 0, lengths: [6 * px, 4 * px])
                ctx.addPath(CGPath(roundedRect: h.box, cornerWidth: min(6, h.box.width / 2),
                                   cornerHeight: min(6, h.box.height / 2), transform: nil))
            } else {
                ctx.addLines(between: h.corners)
                ctx.closePath()
                if let turn = h.turn {
                    ctx.move(to: (h.corners[0] + h.corners[1]) * 0.5)
                    ctx.addLine(to: turn)
                }
            }
            ctx.strokePath()
            for c in h.corners { knob(c, 5 * px) }
            let r = (8 * px).clamped(5, 12)
            if let turn = h.turn { knob(turn, r) }
            if let pencil = h.pencil {
                ctx.setLineDash(phase: 0, lengths: [])
                ctx.setFillColor(Self.blue.cgColor)
                ctx.fillEllipse(in: CGRect(x: pencil.x - r, y: pencil.y - r, width: r * 2, height: r * 2))
                ctx.setStrokeColor(UIColor.white.cgColor)
                let s = r * 0.4
                ctx.setLineCap(.round)
                ctx.setLineWidth(r * 0.28)
                ctx.move(to: pencil + Pt(x: -s, y: s))
                ctx.addLine(to: pencil + Pt(x: s, y: -s))
                ctx.strokePath()
            }
        }
        if let path = editor.nodePath {
            let nodes = path.nodes
            ctx.setStrokeColor(Self.blue.cgColor)
            ctx.setLineWidth(1.5 * px)
            ctx.addPath(nodes.cgPath(closed: path.closed))
            ctx.strokePath()
            for (i, n) in nodes.enumerated() {
                let on = i == editor.nodeIndex
                if on, n.c == .free {
                    let h = nodes.handles(i, closed: path.closed)
                    for d in [h.h1, h.h2] where d.length > 0.5 {
                        ctx.setStrokeColor(Self.blue.cgColor)
                        ctx.setLineWidth(px)
                        ctx.move(to: n.p)
                        ctx.addLine(to: n.p + d)
                        ctx.strokePath()
                        knob(n.p + d, 5 * px)
                    }
                }
                knob(n.p, (on ? 9 : 7) * px)
                if on {
                    ctx.setFillColor(Self.blue.cgColor)
                    ctx.fillEllipse(in: CGRect(x: n.p.x - 5 * px, y: n.p.y - 5 * px, width: 10 * px, height: 10 * px))
                }
            }
        }
        if let deg = editor.turning, let h = handles {
            let text = Lettering("\(Int(deg.turn360.rounded()) % 360)°", font: "default", size: 13 * px, bold: true)
            let at = Pt(x: h.box.midX, y: h.box.minY - 34 * px)
            let pill = CGRect(x: at.x - text.width / 2 - 8 * px, y: at.y - 5 * px,
                              width: text.width + 16 * px, height: text.height + 10 * px)
            ctx.setFillColor(UIColor(white: 0.12, alpha: 0.9).cgColor)
            ctx.addPath(CGPath(roundedRect: pill, cornerWidth: 8 * px, cornerHeight: 8 * px, transform: nil))
            ctx.fillPath()
            text.draw(ctx, at: at, color: .white, align: .centre)
        }
    }

    private func paint(_ line: Snapper.Line, _ ctx: CGContext, _ px: Double) {
        func at(_ along: Double, _ across: Double) -> Pt {
            line.vertical ? Pt(x: along, y: across) : Pt(x: across, y: along)
        }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setStrokeColor(UIColor(hex: "#d81b7a").cgColor)
        ctx.setLineWidth(1.5 * px)
        ctx.setLineDash(phase: 0, lengths: (line.kind == .pitch ? [4, 5] : [8, 5]).map { $0 * px })
        ctx.move(to: at(line.value, line.span.lowerBound))
        ctx.addLine(to: at(line.value, line.span.upperBound))
        ctx.strokePath()
        ctx.setLineDash(phase: 0, lengths: [])
        ctx.setLineWidth(1.4 * px)
        for gap in line.gaps where gap.upperBound - gap.lowerBound > 16 * px {
            let y = line.across + 22 * px, from = gap.lowerBound + 7 * px, to = gap.upperBound - 7 * px
            ctx.move(to: at(from, y)); ctx.addLine(to: at(to, y))
            for end in [from, to] {
                ctx.move(to: at(end, y - 5 * px)); ctx.addLine(to: at(end, y + 5 * px))
            }
            ctx.strokePath()
        }
    }

    // MARK: touch

    private enum Mode {
        case idle
        /// A finger is down and has not yet moved far enough to mean anything.
        case pressed
        case moving, panning, selecting, turning
        case creating(String)
        case node(Int), nodeHandle(Int, first: Bool)
        case resizing(anchor: Pt, reach: Double)
        case pinching
        /// The rest of this touch does nothing.
        case spent
    }

    private var mode: Mode = .idle
    private var fingers: [UITouch] = []
    private var down = CGPoint.zero
    private var downHit: Obj?
    private var origin = Viewport()
    private var pinch = (distance: 1.0, zoom: 1.0, point: Pt.zero)
    private var start: [String: Obj] = [:]
    private var startBox = CGRect.zero
    private var startAngle = 0.0
    private var snapper: Snapper?
    private var createFrom = Pt.zero
    private var guides: [Snapper.Line] = [] { didSet { if guides != oldValue { marks.setNeedsDisplay() } } }
    private var marquee: CGRect? { didSet { marks.setNeedsDisplay() } }
    private var hold: Task<Void, Never>?
    private var lastTap: (time: TimeInterval, id: String?, at: CGPoint) = (0, nil, .zero)

    private var drawsShapes: Bool { [.arrow, .box, .measure].contains(editor.tool) }
    private var at: CGPoint { fingers.first?.location(in: self) ?? down }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        becomeFirstResponder()
        window?.endEditing(false)
        becomeFirstResponder()
        for t in touches where fingers.count < 2 { fingers.append(t) }
        if editor.isPlaying {
            editor.stopPlaying()
            mode = .spent
            return
        }
        if fingers.count == 2 { beginPinch(); return }
        guard case .idle = mode else { return }
        down = at
        origin = view
        let p = view.toBoard(down)
        if grabHandle(p) { return }
        mode = .pressed
        downHit = editor.nodeEditing == nil ? editor.scene.hit(p) : nil
        guard downHit == nil, editor.selection.isEmpty, !drawsShapes, editor.nodeEditing == nil else { return }
        hold = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(240))
            guard !Task.isCancelled, let self, case .pressed = mode else { return }
            mode = .selecting
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            marquee = CGRect(origin: p, size: .zero)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        let moved = at - down
        let p = view.toBoard(at)
        switch mode {
        case .idle, .spent: break
        case .pressed: startDrag(moved.length)
        case .moving: move(Pt(x: moved.x / view.scale, y: moved.y / view.scale))
        case .panning: view = clamped(Viewport(origin: origin.origin + moved, scale: view.scale))
        case .selecting: marquee = CGRect(enclosing: [view.toBoard(down), p])
        case .turning: turn(to: p)
        case .creating(let id): create(id, to: p)
        case .node(let i): moveNode(i, to: p, by: moved.length)
        case .nodeHandle(let i, let first): moveNodeHandle(i, first, to: p)
        case .resizing(let anchor, let reach): resize(anchor, reach, to: p)
        case .pinching: movePinch()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { lift(touches, cancelled: false) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { lift(touches, cancelled: true) }

    private func lift(_ touches: Set<UITouch>, cancelled: Bool) {
        let last = at
        fingers.removeAll { touches.contains($0) }
        hold?.cancel()
        switch mode {
        case .pinching where !fingers.isEmpty: mode = .spent
        default: break
        }
        guard fingers.isEmpty else { return }
        let ending = mode
        mode = .idle
        guides = []
        snapper = nil
        editor.turning = nil
        switch ending {
        case .pressed: if !cancelled, (last - down).length <= 8 { tapped(last) }
        case .moving, .turning, .node, .nodeHandle, .resizing: cancelled ? editor.cancelGesture() : editor.endGesture()
        case .creating(let id): finishCreating(id, cancelled: cancelled)
        case .selecting:
            if let box = marquee, !cancelled, box.width >= 4, box.height >= 4 {
                editor.select(editor.scene.objects.filter { editor.scene.extent($0).intersects(box) }.map(\.id))
            }
            marquee = nil
        default: break
        }
    }

    private func beginPinch() {
        hold?.cancel()
        marquee = nil
        guides = []
        switch mode {
        case .moving, .turning, .creating, .node, .nodeHandle, .resizing: editor.cancelGesture()
        default: break
        }
        editor.turning = nil
        mode = .pinching
        let a = fingers[0].location(in: self), b = fingers[1].location(in: self)
        pinch = (max(1, a.distance(b)), zoom, view.toBoard((a + b) * 0.5))
    }

    private func movePinch() {
        guard fingers.count == 2 else { return }
        let a = fingers[0].location(in: self), b = fingers[1].location(in: self)
        zoom(to: pinch.zoom * a.distance(b) / pinch.distance, holding: pinch.point, at: (a + b) * 0.5)
    }

    private func startDrag(_ distance: Double) {
        if editor.nodeEditing != nil {
            if distance > 6 { mode = .panning }
            return
        }
        if drawsShapes, editor.selection.isEmpty || downHit == nil || !editor.selection.contains(downHit!.id) {
            guard distance > 4 else { return }
            hold?.cancel()
            editor.select([])
            beginCreating()
            return
        }
        if !editor.selection.isEmpty {
            if distance > 4 { beginMove(editor.selectedObjects) }
        } else if let hit = downHit {
            guard distance > 4 else { return }
            beginMove(editor.scene.objects.filter { $0.id == hit.id || (hit.group != nil && $0.group == hit.group) })
        } else if distance > 5 {
            hold?.cancel()
            mode = .panning
        }
    }

    // MARK: moving and turning

    private func keep(_ objects: [Obj]) {
        start = Dictionary(objects.map { ($0.id, $0) }) { a, _ in a }
        editor.beginGesture()
    }

    private func beginMove(_ objects: [Obj]) {
        guard let first = objects.first else { return }
        keep(objects)
        startBox = objects.dropFirst().reduce(editor.scene.extent(first)) { $0.union(editor.scene.extent($1)) }
        snapper = Snapper(editor.scene, moving: Set(start.keys), scale: view.scale)
        mode = .moving
        move(Pt(x: (at.x - down.x) / view.scale, y: (at.y - down.y) / view.scale))
    }

    private func move(_ raw: Pt) {
        var d = raw
        if editor.snapOn {
            let only = start.count == 1 ? start.values.first : nil
            let anchored = only.map { ![.arrow, .text, .box].contains($0.type) } ?? false
            let centre = (anchored ? only!.p : startBox.centre) + d
            let edges = only.map { $0.type == .box || $0.type == .image } ?? true
            if let found = snapper?.move(startBox.offsetBy(dx: d.x, dy: d.y), centre: centre, edges: edges) {
                d = d + found.shift
                guides = found.lines
            }
        }
        change { $0.move(d) }
    }

    /// Change every object in the gesture from how it was when it began.
    private func change(_ body: (inout Obj) -> Void) {
        editor.apply { s in
            for i in s.objects.indices {
                guard var o = start[s.objects[i].id] else { continue }
                body(&o)
                s.objects[i] = o
            }
            s.objects.trackBall()
        }
    }

    private func grabHandle(_ p: Pt) -> Bool {
        if let path = editor.nodePath {
            let reach = 22 / view.scale
            if let i = editor.nodeIndex, path.nodes.indices.contains(i), path.nodes[i].c == .free {
                let h = path.nodes.handles(i, closed: path.closed), n = path.nodes[i].p
                for (d, first) in [(h.h1, true), (h.h2, false)] where d.length > 0.5 {
                    if (n + d).distance(p) <= reach * 0.8, (n + d).distance(p) < n.distance(p) {
                        editor.beginGesture()
                        mode = .nodeHandle(i, first: first)
                        return true
                    }
                }
            }
            let near = path.nodes.indices.min { path.nodes[$0].p.distance(p) < path.nodes[$1].p.distance(p) }
            if let near, path.nodes[near].p.distance(p) <= reach {
                editor.nodeIndex = near
                nodeMoved = false
                editor.beginGesture()
                mode = .node(near)
                return true
            }
            return false
        }
        guard let h = handles, let o = editor.selected else { return false }
        for (i, c) in h.corners.enumerated() where c.distance(p) <= 16 / view.scale {
            keep([o])
            let anchor = h.corners[(i + 2) % 4]
            mode = .resizing(anchor: anchor, reach: max(1, c.distance(anchor)))
            return true
        }
        if let pencil = h.pencil, pencil.distance(p) <= 20 / view.scale {
            editor.editNodes()
            mode = .spent
            return true
        }
        if let turn = h.turn {
            var reach = 18 / view.scale, spot = turn
            if o.type == .player {
                reach = max((8 / view.scale).clamped(5, 12) * 1.5, 22 / view.scale)
                spot = turn + Pt(x: 0.62 * reach, y: -0.62 * reach)
            }
            if spot.distance(p) <= reach {
                keep([o])
                let c = pivot(o)
                startAngle = atan2(p.y - c.y, p.x - c.x) * 180 / .pi
                mode = .turning
                return true
            }
        }
        return false
    }

    private func pivot(_ o: Obj) -> Pt {
        switch o.type {
        case .text: CGRect(enclosing: editor.scene.textCorners(o)).centre
        case .arrow, .box: editor.scene.extent(o).centre
        default: o.p
        }
    }

    private func turn(to p: Pt) {
        guard let o = start.values.first else { return }
        let c = pivot(o)
        var by = atan2(p.y - c.y, p.x - c.x) * 180 / .pi - startAngle
        let base = o.type == .player ? (o.facing ?? o.arms ?? 0)
            : o.type == .arrow ? atan2(o.b.y - o.a.y, o.b.x - o.a.x) * 180 / .pi : o.rotation
        if editor.snapOn {
            let whole = ((base + by) / 15).rounded() * 15
            if abs(whole - (base + by)) <= 5 { by = whole - base }
        }
        editor.turning = (base + by).turn360
        change { o in
            switch o.type {
            case .player:
                o.facing = o.facing.map { ($0 + by).turn360 }
                o.arms = o.arms.map { ($0 + by).turn360 }
                o.trackBall = []
            case .text:
                o.p = o.p.rotated(by, about: c)
                o.rotation = (o.rotation + by).turn360
            case .arrow, .box: o.rotate(by, about: c)
            default: o.rotation = (o.rotation + by).turn360
            }
        }
    }

    private func resize(_ anchor: Pt, _ reach: Double, to p: Pt) {
        change { o in
            let next = (o.size * p.distance(anchor) / reach).clamped(8, 200)
            o.p = anchor + (o.p - anchor) * (next / o.size)
            o.size = next
        }
    }

    // MARK: drawing shapes

    private func beginCreating() {
        snapper = Snapper(editor.scene, moving: [], scale: view.scale)
        let p = view.toBoard(down)
        createFrom = editor.snapOn ? snapper!.point(p).p : p
        // a fresh one, so the start doesn't hold the end where it is
        snapper = Snapper(editor.scene, moving: [], scale: view.scale)
        let d = editor.defaults
        var o = Obj(editor.tool == .box ? .box : .arrow, at: createFrom)
        if o.type == .box {
            (o.shape, o.color, o.opacity) = (d.box.shape, d.box.fill, d.box.opacity)
            o.w = 1
            o.h = 1
        } else {
            (o.a, o.m, o.b) = (createFrom, createFrom, createFrom)
            o.measure = editor.tool == .measure
            o.head = o.measure ? false : d.arrow.head
            o.dash = o.measure ? .solid : d.arrow.dash
            o.color = o.measure ? d.measure.color : d.arrow.color
            o.width = o.measure ? d.measure.width : d.arrow.width
            o.headSize = max(12, o.width * 3.2)
        }
        editor.beginGesture()
        editor.apply { $0.objects.insertByTier(o) }
        mode = .creating(o.id)
        create(o.id, to: view.toBoard(at))
    }

    private func create(_ id: String, to raw: Pt) {
        var p = raw
        if editor.snapOn, let found = snapper?.point(raw) {
            p = found.p
            guides = found.lines
        }
        editor.apply { s in
            guard let i = s.index(id) else { return }
            if s.objects[i].type == .arrow {
                s.objects[i].b = p
                s.objects[i].m = (createFrom + p) * 0.5
                return
            }
            s.objects[i].p = (createFrom + p) * 0.5
            let k = s.style.k
            if s.objects[i].shape == .ellipse {
                let size = max(1, createFrom.distance(p))
                (s.objects[i].w, s.objects[i].h) = (size / k, size / k)
            } else {
                let w = abs(p.x - createFrom.x), h = abs(p.y - createFrom.y)
                let drawn = s.objects[i].shape.hasCorners ? 1 : k
                (s.objects[i].w, s.objects[i].h) = (max(1, w) / drawn, max(1, h) / drawn)
                if s.objects[i].shape.hasCorners {
                    s.objects[i].corners = cornersFromRect(s.objects[i].p, max(1, w), max(1, h), 0)
                }
            }
        }
    }

    private func finishCreating(_ id: String, cancelled: Bool) {
        let o = editor.scene.object(id)
        let k = editor.scene.style.k
        let drawn = o.map { o in
            if o.type == .arrow { return o.a.distance(o.b) >= 10 }
            let unit = o.shape.hasCorners ? 1 : k
            return o.w * unit >= 8 && o.h * unit >= 8
        } ?? false
        guard drawn, !cancelled else { editor.cancelGesture(); return }
        editor.endGesture()
        editor.tool = .player
        editor.select([id])
    }

    // MARK: nodes

    private func moveNode(_ i: Int, to raw: Pt, by distance: Double) {
        guard distance > 5 || nodeMoved, let path = editor.nodePath, path.nodes.indices.contains(i) else { return }
        nodeMoved = true
        var p = raw
        if editor.snapOn {
            if snapper == nil { snapper = Snapper(editor.scene, moving: [editor.nodeEditing ?? ""], scale: view.scale) }
            let found = snapper!.point(raw)
            p = found.p
            guides = found.lines
        }
        editor.changeNodes { nodes, _ in nodes[i].p = p }
    }
    private var nodeMoved = false

    private func moveNodeHandle(_ i: Int, _ first: Bool, to p: Pt) {
        editor.changeNodes { nodes, closed in
            guard nodes.indices.contains(i) else { return }
            nodes.freeze(i, closed: closed)
            let d = p - nodes[i].p
            // the far side stays in line and keeps its own length
            let other = (first ? nodes[i].h2 : nodes[i].h1) ?? .zero
            let across = d.length > 0.01 ? d * (-other.length / d.length) : other
            nodes[i].h1 = first ? d : across
            nodes[i].h2 = first ? across : d
        }
    }

    // MARK: taps

    private func tapped(_ screen: CGPoint) {
        let p = view.toBoard(screen), now = CACurrentMediaTime()
        let previous = lastTap
        let near = previous.at.distance(screen) < 30
        if editor.nodeEditing != nil {
            let again = now - previous.time < 0.5 && near
            lastTap = again ? (0, nil, .zero) : (now, nil, screen)
            if again {
                if let path = editor.nodePath, let hit = path.nodes.nearest(closed: path.closed, to: p), hit.dist <= 22 / view.scale {
                    editor.addNode(at: hit)
                } else { editor.nodeEditing = nil }
            }
            return
        }
        let hit = downHit
        let again = now - previous.time < 0.4 && near && hit != nil && previous.id == hit?.id
        lastTap = again ? (0, nil, .zero) : (now, hit?.id, screen)
        if let hit {
            if again, editor.selection.contains(hit.id) {
                if hit.type == .player { editor.lookAtBall(hit.id); return }
                if hit.type == .text { editor.editText(hit.id); return }
            }
            if editor.selection.count > 1, hit.group == nil || !editor.isGrouped { editor.toggle(hit.id) }
            else { editor.select([hit.id]) }
            return
        }
        if !editor.selection.isEmpty { editor.select([]); return }
        if p.y > editor.scene.h, p.y < contentH, p.x >= 0, p.x <= boardW {
            editor.editingNote = true
            return
        }
        guard editor.scene.bounds.contains(p) else { return }
        var spot = p
        if editor.snapOn {
            var s = Snapper(editor.scene, moving: [], scale: view.scale)
            spot = s.move(CGRect(origin: p, size: .zero), centre: p, edges: false).shift + p
        }
        editor.place(spot)
    }

    // MARK: keyboard

    override var canBecomeFirstResponder: Bool { true }

    override var keyCommands: [UIKeyCommand]? {
        func key(_ input: String, _ flags: UIKeyModifierFlags = [], _ title: String) -> UIKeyCommand {
            let c = UIKeyCommand(title: title, action: #selector(pressed), input: input, modifierFlags: flags)
            c.wantsPriorityOverSystemBehavior = true
            return c
        }
        return [
            key("z", .command, "Undo"), key("z", [.command, .shift], "Redo"), key("d", .command, "Duplicate"),
            key("\u{8}", [], "Delete"), key(UIKeyCommand.inputDelete, [], "Delete"),
            key(UIKeyCommand.inputEscape, [], "Clear selection"), key(" ", [], "Play"),
            key(UIKeyCommand.inputLeftArrow, [], "Move left"), key(UIKeyCommand.inputRightArrow, [], "Move right"),
            key(UIKeyCommand.inputUpArrow, [], "Move up"), key(UIKeyCommand.inputDownArrow, [], "Move down"),
        ]
    }

    @objc private func pressed(_ key: UIKeyCommand) {
        switch key.input {
        case "z": key.modifierFlags.contains(.shift) ? editor.redo() : editor.undo()
        case "d": editor.duplicateSelection()
        case "\u{8}", UIKeyCommand.inputDelete: editor.deleteSelection()
        case UIKeyCommand.inputEscape: editor.nodeEditing == nil ? editor.select([]) : (editor.nodeEditing = nil)
        case " ": editor.togglePlay()
        case UIKeyCommand.inputLeftArrow: editor.nudge(Pt(x: -3, y: 0))
        case UIKeyCommand.inputRightArrow: editor.nudge(Pt(x: 3, y: 0))
        case UIKeyCommand.inputUpArrow: editor.nudge(Pt(x: 0, y: -3))
        case UIKeyCommand.inputDownArrow: editor.nudge(Pt(x: 0, y: 3))
        default: break
        }
    }

    // MARK: VoiceOver

    private final class Piece: UIAccessibilityElement {
        var choose: (() -> Void)?
        override func accessibilityActivate() -> Bool { choose?(); return choose != nil }
    }

    private var spoken: [String: Piece] = [:]

    // the elements have to outlive the call, so each piece keeps its own
    override var accessibilityElements: [Any]? {
        get {
            let objects = editor.scene.objects
            spoken = spoken.filter { id, _ in objects.contains { $0.id == id } }
            return objects.map { o in
                let e = spoken[o.id] ?? Piece(accessibilityContainer: self)
                spoken[o.id] = e
                let box = editor.scene.extent(o)
                let words = [o.type == .box ? "zone" : o.type.rawValue, o.name, o.label, o.text].filter { !$0.isEmpty }
                e.accessibilityLabel = words.joined(separator: " ").capitalized
                e.accessibilityIdentifier = "piece-\(o.type.rawValue)"
                e.accessibilityTraits = editor.selection.contains(o.id) ? [.button, .selected] : .button
                e.accessibilityFrameInContainerSpace = CGRect(
                    origin: view.toScreen(box.origin),
                    size: CGSize(width: max(24, box.width * view.scale), height: max(24, box.height * view.scale)))
                e.choose = { [weak self] in self?.editor.select([o.id]) }
                return e
            }
        }
        set {}
    }
}
