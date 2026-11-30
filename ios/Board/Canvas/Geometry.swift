import UIKit

extension BoardScene {
    private var k: Double { style.k }

    /// The size an object's picture is drawn at.
    private func pictureSize(_ o: Obj) -> CGSize {
        let aspect = switch o.type {
        case .cone: Art.coneAspect
        case .goal: o.bigGoal ? Art.bigGoalAspect : Art.smallGoalAspect
        case .image: o.aspect
        default: 1.0
        }
        return CGSize(width: o.size * k, height: o.size * k * aspect)
    }

    private func markerRadii(_ o: Obj) -> CGSize {
        CGSize(width: o.w * k * Art.markerEllipse.rx, height: o.w * k * Art.markerAspect * Art.markerEllipse.ry)
    }

    /// A label's four corners, turned and flipped about where it starts.
    func textCorners(_ o: Obj, pad: Double = 0) -> [Pt] {
        let size = textSize(o)
        return CGRect(origin: .zero, size: size).insetBy(dx: -pad, dy: -pad).corners.map {
            Pt(x: $0.x * (o.flipX ? -1 : 1), y: $0.y * (o.flipY ? -1 : 1)).rotated(o.rotation) + o.p
        }
    }

    private func around(_ o: Obj, _ size: CGSize) -> CGRect {
        CGRect(enclosing: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
            .corners.map { $0.rotated(o.rotation) + o.p })
    }

    /// The area an object covers, without any room around it.
    func extent(_ o: Obj) -> CGRect {
        switch o.type {
        case .player:
            let r = o.r * k
            return CGRect(x: o.p.x - r, y: o.p.y - r, width: r * 2, height: r * 2)
        case .ball, .cone, .goal, .image: return around(o, pictureSize(o))
        case .marker:
            let r = markerRadii(o)
            return around(o, CGSize(width: r.width * 2, height: r.height * 2))
        case .arrow:
            if let nodes = o.points, nodes.count >= 2 { return nodes.bounds(closed: false) }
            return o.curved ? o.arrowNodes.bounds(closed: false) : CGRect(enclosing: [o.a, o.b])
        case .box:
            if let c = o.corners, c.count >= 3 { return c.bounds(closed: true) }
            return around(o, CGSize(width: o.w * k, height: o.h * k))
        case .text: return CGRect(enclosing: textCorners(o))
        }
    }

    /// The area shown as selected.
    func outline(_ o: Obj) -> CGRect {
        let pad: Double = switch o.type {
        case .player, .box: 4
        case .ball: 8
        case .cone, .goal, .image, .marker: 6
        case .arrow: max(8, o.width + 8)
        case .text: 6
        }
        return extent(o).insetBy(dx: -pad, dy: -pad)
    }

    /// The top object under a finger. The area is larger than what is drawn.
    func hit(_ p: Pt) -> Obj? { objects.last { touches($0, p) } }

    func touches(_ o: Obj, _ p: Pt) -> Bool {
        let local = (p - o.p).rotated(-o.rotation)
        switch o.type {
        case .player: return p.distance(o.p) <= max(o.r * k + 14, 28)
        case .ball, .cone, .goal, .image:
            let s = pictureSize(o)
            let pad = o.type == .goal ? 8 : o.type == .image ? 6 : max(14, (52 - s.width) / 2)
            return abs(local.x) <= s.width / 2 + pad && abs(local.y) <= s.height / 2 + pad
        case .marker:
            let r = markerRadii(o)
            return hypot(local.x / max(r.width + 14, 28), local.y / max(r.height + 14, 24)) <= 1
        case .arrow:
            let line = ArrowShape(o, k: k, live: style.live, headScale: look.num("arrow.head")).line
            return line.copy(strokingWithWidth: max(44, o.width * 8), lineCap: .butt, lineJoin: .round, miterLimit: 10)
                .contains(p)
        case .box:
            let path: CGPath
            if let c = o.corners, c.count >= 3 { path = c.cgPath(closed: true) }
            else { path = nodesForShape(o.shape, o.p, o.w * k, o.h * k, o.rotation).cgPath(closed: true) }
            if o.shape != .outline, path.contains(p) { return true }
            return path.copy(strokingWithWidth: 24, lineCap: .butt, lineJoin: .round, miterLimit: 10).contains(p)
        case .text:
            let size = textSize(o)
            let at = Pt(x: local.x * (o.flipX ? -1 : 1), y: local.y * (o.flipY ? -1 : 1))
            return CGRect(origin: .zero, size: size).insetBy(dx: -16, dy: -16).contains(at)
        }
    }
}

extension Obj {
    /// Where an object is compared from one board to the next.
    private var movementCentre: Pt {
        switch type {
        case .arrow: (a + m + b) * (1.0 / 3)
        case .box: corners.map(\.centroid) ?? p
        default: p
        }
    }

    static func movements(_ before: BoardScene, _ after: BoardScene) -> [(from: Pt, to: Pt)] {
        let old = Dictionary(before.objects.map { ("\($0.type.rawValue):\($0.id)", $0) }) { _, b in b }
        return after.objects.compactMap { o in
            guard let was = old["\(o.type.rawValue):\(o.id)"] else { return nil }
            let from = was.movementCentre, to = o.movementCentre
            return from.distance(to) > 0.01 ? (from, to) : nil
        }
    }
}

/// Lines things up with what is already on the board.
struct Snapper {
    enum Kind: Int { case object, gap, pitch }
    struct Line: Equatable {
        var vertical: Bool
        var value: Double
        var kind: Kind
        /// How far along the guide runs.
        var span: ClosedRange<Double>
        /// The equal gaps it makes, along the axis that was snapped.
        var gaps: [ClosedRange<Double>] = []
        var across = 0.0
    }
    private struct Target { var value: Double; var edge: Bool?; var line: Line }

    let scene: BoardScene
    let scale: Double
    private let still: [(box: CGRect, centre: Pt, edges: Bool, point: Bool)]
    private var held: [Line] = []
    private var heldPoint: Pt?

    init(_ scene: BoardScene, moving: Set<String>, scale: Double) {
        self.scene = scene
        self.scale = scale
        still = scene.objects.filter { !moving.contains($0.id) }.map { o in
            let box = scene.extent(o)
            return (box, o.type == .arrow || o.type == .text || o.type == .box ? box.centre : o.p,
                    o.type == .box || o.type == .image, [.player, .marker, .ball].contains(o.type))
        }
    }

    /// One end of a shape, which would rather land on a player than a line.
    mutating func point(_ p: Pt) -> (p: Pt, lines: [Line]) {
        if let h = heldPoint, h.distance(p) <= 20 / scale { return (h, []) }
        heldPoint = still.filter(\.point).map(\.centre).min { $0.distance(p) < $1.distance(p) }
            .flatMap { $0.distance(p) <= 16 / scale ? $0 : nil }
        if let h = heldPoint { held = []; return (h, []) }
        let (d, lines) = move(CGRect(origin: p, size: .zero), centre: p, edges: false)
        return (p + d, lines)
    }

    /// How far to shift something so that it lines up.
    mutating func move(_ box: CGRect, centre: Pt, edges: Bool) -> (shift: Pt, lines: [Line]) {
        let x = axis(true, box, centre, edges), y = axis(false, box, centre, edges)
        held = [x?.line, y?.line].compactMap { $0 }
        return (Pt(x: x?.shift ?? 0, y: y?.shift ?? 0), held)
    }

    private func axis(_ vertical: Bool, _ box: CGRect, _ centre: Pt, _ edges: Bool) -> (shift: Double, line: Line)? {
        func along(_ p: Pt) -> Double { vertical ? p.x : p.y }
        func across(_ p: Pt) -> Double { vertical ? p.y : p.x }
        func low(_ r: CGRect) -> Pt { Pt(x: r.minX, y: r.minY) }
        func high(_ r: CGRect) -> Pt { Pt(x: r.maxX, y: r.maxY) }

        var targets: [Target] = []
        for o in still {
            let reach = 30 / scale
            let span = (min(across(low(o.box)), across(low(box))) - reach)...(max(across(high(o.box)), across(high(box))) + reach)
            func add(_ v: Double, edge: Bool) {
                targets.append(Target(value: v, edge: edge, line: Line(vertical: vertical, value: v, kind: .object, span: span)))
            }
            add(along(o.centre), edge: false)
            if o.edges { add(along(low(o.box)), edge: true); add(along(high(o.box)), edge: true) }
        }
        let row = still.filter { abs(across($0.centre) - across(centre)) <= 26 }.map { along($0.centre) }.sorted()
        if row.count >= 2 {
            let at = across(centre), reach = 30 / scale
            func add(_ v: Double, _ gaps: [ClosedRange<Double>]) {
                targets.append(Target(value: v, edge: nil, line: Line(
                    vertical: vertical, value: v, kind: .gap, span: (at - reach)...(at + reach), gaps: gaps, across: at)))
            }
            for (a, b) in zip(row, row.dropFirst()) where b - a > 1 {
                let mid = (a + b) / 2
                add(mid, [a...mid, mid...b])
            }
            let n = row.count, first = row[1] - row[0], last = row[n - 1] - row[n - 2]
            if first > 1 { add(row[0] - first, [(row[0] - first)...row[0], row[0]...row[1]]) }
            if last > 1 { add(row[n - 1] + last, [row[n - 2]...row[n - 1], row[n - 1]...(row[n - 1] + last)]) }
        }
        let full = 0...(vertical ? scene.h : boardW)
        for v in vertical ? scene.style.snapX : scene.style.snapY {
            targets.append(Target(value: v, edge: nil, line: Line(vertical: vertical, value: v, kind: .pitch, span: full)))
        }

        var anchors = [(v: along(centre), edge: false)]
        if edges { anchors += [(along(low(box)), true), (along(high(box)), true)] }
        var best: (shift: Double, line: Line, held: Bool)?
        for t in targets {
            let isHeld = held.contains { $0.vertical == vertical && $0.kind == t.line.kind && abs($0.value - t.value) < 0.01 }
            let reach = (isHeld ? 10 : 8) / scale
            for a in anchors where t.edge == nil || t.edge == a.edge {
                let d = t.value - a.v
                guard abs(d) <= reach else { continue }
                if let b = best {
                    let rank = t.line.kind.rawValue, old = b.line.kind.rawValue
                    guard rank < old || (rank == old && (isHeld && !b.held || isHeld == b.held && abs(d) < abs(b.shift)))
                    else { continue }
                }
                best = (d, t.line, isHeld)
            }
        }
        return best.map { ($0.shift, $0.line) }
    }
}

/// A board's note, drawn in a band under the pitch.
struct NoteBand {
    private let heading: NSAttributedString?
    private let body: NSAttributedString?
    private let headingH: Double
    let height: Double
    private let dark: Bool
    private static let pad = 22.0

    init(_ note: String, dark: Bool) {
        self.dark = dark
        let source = note.components(separatedBy: "\n")
        let first = source.firstIndex { !$0.trimmed.isEmpty }
        var title = ""
        var rest = source
        if let first, let mark = source[first].trimmed.range(of: #"^#{1,6}\s+(?=\S)"#, options: .regularExpression) {
            title = Self.plain([String(source[first].trimmed[mark.upperBound...])])
            rest.remove(at: first)
        }
        let text = Self.plain(rest)
        let ink = UIColor(hex: dark ? "#f5f5f7" : "#1d1d1f")
        func set(_ s: String, _ size: Double, _ weight: UIFont.Weight, _ line: Double) -> NSAttributedString? {
            guard !s.isEmpty else { return nil }
            let para = NSMutableParagraphStyle()
            para.minimumLineHeight = size * line
            para.maximumLineHeight = size * line
            return NSAttributedString(string: s, attributes: [
                .font: UIFont.systemFont(ofSize: size, weight: weight), .foregroundColor: ink, .paragraphStyle: para])
        }
        heading = set(title, 24, .bold, 1.2)
        body = set(text, 19, .regular, 1.45)
        func tall(_ s: NSAttributedString?) -> Double {
            s.map { ceil($0.boundingRect(with: CGSize(width: boardW - Self.pad * 2, height: 1e5),
                                         options: .usesLineFragmentOrigin, context: nil).height) } ?? 0
        }
        headingH = tall(heading)
        height = heading == nil && body == nil ? 0
            : (Self.pad * 2 + headingH + (heading != nil && body != nil ? 10 : 0) + tall(body)).rounded()
    }

    private static func plain(_ lines: [String]) -> String {
        lines.map { line in
            line.replacingOccurrences(of: #"^#{1,6}\s*"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"^[-*]\s+"#, with: "\u{2022} ", options: .regularExpression)
                .filter { !"*_`>".contains($0) }.trimmed
        }.joined(separator: "\n").replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression).trimmed
    }

    /// Draw it with its top at `y`, in board units.
    func draw(_ ctx: CGContext, y: Double, alpha: Double = 1) {
        guard height > 0 else { return }
        ctx.setFillColor(UIColor(hex: dark ? "#1c1c1e" : "#f5f5f7").cgColor)
        ctx.fill(CGRect(x: 0, y: y, width: boardW, height: height))
        ctx.setFillColor(UIColor(hex: dark ? "#38383a" : "#d2d2d7").cgColor)
        ctx.fill(CGRect(x: 0, y: y, width: boardW, height: 1))
        ctx.saveGState()
        ctx.setAlpha(alpha)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        UIGraphicsPushContext(ctx)
        let w = boardW - Self.pad * 2
        heading?.draw(with: CGRect(x: Self.pad, y: y + Self.pad, width: w, height: headingH),
                      options: .usesLineFragmentOrigin, context: nil)
        let top = y + Self.pad + (heading == nil ? 0 : headingH + 10)
        body?.draw(with: CGRect(x: Self.pad, y: top, width: w, height: height), options: .usesLineFragmentOrigin, context: nil)
        UIGraphicsPopContext()
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }
}
