import CoreGraphics
import Foundation

struct Match: Equatable, Sendable {
    var home = "", away = "", homeScore = "0", awayScore = "0", clock = "", date = ""
    var showScoreboard = false, showTeams = false
    var extra: JSONObject = [:]

    init() {}
    init(json: JSON?) {
        guard let o = json?.object else { return }
        func score(_ k: String) -> String { let s = bounded(o[k], 8); return s.isEmpty ? "0" : s }
        home = bounded(o["home"], 100); away = bounded(o["away"], 100)
        homeScore = score("homeScore"); awayScore = score("awayScore")
        clock = bounded(o["clock"], 20); date = bounded(o["date"], 40)
        showScoreboard = o["showScoreboard"]?.isTrue ?? false
        showTeams = o["showTeams"]?.isTrue ?? false
        let known: Set = ["home", "away", "homeScore", "awayScore", "clock", "date", "showScoreboard", "showTeams"]
        extra = o.filter { !known.contains($0.key) }
    }
    var json: JSON {
        var o = extra
        o["home"] = .str(home); o["away"] = .str(away)
        o["homeScore"] = .str(homeScore); o["awayScore"] = .str(awayScore)
        o["clock"] = .str(clock); o["date"] = .str(date)
        o["showScoreboard"] = .bool(showScoreboard); o["showTeams"] = .bool(showTeams)
        return .obj(o)
    }
}

/// One board's drawing, in the website's version 4 format.
struct BoardScene: Equatable, Sendable {
    var pitch = "pitch"
    var h: Double = 618
    var paper: Paper = .white
    var match = Match()
    var arrowLegend: [String: String] = [:]
    var look = Look()
    var objects: [Obj] = []
    var extra: JSONObject = [:]

    init(pitch id: String = "pitch") {
        let style = Pitch.find(id)
        pitch = style.id
        h = style.boardH
    }

    init(json: JSON) {
        let version = json["version"]?.number
        if let version, [2, 3, 4].contains(version), let raw = json["objects"]?.array {
            let style = Pitch.find(json["pitch"]?.string)
            pitch = style.id
            h = style.live ? finite(json["board"]?["h"], style.boardH, 100, 4000) : style.boardH
            if let p = json["paper"]?.string.flatMap(Paper.init(rawValue:)), p != .white { paper = p }
            else if json["dark"]?.isTrue ?? false { paper = .dark }
            match = Match(json: json["match"])
            for dash in Dash.allCases {
                let meaning = bounded(json["arrowLegend"]?[dash.rawValue], 100).trimmed
                if !meaning.isEmpty { arrowLegend[dash.rawValue] = meaning }
            }
            look = Look(json: json["appearance"])
            objects = raw.prefix(2000).compactMap { Obj(json: $0) }
            if version != 4 { objects = objects.drawOrder }
            let known: Set = ["version", "board", "pitch", "paper", "dark", "match", "arrowLegend", "appearance", "objects"]
            extra = (json.object ?? [:]).filter { !known.contains($0.key) }
            return
        }
        // version 1 files, and the bare list of objects before them
        let kits = ["home": "#1e2f6f", "away": "#e02020", "neutral": "#9ca3af"]
        for item in (json["objects"]?.array ?? json.array ?? []).prefix(2000) {
            guard var o = item.object else { continue }
            switch o["type"]?.string {
            case "player":
                o["color"] = .str(kits[o["team"]?.string ?? ""] ?? "#9ca3af")
                for key in ["team", "label", "name", "r", "nameSize"] { o[key] = nil }
            case "ball": o["size"] = .num(20)
            case "arrow":
                let x = finite(o["x"], 0), y = finite(o["y"], 0)
                let x2 = finite(o["x2"], x), y2 = finite(o["y2"], y)
                o["x1"] = .num(x); o["y1"] = .num(y)
                o["x2"] = .num(x2); o["y2"] = .num(y2)
                o["mx"] = .num((x + x2) / 2); o["my"] = .num((y + y2) / 2)
                for key in ["width", "points", "curved", "dash", "measure", "headSize"] { o[key] = nil }
            case "text":
                o["size"] = .num(18); o["bold"] = .bool(true); o["color"] = .str("#111111"); o["rotation"] = .num(0)
            case "box": break
            default: continue
            }
            if let obj = Obj(json: .obj(o)) { objects.append(obj) }
        }
    }

    var json: JSON {
        var o = extra
        o["version"] = .num(4)
        o["board"] = .obj(["w": .num(boardW), "h": .num(h)])
        o["pitch"] = .str(pitch)
        if paper != .white { o["paper"] = .str(paper.rawValue) }
        o["match"] = match.json
        if !arrowLegend.isEmpty { o["arrowLegend"] = .obj(arrowLegend.mapValues { .str($0) }) }
        if let look = look.json { o["appearance"] = look }
        o["objects"] = .arr(objects.map(\.json))
        return .obj(o)
    }

    var style: Pitch { Pitch.find(pitch) }
    /// A photo has no other paper, though the board remembers the one it asked for.
    var shownPaper: Paper { style.hasPapers ? paper : .white }
    var isDark: Bool { shownPaper.isDark }
    var bounds: CGRect { CGRect(x: 0, y: 0, width: boardW, height: h) }

    func index(_ id: String?) -> Int? { id.flatMap { id in objects.firstIndex { $0.id == id } } }
    func object(_ id: String?) -> Obj? { index(id).map { objects[$0] } }

    mutating func setPaper(_ next: Paper) {
        let was = isDark
        paper = next
        if isDark != was { repaperInk() }
    }

    /// Black ink vanishes on dark paper and white ink on light, so those swap.
    private mutating func repaperInk() {
        let dark = isDark
        objects.mutateEach { o in
            guard o.type == .arrow || o.type == .text else { return }
            if dark ? isBlackish(o.color) : isWhiteish(o.color) { o.color = dark ? "#ffffff" : "#111111" }
        }
    }

    /// Change pitch, carrying everything to the same place on the new one.
    mutating func setPitch(_ id: String, height: Double? = nil, from: BoardSizes? = nil, to: BoardSizes? = nil) {
        let next = Pitch.find(id)
        let nextH = next.live ? (height ?? next.boardH) : next.boardH
        let was = isDark
        objects = remapObjects(objects, from: style, h, to: next, nextH,
                               sizes: (from ?? style.sizes, to ?? next.sizes))
        pitch = next.id
        h = nextH
        if next.live { match.showTeams = false }
        if isDark != was { repaperInk() }
    }
}
