import CoreGraphics
import Foundation

let boardW: Double = 800

enum ObjType: String, CaseIterable, Sendable {
    case player, ball, cone, goal, image, marker, arrow, box, text
    /// What is drawn over what before anyone reorders a board.
    var tier: Int {
        switch self {
        case .box: 0
        case .arrow: 1
        case .goal, .marker: 2
        case .cone, .image: 3
        case .player: 4
        case .ball: 5
        case .text: 6
        }
    }
}

enum BoxShape: String, Sendable {
    case rect, ellipse, triangle, outline
    var hasCorners: Bool { self == .rect || self == .outline }
}
enum Dash: String, CaseIterable, Sendable { case solid, dashed, dotted }
enum NamePos: String, Sendable { case top, bottom, auto }
enum NameDisplay: String, Sendable { case first, last, full }
enum Side: String, CaseIterable, Sendable { case top, right, bottom, left }
enum PlayerMark: String, CaseIterable, Sendable { case facing, arms }

/// Where an object stands on the pitch itself, noted when a board changes
/// pitch so that changing back is exact.
struct PitchStash: Equatable, Sendable {
    var pitch: String
    var points: [Pt]
    var sizes: [String: Double]

    init(pitch: String, points: [Pt], sizes: [String: Double]) {
        self.pitch = pitch; self.points = points; self.sizes = sizes
    }

    init?(json: JSON?) {
        let pitch = bounded(json?["pitch"], 64).trimmed
        guard !pitch.isEmpty, let raw = json?["points"]?.array, !raw.isEmpty, raw.count <= 210 else { return nil }
        var points: [Pt] = []
        for p in raw {
            guard let u = p["u"]?.number, let v = p["v"]?.number else { return nil }
            points.append(Pt(x: u.clamped(-100, 100), y: v.clamped(-100, 100)))
        }
        var sizes: [String: Double] = [:]
        for name in BoardSizes.names {
            if let n = json?["sizes"]?[name]?.number { sizes[name] = n.clamped(0, 4000) }
        }
        self.init(pitch: pitch, points: points, sizes: sizes)
    }

    var json: JSON {
        var o: JSONObject = ["pitch": .str(pitch),
                             "points": .arr(points.map { .obj(["u": .num($0.x), "v": .num($0.y)]) })]
        if !sizes.isEmpty { o["sizes"] = .obj(sizes.mapValues { .num($0) }) }
        return .obj(o)
    }
}

/// One thing on a board. The fields a type does not use keep their defaults
/// and are never written; `extra` holds whatever the app does not know.
struct Obj: Equatable, Identifiable, Sendable {
    var id: String
    var type: ObjType
    var p: Pt = .zero
    var flipX = false
    var flipY = false
    var rotation: Double = 0
    var group: String?
    var mirrorOf: String?
    var onPitch: PitchStash?
    var extra: JSONObject = [:]

    // players and markers
    var r: Double = 13
    var label = ""
    var name = ""
    var showLabel = true
    var facing: Double?
    var arms: Double?
    var trackBall: [PlayerMark] = []
    var namePos: NamePos = .bottom
    var nameSize: Double = 18
    var nameDisplay: NameDisplay = .last
    var team: String?

    // a kit, an arrow's colour, a zone's fill or a label's ink
    var color = "#e02020"

    // ball, cone, goal, image and text
    var size: Double = 20
    var bigGoal = false
    var aspect: Double = 1
    var assetId = ""

    // zones, and a marker's width
    var w: Double = 100
    var h: Double = 100
    var shape: BoxShape = .rect
    var opacity: Double = 0.45
    var labelPos: Side = .top
    var border: Double?
    var borderDashed: Bool?
    var corners: [PathNode]?

    // arrows
    var a: Pt = .zero
    var m: Pt = .zero
    var b: Pt = .zero
    var points: [PathNode]?
    var curved = false
    var dash: Dash = .solid
    var width: Double = 4
    var head = true
    var measure = false
    var headSize: Double = 12.8
    var shadow: Double?

    // text
    var text = ""
    var bold = false
    var halo: Double?

    init(_ type: ObjType, at p: Pt = .zero, id: String = uid()) {
        self.id = id
        self.type = type
        self.p = p
    }

    private static let common: Set<String> = ["id", "type", "x", "y", "flipX", "flipY", "rotation", "group", "mirrorOf", "onPitch"]
    private static func keys(_ t: ObjType) -> Set<String> {
        switch t {
        case .player: ["r", "color", "label", "name", "showLabel", "facing", "arms", "trackBall", "namePos", "nameSize", "nameDisplay", "team"]
        case .ball, .cone: ["size"]
        case .goal: ["size", "variant"]
        case .image: ["size", "aspect", "assetId"]
        case .marker: ["w", "name", "namePos"]
        case .arrow: ["x1", "y1", "mx", "my", "x2", "y2", "points", "curved", "dash", "color", "width", "head", "measure", "headSize", "shadow"]
        case .box: ["shape", "w", "h", "fill", "opacity", "label", "labelPos", "corners", "border", "borderStyle"]
        case .text: ["text", "size", "bold", "color", "halo"]
        }
    }

    private static let teamColors = ["red": "#e02020", "blue": "#1e2f6f", "grey": "#9ca3af"]

    init?(json: JSON) {
        guard let o = json.object, let type = o["type"]?.string.flatMap(ObjType.init(rawValue:)) else { return nil }
        id = safeId(o["id"])
        self.type = type
        let x = finite(o["x"], 0), y = finite(o["y"], 0)
        p = Pt(x: x, y: y)
        if type != .arrow {
            flipX = o["flipX"]?.isTrue ?? false
            flipY = o["flipY"]?.isTrue ?? false
            rotation = finite(o["rotation"], 0, -3600, 3600)
        }
        let g = bounded(o["group"], 64).trimmed
        group = g.isEmpty ? nil : g
        let source = bounded(o["mirrorOf"], 64).trimmed
        mirrorOf = source.isEmpty ? nil : source
        onPitch = PitchStash(json: o["onPitch"])

        func hex(_ key: String, _ fallback: String) -> String { normalizeHex(o[key]?.string) ?? fallback }

        switch type {
        case .player:
            let t = bounded(o["team"], 100).trimmed
            team = t.isEmpty ? nil : t
            r = finite(o["r"], 13, 2, 100)
            color = hex("color", Self.teamColors[t] ?? "#e02020")
            label = bounded(o["label"], 20)
            name = bounded(o["name"], 120)
            showLabel = !(o["showLabel"]?.isFalse ?? false)
            facing = o["facing"]?.number?.turn360
            arms = o["arms"]?.number?.turn360
            let tracked = o["trackBall"]?.array?.compactMap(\.string) ?? []
            trackBall = PlayerMark.allCases.filter { tracked.contains($0.rawValue) && self[$0] != nil }
            namePos = NamePos(rawValue: o["namePos"]?.string ?? "") ?? .bottom
            nameSize = finite(o["nameSize"], 18, 8, 96)
            nameDisplay = NameDisplay(rawValue: o["nameDisplay"]?.string ?? "") ?? .last
        case .ball: size = finite(o["size"], 20, 2, 200)
        case .cone: size = finite(o["size"], 22, 2, 200)
        case .goal:
            size = finite(o["size"], 120, 8, 1200)
            bigGoal = o["variant"]?.string == "normal"
        case .image:
            assetId = bounded(o["assetId"], 64).trimmed
            if assetId.isEmpty { return nil }
            size = finite(o["size"], 90, 8, 1200)
            aspect = finite(o["aspect"], 1, 0.05, 20)
        case .marker:
            w = finite(o["w"], 54, 2, 500)
            name = bounded(o["name"], 120)
            namePos = o["namePos"]?.string == "top" ? .top : .bottom
        case .arrow:
            width = finite(o["width"], 4, 1, 50)
            points = PathNode.list(o["points"], min: 2)
            a = Pt(x: finite(o["x1"], x), y: finite(o["y1"], y))
            m = Pt(x: finite(o["mx"], x), y: finite(o["my"], y))
            b = Pt(x: finite(o["x2"], x), y: finite(o["y2"], y))
            curved = o["curved"]?.isTrue ?? false
            dash = Dash(rawValue: o["dash"]?.string ?? "") ?? .solid
            color = hex("color", "#111111")
            head = !(o["head"]?.isFalse ?? false)
            measure = o["measure"]?.isTrue ?? false
            headSize = finite(o["headSize"], max(12, width * 3.2), 2, 200)
            shadow = o["shadow"]?.number?.clamped(0, 3)
        case .box:
            shape = BoxShape(rawValue: o["shape"]?.string ?? "") ?? .rect
            w = finite(o["w"], 100, 2, 4000)
            h = finite(o["h"], 100, 2, 4000)
            corners = PathNode.list(o["corners"], min: 3) ?? (shape.hasCorners ? cornersFromRect(p, w, h, rotation) : nil)
            color = hex("fill", "#9ca3af")
            opacity = finite(o["opacity"], 0.45, 0, 1)
            label = bounded(o["label"], 120)
            labelPos = Side(rawValue: o["labelPos"]?.string ?? "") ?? .top
            border = o["border"]?.number?.clamped(0, 10)
            switch o["borderStyle"]?.string {
            case "dashed": borderDashed = true
            case "solid": borderDashed = false
            default: break
            }
        case .text:
            text = bounded(o["text"], 500)
            size = finite(o["size"], 18, 6, 200)
            bold = o["bold"]?.isTrue ?? false
            color = hex("color", "#111111")
            halo = o["halo"]?.number?.clamped(0, 6)
        }
        let known = Self.common.union(Self.keys(type))
        extra = o.filter { !known.contains($0.key) }
    }

    var json: JSON {
        var o = extra
        o["id"] = .str(id)
        o["type"] = .str(type.rawValue)
        if let group { o["group"] = .str(group) }
        if let mirrorOf { o["mirrorOf"] = .str(mirrorOf) }
        if let onPitch { o["onPitch"] = onPitch.json }
        if type != .arrow {
            o["x"] = .num(p.x); o["y"] = .num(p.y)
            o["flipX"] = .bool(flipX); o["flipY"] = .bool(flipY)
            o["rotation"] = .num(rotation)
        }
        switch type {
        case .player:
            o["r"] = .num(r); o["color"] = .str(color); o["label"] = .str(label); o["name"] = .str(name)
            if !showLabel { o["showLabel"] = .bool(false) }
            if let facing { o["facing"] = .num(facing) }
            if let arms { o["arms"] = .num(arms) }
            if !trackBall.isEmpty { o["trackBall"] = .arr(trackBall.map { .str($0.rawValue) }) }
            o["namePos"] = .str(namePos.rawValue); o["nameSize"] = .num(nameSize)
            o["nameDisplay"] = .str(nameDisplay.rawValue)
            if let team { o["team"] = .str(team) }
        case .ball, .cone: o["size"] = .num(size)
        case .goal: o["size"] = .num(size); o["variant"] = .str(bigGoal ? "normal" : "small")
        case .image: o["size"] = .num(size); o["aspect"] = .num(aspect); o["assetId"] = .str(assetId)
        case .marker: o["w"] = .num(w); o["name"] = .str(name); o["namePos"] = .str(namePos == .top ? "top" : "bottom")
        case .arrow:
            o["x1"] = .num(a.x); o["y1"] = .num(a.y)
            o["mx"] = .num(m.x); o["my"] = .num(m.y)
            o["x2"] = .num(b.x); o["y2"] = .num(b.y)
            if let points { o["points"] = .arr(points.map(\.json)) }
            o["curved"] = .bool(curved); o["dash"] = .str(dash.rawValue); o["color"] = .str(color)
            o["width"] = .num(width); o["head"] = .bool(head); o["measure"] = .bool(measure)
            o["headSize"] = .num(headSize)
            if let shadow { o["shadow"] = .num(shadow) }
        case .box:
            o["shape"] = .str(shape.rawValue); o["w"] = .num(w); o["h"] = .num(h)
            o["fill"] = .str(color); o["opacity"] = .num(opacity)
            o["label"] = .str(label); o["labelPos"] = .str(labelPos.rawValue)
            if let border { o["border"] = .num(border) }
            if let borderDashed { o["borderStyle"] = .str(borderDashed ? "dashed" : "solid") }
            if let corners { o["corners"] = .arr(corners.map(\.json)) }
        case .text:
            o["text"] = .str(text); o["size"] = .num(size); o["bold"] = .bool(bold); o["color"] = .str(color)
            if let halo { o["halo"] = .num(halo) }
        }
        return .obj(o)
    }

    subscript(mark: PlayerMark) -> Double? {
        get { mark == .facing ? facing : arms }
        set { if mark == .facing { facing = newValue } else { arms = newValue } }
    }

    // MARK: geometry

    /// The point an object turns and flips about.
    var centre: Pt {
        switch type {
        case .arrow: Pt(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        case .text: Pt(x: p.x + textWidthGuess / 2, y: p.y + size / 2)
        default: p
        }
    }
    /// The website's quick measure of a label, used only to flip and turn it.
    var textWidthGuess: Double { Double(text.utf16.count) * size * 0.62 }

    mutating func move(_ d: Pt) {
        if type == .arrow {
            a = a + d; m = m + d; b = b + d
            points?.mutateEach { $0.move(d) }
        } else {
            p = p + d
            if type == .box { corners?.mutateEach { $0.move(d) } }
        }
    }

    mutating func rotate(_ deg: Double, about c: Pt) {
        switch type {
        case .arrow:
            a = a.rotated(deg, about: c); m = m.rotated(deg, about: c); b = b.rotated(deg, about: c)
            points?.mutateEach { $0.rotate(deg, about: c) }
        case .text:
            let at = centre.rotated(deg, about: c)
            p = Pt(x: at.x - textWidthGuess / 2, y: at.y - size / 2)
            rotation = (rotation + deg).turn360
        case .box:
            p = p.rotated(deg, about: c)
            rotation = (rotation + deg).turn360
            corners?.mutateEach { $0.rotate(deg, about: c) }
        default:
            p = p.rotated(deg, about: c)
            rotation = (rotation + deg).turn360
        }
    }

    mutating func mirrorX(_ cx: Double) {
        switch type {
        case .arrow:
            a.x = 2 * cx - a.x; m.x = 2 * cx - m.x; b.x = 2 * cx - b.x
            points?.mutateEach { $0.mirrorX(cx) }
        case .text:
            p.x = 2 * cx - p.x - textWidthGuess
            rotation = -rotation
        case .box:
            p.x = 2 * cx - p.x
            rotation = -rotation
            corners?.mutateEach { $0.mirrorX(cx) }
        default: p.x = 2 * cx - p.x
        }
    }

    /// The nodes an arrow is drawn and edited from, whether or not it stores any.
    var arrowNodes: [PathNode] {
        if let points, points.count >= (measure ? 2 : 3) { return points }
        if measure { return [PathNode(a), PathNode(b)] }
        if let points, points.count == 2 {
            let first = points[0], last = points[1]
            if first.c == .corner && last.c == .corner {
                return [first, PathNode(Pt(x: (first.p.x + last.p.x) / 2, y: (first.p.y + last.p.y) / 2), .round), last]
            }
            // split the one curve in half, which changes nothing that is drawn
            let s = points.segments(closed: false)[0]
            func mid(_ a: Pt, _ b: Pt) -> Pt { Pt(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
            let q0 = mid(s.a, s.c1), q1 = mid(s.c1, s.c2), q2 = mid(s.c2, s.b)
            let r0 = mid(q0, q1), r1 = mid(q1, q2), centre = mid(r0, r1)
            return [PathNode(first.p, .free, h1: first.h1 ?? .zero, h2: q0 - first.p),
                    PathNode(centre, .free, h1: r0 - centre, h2: r1 - centre),
                    PathNode(last.p, .free, h1: q2 - last.p, h2: last.h2 ?? .zero)]
        }
        if !curved {
            return [PathNode(a), PathNode(Pt(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), .round), PathNode(b)]
        }
        let c = Pt(x: 2 * m.x - (a.x + b.x) / 2, y: 2 * m.y - (a.y + b.y) / 2)
        let l = Pt(x: (a.x + c.x) / 2, y: (a.y + c.y) / 2)
        let r = Pt(x: (c.x + b.x) / 2, y: (c.y + b.y) / 2)
        let mid = Pt(x: (l.x + r.x) / 2, y: (l.y + r.y) / 2)
        let k = 2.0 / 3
        return [PathNode(a, .free, h1: .zero, h2: (l - a) * k),
                PathNode(mid, .free, h1: (l - mid) * k, h2: (r - mid) * k),
                PathNode(b, .free, h1: (r - b) * k, h2: .zero)]
    }

    /// The plain line fields follow the nodes, for anything that reads only those.
    mutating func syncArrow() {
        guard let points, points.count >= 2 else { return }
        a = points[0].p
        b = points[points.count - 1].p
        let segs = points.segments(closed: false)
        m = segs[segs.count / 2].point(segs.count % 2 == 0 ? 0 : 0.5)
        curved = points.count > 2 || points.contains { $0.c != .corner }
    }

    /// The outline a zone is edited from, whether or not it stores one.
    var boxNodes: [PathNode] { corners ?? nodesForShape(shape, p, w, h, rotation) }

    /// After a zone's nodes move, its box follows them.
    mutating func syncBox() {
        guard let corners, !corners.isEmpty else { return }
        let c = corners.centroid
        let local = CGRect(enclosing: corners.map { $0.p.rotated(-rotation, about: c) - c })
        p = c
        w = max(8, local.width)
        h = max(8, local.height)
    }

    /// Make a zone another shape that fills the same box.
    mutating func become(_ next: BoxShape) {
        if corners != nil, !(shape.hasCorners && next.hasCorners) {
            syncBox()
            corners = nodesForShape(next, p, w, h, rotation)
        } else if corners == nil, next.hasCorners {
            corners = cornersFromRect(p, w, h, rotation)
        }
        shape = next
    }

    mutating func straighten() {
        points = nil
        curved = false
        m = Pt(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }

    var resolvedNamePos: NamePos {
        guard namePos == .auto else { return namePos }
        var up = 0.0, down = 0.0
        func take(_ pts: [Pt]) { for q in pts { down = max(down, q.y); up = max(up, -q.y) } }
        if let facing { take(headPoints(facing, r)) }
        if let arms { take(armPoints(arms, 1, r)); take(armPoints(arms, -1, r)) }
        let lean = down - up
        if lean <= r * 0.25 { return .bottom }
        return down > r + 5 || lean > r ? .top : .bottom
    }

    var shownName: String { playerDisplayName(name, nameDisplay) }
}

extension Array {
    mutating func mutateEach(_ body: (inout Element) -> Void) {
        for i in indices { body(&self[i]) }
    }
}

func headPoints(_ deg: Double, _ r: Double) -> [Pt] {
    [Pt(x: 2.31 * r, y: 0), Pt(x: 1.41 * r, y: 0.78 * r), Pt(x: 1.41 * r, y: -0.78 * r)].map { $0.rotated(deg) }
}

func armPoints(_ deg: Double, _ side: Double, _ r: Double) -> [Pt] {
    var outer: [Pt] = [], inner: [Pt] = []
    for i in 0...18 {
        let t = Double(i) / 18
        let a = (deg + side * (100 - 54 * t)).radians
        let rad = r * (0.95 + 0.71 * t)
        outer.append(Pt(x: cos(a) * (rad + r * 0.17), y: sin(a) * (rad + r * 0.17)))
        inner.append(Pt(x: cos(a) * (rad - r * 0.17), y: sin(a) * (rad - r * 0.17)))
    }
    return outer + inner.reversed()
}

func playerDisplayName(_ name: String, _ mode: NameDisplay) -> String {
    var parts = name.split(whereSeparator: \.isWhitespace).map(String.init)
    if mode == .full { return parts.joined(separator: " ") }
    if parts.count <= 1 { return parts.first ?? "" }
    if mode == .first { return parts[0] }
    let suffixes: Set = ["jr", "jr.", "sr", "sr.", "ii", "iii", "iv"]
    while parts.count > 1, suffixes.contains(parts.last!.lowercased()) { parts.removeLast() }
    if parts.count <= 1 { return parts.first ?? "" }
    let last = parts[parts.count - 1], prev = parts[parts.count - 2]
    let particles: Set = ["da", "de", "del", "der", "di", "dos", "du", "la", "le", "van", "von"]
    return particles.contains(prev.lowercased()) || prev == "Mac" || prev == "Mc" ? "\(prev) \(last)" : last
}

extension Array where Element == Obj {
    var drawOrder: [Obj] {
        enumerated().sorted { ($0.element.type.tier, $0.offset) < ($1.element.type.tier, $1.offset) }.map(\.element)
    }

    mutating func insertByTier(_ obj: Obj) {
        var i = count
        while i > 0, self[i - 1].type.tier > obj.type.tier { i -= 1 }
        insert(obj, at: i)
    }

    /// Turn every mark that follows the ball to where the ball is now.
    mutating func trackBall() {
        guard let ball = first(where: { $0.type == .ball }) else { return }
        for i in indices where self[i].type == .player && !self[i].trackBall.isEmpty {
            let deg = (atan2(ball.p.y - self[i].p.y, ball.p.x - self[i].p.x) * 180 / .pi).turn360
            for mark in self[i].trackBall where self[i][mark] != nil { self[i][mark] = deg }
        }
    }
}
