import CoreGraphics
import Foundation

/// Where a point on one pitch lands on another. `u` runs from the home goal to
/// the away goal and `v` across, measured on the pitch each drawing shows
/// rather than on the board around it.
private struct Frame {
    var pitch: Pitch
    var h: Double
    var surface: Pitch.Surface { pitch.surface ?? .whole }

    func side(_ x: Double) -> Int { pitch.orientation == .sideBySide && x >= boardW / 2 ? 1 : 0 }
    private func spanX(_ side: Int) -> ClosedRange<Double> { surface.x[min(side, surface.x.count - 1)] }

    func read(_ p: Pt, _ side: Int) -> Pt {
        let sx = spanX(side), sy = surface.y
        let ax = (p.x / boardW - sx.lowerBound) / (sx.upperBound - sx.lowerBound)
        let ay = (p.y / h - sy.lowerBound) / (sy.upperBound - sy.lowerBound)
        switch pitch.orientation {
        case .horizontal: return Pt(x: ax, y: ay)
        case .verticalHalf: return Pt(x: 1 - ay / 2, y: ax)
        case .verticalFull, .sideBySide: return Pt(x: 1 - ay, y: ax)
        }
    }

    func place(_ uv: Pt, _ side: Int) -> Pt {
        let sx = spanX(side), sy = surface.y
        func bx(_ t: Double) -> Double { (sx.lowerBound + t * (sx.upperBound - sx.lowerBound)) * boardW }
        func by(_ t: Double) -> Double { (sy.lowerBound + t * (sy.upperBound - sy.lowerBound)) * h }
        switch pitch.orientation {
        case .horizontal: return Pt(x: bx(uv.x), y: by(uv.y))
        case .verticalHalf: return Pt(x: bx(uv.y), y: by(((1 - uv.x) * 2).clamped(0, 1)))
        case .verticalFull, .sideBySide: return Pt(x: bx(uv.y), y: by(1 - uv.x))
        }
    }

    /// How many board units one whole pitch is worth, along it and across it.
    var scale: Pt {
        let sx = spanX(0)
        let x = (sx.upperBound - sx.lowerBound) * boardW
        let y = (surface.y.upperBound - surface.y.lowerBound) * h
        switch pitch.orientation {
        case .horizontal: return Pt(x: x, y: y)
        case .verticalHalf: return Pt(x: y * 2, y: x)
        case .verticalFull, .sideBySide: return Pt(x: y, y: x)
        }
    }
}

private let samePx = 0.01

private func objectPoints(_ o: Obj) -> [Pt] {
    guard o.type == .arrow else { return [o.p] }
    var out = [o.a, o.m, o.b]
    for n in o.points ?? [] {
        out.append(n.p)
        if let h = n.h1 { out.append(n.p + h) }
        if let h = n.h2 { out.append(n.p + h) }
    }
    return out
}

private func placeObject(_ o: inout Obj, _ pts: [Pt]) {
    guard o.type == .arrow else { o.p = pts[0]; return }
    o.a = pts[0]; o.m = pts[1]; o.b = pts[2]
    var at = 3
    o.points?.mutateEach { n in
        n.p = pts[at]; at += 1
        if n.h1 != nil { n.h1 = pts[at] - n.p; at += 1 }
        if n.h2 != nil { n.h2 = pts[at] - n.p; at += 1 }
    }
}

private func samePlace(_ a: [Pt], _ b: [Pt]) -> Bool {
    a.count == b.count && zip(a, b).allSatisfy { abs($0.x - $1.x) <= samePx && abs($0.y - $1.y) <= samePx }
}

private func read(_ o: Obj, _ f: Frame) -> (marks: [Pt], side: Int) {
    let pts = objectPoints(o)
    let guess = f.side(pts[0].x)
    if let stash = o.onPitch, stash.pitch == f.pitch.id, stash.points.count == pts.count {
        for side in [guess, 1 - guess] where samePlace(stash.points.map { f.place($0, side) }, pts) {
            return (stash.points, side)
        }
    }
    func tidy(_ n: Double) -> Double { (n * 1e6).rounded() / 1e6 }
    return (pts.map { let uv = f.read($0, guess); return Pt(x: tidy(uv.x), y: tidy(uv.y)) }, guess)
}

private func sizeNames(_ o: Obj) -> [String] {
    switch o.type {
    case .player: ["player", "name"]
    case .arrow: [o.measure ? "measure" : "arrow"]
    case .text: ["text"]
    default: []
    }
}

private func sizeOn(_ o: Obj, _ name: String) -> Double {
    switch name {
    case "player": o.r
    case "name": o.nameSize
    case "text": o.size
    default: o.width
    }
}

private func putSize(_ o: inout Obj, _ name: String, _ v: Double) {
    switch name {
    case "player": o.r = v
    case "name": o.nameSize = v
    case "text": o.size = v
    default: o.width = v
    }
}

private func carry(_ obj: Obj, _ marks: [Pt], to: Frame, side: Int, from: Frame,
                   sizes: (from: BoardSizes, to: BoardSizes)) -> Obj {
    var o = obj
    placeObject(&o, marks.map { to.place($0, side) })

    let src = from.scale, dst = to.scale
    let scale = ((dst.x / src.x) * (dst.y / src.y)).squareRoot()
    let wasUp = from.pitch.orientation != .horizontal, isUp = to.pitch.orientation != .horizontal
    let turn: Double = wasUp == isUp ? 0 : isUp ? -90 : 90
    if o.type == .player {
        o.facing = obj.facing.map { ($0 + turn).turn360 }
        o.arms = obj.arms.map { ($0 + turn).turn360 }
    } else if o.type == .box {
        o.w = obj.w * scale
        o.h = obj.h * scale
        o.rotation = (obj.rotation + turn).turn360
        // a quarter turn done by swapping, so there and back is exact
        func hang(_ d: Pt) -> Pt {
            let q = turn == -90 ? Pt(x: d.y, y: -d.x) : turn == 90 ? Pt(x: -d.y, y: d.x) : d
            return q * scale
        }
        let centre = o.p
        o.corners = obj.corners?.map {
            PathNode(centre + hang($0.p - obj.p), $0.c, h1: $0.h1.map(hang), h2: $0.h2.map(hang))
        }
    }

    // A piece at the size its board gave it takes the next board's size. One
    // sized by hand keeps its proportion instead.
    let handed = obj.onPitch?.pitch == from.pitch.id ? obj.onPitch?.sizes : nil
    let names = sizeNames(o)
    for name in names {
        let had = sizeOn(o, name), was = sizes.from[name], next = sizes.to[name]
        let given = handed?[name].map { abs(had - $0) <= samePx } ?? false
        putSize(&o, name, given || abs(had - was) <= samePx ? next : had * next / was)
    }
    let ladder = names.first ?? "player"
    let along = sizes.to[ladder] / sizes.from[ladder]
    switch o.type {
    case .arrow: o.headSize *= along
    case .marker: o.w *= along
    case .ball, .cone, .goal, .image: o.size *= along
    default: break
    }
    o.onPitch = PitchStash(pitch: to.pitch.id, points: marks,
                           sizes: Dictionary(uniqueKeysWithValues: names.map { ($0, sizes.to[$0]) }))
    o.mirrorOf = nil
    return o
}

/// Everything about an object except which one it is and where it stands.
private func mirrorLook(_ obj: Obj) -> Obj {
    var o = obj
    o.id = ""; o.mirrorOf = nil; o.onPitch = nil; o.group = nil
    o.p = .zero; o.a = .zero; o.m = .zero; o.b = .zero
    o.corners = nil; o.points = nil
    return o
}

func remapObjects(_ objects: [Obj], from: Pitch, _ fromH: Double, to: Pitch, _ toH: Double,
                  sizes: (from: BoardSizes, to: BoardSizes)) -> [Obj] {
    let src = Frame(pitch: from, h: fromH), dst = Frame(pitch: to, h: toH)
    let items = objects.map { (obj: $0, at: read($0, src)) }
    let wasTwo = from.orientation == .sideBySide, isTwo = to.orientation == .sideBySide

    // the copies made for the second pitch go again, unless someone has changed them
    func stale(_ item: (obj: Obj, at: (marks: [Pt], side: Int))) -> Bool {
        guard wasTwo, !isTwo, let id = item.obj.mirrorOf, item.at.side == 1,
              let source = items.first(where: { $0.obj.id == id }), source.at.side == 0,
              mirrorLook(source.obj) == mirrorLook(item.obj) else { return false }
        return samePlace(source.at.marks.map { src.place($0, 1) }, objectPoints(item.obj))
    }

    let holds = wasTwo && isTwo
    let kept = items.filter { !stale($0) }
    let one = kept.map { item in
        var o = carry(item.obj, item.at.marks, to: dst, side: holds ? item.at.side : 0, from: src, sizes: sizes)
        if holds { o.mirrorOf = item.obj.mirrorOf }
        return o
    }
    guard isTwo, !wasTwo else { return one }
    return one + kept.map { item in
        var o = carry(item.obj, item.at.marks, to: dst, side: 1, from: src, sizes: sizes)
        o.id = uid()
        o.mirrorOf = item.obj.id
        return o
    }
}

/// Where a formation slot stands: along the pitch, so up the board on a full pitch.
func formationPoint(depth: Double, across: Double, on scene: BoardScene) -> Pt {
    let style = scene.style
    if style.orientation == .verticalFull {
        return Frame(pitch: style, h: scene.h).place(Pt(x: depth, y: across), 0)
    }
    return Pt(x: depth * boardW, y: across * scene.h)
}

func attackAngle(_ pitch: Pitch, away: Bool) -> Double {
    pitch.orientation == .verticalFull ? (away ? 90 : 270) : (away ? 180 : 0)
}
