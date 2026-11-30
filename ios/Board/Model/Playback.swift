import CoreGraphics
import Foundation

private func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
private func lerp(_ a: Pt, _ b: Pt, _ t: Double) -> Pt { a + (b - a) * t }

/// One moment of a project being played. Everything that shows or exports a
/// project draws these, so they can't disagree about a transition.
struct PlayFrame {
    var index: Int
    /// The board whose note is showing.
    var current: Int
    var view: CGRect
    var scene: BoardScene
    /// Objects drawn at less than full strength.
    var alpha: [String: Double] = [:]
    var noteAlpha = 1.0
    var blend: (scene: BoardScene, alpha: Double)?
}

private let handoff = 0.45
private let dissolveOut = 0.4, dissolveIn = 0.55

/// An arrow as points spaced evenly along it, tail first.
private func arrowPath(_ arrow: Obj) -> [Pt] {
    let steps = 32
    var raw: [Pt] = []
    if let nodes = arrow.points, nodes.count >= 2 {
        for (i, seg) in nodes.segments(closed: false).enumerated() {
            for n in (i == 0 ? 0 : 1)...steps { raw.append(seg.point(Double(n) / Double(steps))) }
        }
    } else {
        let c = arrow.m * 2 - (arrow.a + arrow.b) * 0.5
        for n in 0...(steps * 2) {
            let u = Double(n) / Double(steps * 2), v = 1 - u
            raw.append(arrow.a * (v * v) + c * (2 * v * u) + arrow.b * (u * u))
        }
    }
    var run = [0.0]
    for i in 1..<raw.count { run.append(run[i - 1] + raw[i].distance(raw[i - 1])) }
    var out: [Pt] = [], at = 1
    for n in 0...steps {
        let want = Double(n) / Double(steps) * run[run.count - 1]
        while at < run.count - 1, run[at] < want { at += 1 }
        let span = run[at] - run[at - 1]
        out.append(lerp(raw[at - 1], raw[at], span > 0 ? (want - run[at - 1]) / span : 0))
    }
    return out
}

/// The arrows that players follow between two boards, by player id.
private func rails(_ a: BoardScene, _ target: [String: Obj]) -> [String: (arrow: String, path: [Pt])] {
    var out: [String: (arrow: String, path: [Pt])] = [:]
    for arrow in a.objects where arrow.type == .arrow && arrow.head && !arrow.measure {
        let path = arrowPath(arrow)
        var best: (id: String, gap: Double)?
        for obj in a.objects where obj.type == .player && out[obj.id] == nil {
            guard let to = target[obj.id], to.type == .player,
                  to.p.distance(obj.p) >= max(2, obj.r) else { continue }
            let reach = max(30, obj.r * 2.2)
            let start = obj.p.distance(path[0]), end = to.p.distance(path[path.count - 1])
            if start > reach || end > reach { continue }
            if best == nil || start + end < best!.gap { best = (obj.id, start + end) }
        }
        if let best { out[best.id] = (arrow.id, path) }
    }
    return out
}

func tweenView(_ a: CGRect, _ b: CGRect, _ t: Double) -> CGRect {
    if t <= 0 { return a }
    if t >= 1 { return b }
    let w = a.width * pow(b.width / a.width, t), h = a.height * pow(b.height / a.height, t)
    return CGRect(x: lerp(a.midX, b.midX, t) - w / 2, y: lerp(a.midY, b.midY, t) - h / 2, width: w, height: h)
}

extension Project {
    /// What to show `ms` into the project.
    func frame(at ms: Double) -> PlayFrame {
        var left = ms.clamped(0, duration)
        for (i, board) in boards.enumerated() {
            if left <= Self.hold || i == boards.count - 1 {
                return PlayFrame(index: i, current: i, view: board.shownView, scene: board.scene)
            }
            left -= Self.hold
            if left <= board.link.dur { return frame(from: i, p: board.link.ease(min(1, left / board.link.dur))) }
            left -= board.link.dur
        }
        return PlayFrame(index: 0, current: 0, view: boards[0].shownView, scene: boards[0].scene)
    }

    func frame(from i: Int, p: Double) -> PlayFrame {
        let a = boards[i], b = boards[i + 1]
        let style = a.link.shownStyle(a.scene, b.scene)
        if style == .cut {
            let shown = p > 0 ? b : a
            return PlayFrame(index: i, current: p > 0 ? i + 1 : i, view: shown.shownView, scene: shown.scene)
        }
        var out = PlayFrame(index: i, current: p > 0.5 ? i + 1 : i,
                            view: tweenView(a.shownView, b.shownView, p), scene: a.scene)
        out.noteAlpha = p < 0.42 ? 1 - p / 0.42 : p > 0.58 ? (p - 0.58) / 0.42 : 0
        if style == .dissolve {
            let leaving = p < (dissolveOut + dissolveIn) / 2
            out.scene = leaving ? a.scene : b.scene
            let shown = leaving ? max(0, 1 - p / dissolveOut) : ((p - dissolveIn) / (1 - dissolveIn)).clamped(0, 1)
            for obj in out.scene.objects { out.alpha[obj.id] = shown }
            if p > 0, p < 1 { out.blend = (leaving ? b.scene : a.scene, leaving ? p : 1 - p) }
            return out
        }
        move(a.scene, b.scene, p, into: &out)
        return out
    }

    private func move(_ a: BoardScene, _ b: BoardScene, _ p: Double, into out: inout PlayFrame) {
        // the last of two objects with one id wins, as it does on the website
        let target = Dictionary(b.objects.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        let source = Dictionary(a.objects.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let rails = rails(a, target)
        let ridden = Set(rails.values.map(\.arrow))
        let exit = max(0, 1 - p / handoff)
        let enter = ((p - handoff) / 0.35).clamped(0, 1)
        let ride = max(0, 1 - max(0, p - 0.82) / 0.18)

        var objects: [Obj] = a.objects.map { obj in
            guard let to = target[obj.id], to.type == obj.type else {
                out.alpha[obj.id] = ridden.contains(obj.id) ? ride : exit
                return obj
            }
            var o = obj
            o.p = lerp(obj.p, to.p, p)
            o.a = lerp(obj.a, to.a, p)
            o.m = lerp(obj.m, to.m, p)
            o.b = lerp(obj.b, to.b, p)
            o.w = lerp(obj.w, to.w, p)
            o.h = lerp(obj.h, to.h, p)
            if let path = rails[obj.id]?.path {
                let at = p.clamped(0, 1) * Double(path.count - 1)
                let i = min(path.count - 2, Int(at))
                o.p = lerp(path[i], path[i + 1], at - Double(i))
                    + lerp(obj.p - path[0], to.p - path[path.count - 1], p)
            }
            return o
        }
        for obj in b.objects where source[obj.id]?.type != obj.type {
            out.alpha[obj.id] = enter
            objects.append(obj)
        }
        out.scene = p < handoff ? a : b
        out.scene.objects = objects
    }
}
