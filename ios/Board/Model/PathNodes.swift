import CoreGraphics
import Foundation

typealias Pt = CGPoint

extension CGPoint {
    static func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: CGPoint, k: Double) -> CGPoint { CGPoint(x: a.x * k, y: a.y * k) }
    var length: Double { hypot(x, y) }
    func distance(_ o: CGPoint) -> Double { hypot(x - o.x, y - o.y) }
    func rotated(_ deg: Double, about c: CGPoint = .zero) -> CGPoint {
        let a = deg.radians, dx = x - c.x, dy = y - c.y
        return CGPoint(x: c.x + dx * cos(a) - dy * sin(a), y: c.y + dx * sin(a) + dy * cos(a))
    }
}

enum NodeCurve: String, CaseIterable, Sendable {
    case corner, smooth, round, free
    var reach: Double { switch self { case .corner: 0; case .smooth, .free: 1; case .round: 1.7 } }
}

/// One point of a zone's outline or an arrow's line. Handles are offsets from
/// the node and are only stored on a free one.
struct PathNode: Equatable, Sendable {
    var p: Pt
    var c: NodeCurve = .corner
    var h1: Pt?
    var h2: Pt?

    init(_ p: Pt, _ c: NodeCurve = .corner, h1: Pt? = nil, h2: Pt? = nil) {
        self.p = p; self.c = c; self.h1 = h1; self.h2 = h2
    }

    init?(json: JSON) {
        func point(_ v: JSON?) -> Pt? {
            guard let x = v?["x"]?.number, let y = v?["y"]?.number else { return nil }
            return Pt(x: x.clamped(-10000, 10000), y: y.clamped(-10000, 10000))
        }
        guard let p = point(json) else { return nil }
        self.p = p
        switch json["c"]?.string {
        case "smooth": c = .smooth
        case "round": c = .round
        case "free":
            if let a = point(json["h1"]), let b = point(json["h2"]) { c = .free; h1 = a; h2 = b }
        default: break
        }
    }

    var json: JSON {
        var o: JSONObject = ["x": .num(p.x), "y": .num(p.y)]
        if c != .corner { o["c"] = .str(c.rawValue) }
        if c == .free, let h1, let h2 {
            o["h1"] = .obj(["x": .num(h1.x), "y": .num(h1.y)])
            o["h2"] = .obj(["x": .num(h2.x), "y": .num(h2.y)])
        }
        return .obj(o)
    }

    static func list(_ v: JSON?, min: Int) -> [PathNode]? {
        guard let raw = v?.array, raw.count >= min else { return nil }
        let nodes = raw.prefix(200).compactMap { PathNode(json: $0) }
        return nodes.count == Swift.min(raw.count, 200) ? nodes : nil
    }

    mutating func move(_ d: Pt) { p = p + d }
    mutating func rotate(_ deg: Double, about centre: Pt) {
        p = p.rotated(deg, about: centre)
        h1 = h1?.rotated(deg)
        h2 = h2?.rotated(deg)
    }
    mutating func mirrorX(_ cx: Double) {
        p.x = 2 * cx - p.x
        h1?.x *= -1
        h2?.x *= -1
    }
    mutating func mirrorY(_ cy: Double) {
        p.y = 2 * cy - p.y
        h1?.y *= -1
        h2?.y *= -1
    }
}

struct PathSegment {
    var index: Int
    var a: Pt, b: Pt, c1: Pt, c2: Pt

    func point(_ t: Double) -> Pt {
        let u = 1 - t
        let k0 = u * u * u, k1 = 3 * u * u * t, k2 = 3 * u * t * t, k3 = t * t * t
        return Pt(x: k0 * a.x + k1 * c1.x + k2 * c2.x + k3 * b.x,
                  y: k0 * a.y + k1 * c1.y + k2 * c2.y + k3 * b.y)
    }

    var endTangent: Pt {
        var t = b - c2
        if t.length < 0.001 { t = b - c1 }
        if t.length < 0.001 { t = b - a }
        let len = t.length == 0 ? 1 : t.length
        return Pt(x: t.x / len, y: t.y / len)
    }
}

struct PathHit { var seg: Int; var t: Double; var pt: Pt; var dist: Double }

extension Array where Element == PathNode {
    private func neighbour(_ i: Int, _ closed: Bool) -> PathNode {
        closed ? self[(i + count) % count] : self[Swift.max(0, Swift.min(count - 1, i))]
    }

    func handles(_ i: Int, closed: Bool) -> (h1: Pt, h2: Pt) {
        let n = self[i]
        if n.c == .free, let a = n.h1, let b = n.h2 { return (a, b) }
        let d = (neighbour(i + 1, closed).p - neighbour(i - 1, closed).p) * (n.c.reach / 6)
        return (Pt(x: -d.x, y: -d.y), d)
    }

    func segments(closed: Bool) -> [PathSegment] {
        guard count >= 2 else { return [] }
        return (0..<(closed ? count : count - 1)).map { i in
            let j = (i + 1) % count
            return PathSegment(index: i, a: self[i].p, b: self[j].p,
                               c1: self[i].p + handles(i, closed: closed).h2,
                               c2: self[j].p + handles(j, closed: closed).h1)
        }
    }

    /// `shorten` stops the line short of its end, leaving room for an arrow head.
    func cgPath(closed: Bool, shorten: Double = 0) -> CGPath {
        let path = CGMutablePath()
        let segs = segments(closed: closed)
        guard let first = segs.first else { return path }
        path.move(to: first.a)
        for (i, s) in segs.enumerated() {
            var end = s.b
            if i == segs.count - 1, shorten > 0 { end = end - s.endTangent * shorten }
            path.addCurve(to: end, control1: s.c1, control2: s.c2)
        }
        if closed { path.closeSubpath() }
        return path
    }

    func bounds(closed: Bool) -> CGRect {
        let segs = segments(closed: closed)
        let pts = segs.isEmpty ? map(\.p) : segs.flatMap { s in (0...12).map { s.point(Double($0) / 12) } }
        return CGRect(enclosing: pts)
    }

    func nearest(closed: Bool, to p: Pt) -> PathHit? {
        let steps = 24
        var best: PathHit?
        var bestSeg: PathSegment?
        for s in segments(closed: closed) {
            for k in 0...steps {
                let t = Double(k) / Double(steps), q = s.point(t), d = q.distance(p)
                if best == nil || d < best!.dist { best = PathHit(seg: s.index, t: t, pt: q, dist: d); bestSeg = s }
            }
        }
        guard var hit = best, let seg = bestSeg else { return best }
        var span = 1 / Double(steps)
        for _ in 0..<6 {
            span /= 2
            for t in [hit.t - span, hit.t + span] where t >= 0 && t <= 1 {
                let q = seg.point(t), d = q.distance(p)
                if d < hit.dist { hit = PathHit(seg: hit.seg, t: t, pt: q, dist: d) }
            }
        }
        return hit
    }

    mutating func insert(at hit: PathHit) -> Int {
        let a = self[hit.seg], b = self[(hit.seg + 1) % count]
        insert(PathNode(hit.pt, a.c == .corner && b.c == .corner ? .corner : .smooth), at: hit.seg + 1)
        return hit.seg + 1
    }

    /// Store a node's handles so they can be dragged instead of worked out.
    mutating func freeze(_ i: Int, closed: Bool) {
        var (h1, h2) = handles(i, closed: closed)
        if h2.length < 9 {
            var v = neighbour(i + 1, closed).p - neighbour(i - 1, closed).p
            if v.length < 0.001 { v = Pt(x: 1, y: 0) }
            let m = v.length, reach = (m / 5).clamped(22, 48)
            h1 = v * (-reach / m)
            h2 = v * (reach / m)
        }
        self[i].c = .free
        self[i].h1 = h1
        self[i].h2 = h2
    }

    mutating func setCurve(_ curve: NodeCurve, at i: Int, closed: Bool) {
        if curve == .free { freeze(i, closed: closed); return }
        self[i].c = curve
        self[i].h1 = nil
        self[i].h2 = nil
    }

    var centroid: Pt {
        guard !isEmpty else { return .zero }
        let sum = reduce(Pt.zero) { $0 + $1.p }
        return Pt(x: sum.x / Double(count), y: sum.y / Double(count))
    }
}

extension CGRect {
    init(enclosing pts: [CGPoint]) {
        guard let first = pts.first else { self = .zero; return }
        var lo = first, hi = first
        for p in pts {
            lo.x = Swift.min(lo.x, p.x); lo.y = Swift.min(lo.y, p.y)
            hi.x = Swift.max(hi.x, p.x); hi.y = Swift.max(hi.y, p.y)
        }
        self.init(x: lo.x, y: lo.y, width: hi.x - lo.x, height: hi.y - lo.y)
    }
    var centre: CGPoint { CGPoint(x: midX, y: midY) }
    var corners: [CGPoint] {
        [CGPoint(x: minX, y: minY), CGPoint(x: maxX, y: minY), CGPoint(x: maxX, y: maxY), CGPoint(x: minX, y: maxY)]
    }
}

private let kappa = 0.5522847498307936

func cornersFromRect(_ c: Pt, _ w: Double, _ h: Double, _ rotation: Double) -> [PathNode] {
    [Pt(x: -w / 2, y: -h / 2), Pt(x: w / 2, y: -h / 2), Pt(x: w / 2, y: h / 2), Pt(x: -w / 2, y: h / 2)]
        .map { PathNode(($0 + c).rotated(rotation, about: c)) }
}

/// What a zone looks like as nodes before anyone has moved one.
func nodesForShape(_ shape: BoxShape, _ c: Pt, _ w: Double, _ h: Double, _ rotation: Double) -> [PathNode] {
    switch shape {
    case .rect, .outline: return cornersFromRect(c, w, h, rotation)
    case .triangle:
        return [Pt(x: 0, y: -h / 2), Pt(x: w / 2, y: h / 2), Pt(x: -w / 2, y: h / 2)]
            .map { PathNode(($0 + c).rotated(rotation, about: c)) }
    case .ellipse:
        let rx = w / 2, ry = h / 2, kx = kappa * rx, ky = kappa * ry
        func arc(_ p: Pt, _ a: Pt, _ b: Pt) -> PathNode {
            PathNode((p + c).rotated(rotation, about: c), .free, h1: a.rotated(rotation), h2: b.rotated(rotation))
        }
        return [arc(Pt(x: 0, y: -ry), Pt(x: -kx, y: 0), Pt(x: kx, y: 0)),
                arc(Pt(x: rx, y: 0), Pt(x: 0, y: -ky), Pt(x: 0, y: ky)),
                arc(Pt(x: 0, y: ry), Pt(x: kx, y: 0), Pt(x: -kx, y: 0)),
                arc(Pt(x: -rx, y: 0), Pt(x: 0, y: ky), Pt(x: 0, y: -ky))]
    }
}
