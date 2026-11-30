import Foundation
import Observation

enum TeamSide: String, CaseIterable {
    case home, away
    var label: String { rawValue.capitalized }
    var other: TeamSide { self == .home ? .away : .home }
    /// The keeper stands out from both kits, and from the other keeper.
    var keeper: String { self == .away ? "#d1d5db" : "#6b7280" }
    var fallback: String { self == .home ? "#e02020" : "#1e2f6f" }
}

struct SquadPlayer: Equatable {
    var name: String, number = "", position = ""
    /// Some lists put the number after the name too.
    var plainName: String { name.replacingOccurrences(of: #"\s+#?\d+\s*$"#, with: "", options: .regularExpression).trimmed }
}

struct Team: Equatable {
    var name: String, short = "", color: String, colours: [String], roster: [SquadPlayer] = [], side: TeamSide
    static let fallbackColours = ["#e02020", "#1e2f6f", "#16a34a", "#facc15"]

    init(name: String, short: String, color: String, colours: [String], roster: [SquadPlayer], side: TeamSide) {
        (self.name, self.short, self.color, self.colours, self.roster, self.side) = (name, short, color, colours, roster, side)
    }
    init?(json: JSON) {
        let name = bounded(json["name"], 100).trimmed
        guard !name.isEmpty, let side = TeamSide(rawValue: json["side"]?.string ?? "") else { return nil }
        self.name = name
        self.side = side
        short = bounded(json["short"], 20)
        colours = (json["colours"]?.array ?? []).compactMap { normalizeHex($0.string) }
        color = normalizeHex(json["color"]?.string) ?? colours.first ?? side.fallback
        roster = (json["roster"]?.array ?? []).compactMap {
            let name = bounded($0["name"], 120)
            return name.isEmpty ? nil : SquadPlayer(name: name, number: bounded($0["number"], 20), position: bounded($0["position"], 40))
        }
    }
    var json: JSON {
        .obj(["name": .str(name), "short": .str(short), "color": .str(color), "side": .str(side.rawValue),
              "colours": .arr(colours.map { .str($0) }),
              "roster": .arr(roster.map {
                  .obj(["name": .str($0.name), "number": .str($0.number), "position": .str($0.position)])
              })])
    }

    /// What a scoreboard writes: ARS, not Arsenal.
    var code: String {
        if !short.trimmed.isEmpty { return String(short.trimmed.uppercased().prefix(4)) }
        let words = name.replacingOccurrences(of: "[^A-Za-z\\s]", with: " ", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).map(String.init)
            .filter { $0.range(of: "^(a?fc|cf|sc|ac|as|ss|ssc|rc|cd|sv|de|club|real)$", options: [.regularExpression, .caseInsensitive]) == nil }
        return String((words.first ?? name).prefix(3)).uppercased()
    }

    var squadByNumber: [SquadPlayer] {
        roster.enumerated().sorted {
            (Int($0.element.number) ?? 999, $0.offset) < (Int($1.element.number) ?? 999, $1.offset)
        }.map(\.element)
    }
}

extension Editor {
    func team(_ side: TeamSide) -> Team? { teams.first { $0.side == side } }
    var activeTeam: Team? { team(activeSide) ?? team(activeSide.other) }

    func kit(_ side: TeamSide) -> String {
        if let team = team(side) { return team.color }
        if side == .home { return defaults.playerColor }
        return defaults.playerColor == "#1e2f6f" ? "#e02020" : "#1e2f6f"
    }

    func activate(_ side: TeamSide) {
        activeSide = side
        if let team = team(side) { defaults.playerColor = team.color }
    }

    private func wears(_ o: Obj, _ team: Team, _ all: [Team]) -> Bool {
        guard o.type == .player else { return false }
        if let name = o.team { return name == team.name }
        return o.color == team.color && !all.contains { $0.name != team.name && $0.color == team.color }
    }

    func players(of team: Team) -> [Obj] { scene.objects.filter { wears($0, team, teams) } }

    /// Put a team on its side, moving the last team's players over to it. If
    /// the last team had none, the new one starts with eleven and this is true.
    @discardableResult
    func setTeam(_ next: Team) -> Bool {
        let before = teams
        let replaced = team(next.side).flatMap { $0.name == next.name ? nil : $0 }
        teams.removeAll { $0.name == next.name || $0.side == next.side }
        teams.append(next)
        teams.sort { $0.side == .home && $1.side == .away }
        savePrefs()
        let fresh = !(before.first { $0.side == next.side }.map { old in scene.objects.contains { wears($0, old, before) } } ?? false)
        apply { s in
            putCodes(&s)
            guard let replaced else { return }
            for i in s.objects.indices where wears(s.objects[i], replaced, before) {
                if s.objects[i].color == replaced.color { s.objects[i].color = next.color }
                s.objects[i].team = next.name
            }
        }
        activate(next.side)
        if fresh { addEleven(next.side) }
        return fresh
    }

    func clearTeam(_ side: TeamSide) {
        teams.removeAll { $0.side == side }
        savePrefs()
        apply(putCodes)
    }

    private func putCodes(_ s: inout BoardScene) {
        s.match.home = team(.home)?.code ?? ""
        s.match.away = team(.away)?.code ?? ""
        if !teams.isEmpty { s.match.showTeams = true }
    }

    func setKit(_ side: TeamSide, _ color: String) {
        guard let i = teams.firstIndex(where: { $0.side == side }), teams[i].color != color else { return }
        let old = teams[i], all = teams
        teams[i].color = color
        if !teams[i].colours.contains(color) { teams[i].colours.insert(color, at: 0) }
        savePrefs()
        activate(side)
        apply { s in
            for j in s.objects.indices where wears(s.objects[j], old, all) && s.objects[j].color == old.color {
                s.objects[j].color = color
            }
        }
    }

    /// The next kit along, skipping whatever the other side is wearing.
    func nextKit(_ side: TeamSide) {
        guard let team = team(side) else { return }
        let full = team.colours.count > 1 ? team.colours
            : [team.color] + Team.fallbackColours.filter { $0 != team.color }
        let clear = full.filter { $0 != self.team(side.other)?.color }
        let kits = clear.count > 1 ? clear : full
        setKit(side, kits[((kits.firstIndex(of: team.color) ?? -1) + 1) % kits.count])
    }

    private func mirrorBoard(_ s: inout BoardScene) {
        s.objects.mutateEach { o in
            o.mirrorX(boardW / 2)
            if let a = o.facing { o.facing = (180 - a).turn360 }
            if let a = o.arms { o.arms = (180 - a).turn360 }
        }
        s.objects.trackBall()
        swap(&s.match.home, &s.match.away)
        swap(&s.match.homeScore, &s.match.awayScore)
    }

    func flipBoard() { apply(mirrorBoard) }

    func swapSides() {
        guard teams.count == 2 else { return }
        for i in teams.indices { teams[i].side = teams[i].side.other }
        teams.sort { $0.side == .home && $1.side == .away }
        savePrefs()
        apply(mirrorBoard)
    }

    // MARK: adding players

    private var nextSpot: Pt {
        let n = scene.objects.filter { $0.type == .player }.count
        return Pt(x: 160 + Double(n / 4) * 56, y: scene.h * 0.25 + Double(n % 4) * 56)
    }

    private func newPlayer(_ at: Pt, color: String, team: String?, away: Bool) -> Obj {
        var o = Obj(.player, at: at)
        o.r = defaults.playerSize
        o.nameSize = defaults.nameSize
        o.namePos = .auto
        o.color = color
        o.showLabel = defaults.showNumbers
        o.team = team
        let angle = attackAngle(scene.style, away: away)
        if defaults.facing { o.facing = angle }
        if defaults.arms { o.arms = angle }
        return o
    }

    func addPlayer(_ side: TeamSide, keeper: Bool = false) {
        let team = team(side)
        if team != nil { activate(side) }
        add(newPlayer(nextSpot, color: keeper ? side.keeper : kit(side), team: team?.name, away: team != nil && side == .away))
        tool = .player
    }

    func addMarker() {
        var o = Obj(.marker, at: nextSpot)
        o.w = 54
        add(o)
    }

    /// A 4-4-2, on the side's own half.
    func addEleven(_ side: TeamSide) {
        let slots: [(x: Double, y: Double)] = [
            (0.12, 0.5), (0.29, 0.16), (0.29, 0.38), (0.29, 0.62), (0.29, 0.84),
            (0.54, 0.16), (0.54, 0.38), (0.54, 0.62), (0.54, 0.84), (0.86, 0.35), (0.86, 0.65),
        ]
        let team = team(side)
        let made = slots.enumerated().map { i, slot in
            let home = 0.06 + (slot.x - 0.12) / (0.86 - 0.12) * 0.4
            let at = formationPoint(depth: side == .away ? 1 - home : home, across: slot.y, on: scene)
            return newPlayer(at, color: i == 0 ? side.keeper : kit(side), team: team?.name, away: side == .away)
        }
        apply { s in
            for o in made { s.objects.insertByTier(o) }
            s.objects.trackBall()
        }
        select([made[0].id])
    }

    func squad(for o: Obj) -> [SquadPlayer] {
        if let team = teams.first(where: { $0.name == o.team }) { return team.squadByNumber }
        return teams.flatMap(\.squadByNumber)
    }
}

struct Club: Identifiable, Equatable {
    var id: String, name: String, short: String, league: String, colours: [String], loved = 0.0, alt: [String] = []

    init?(json j: JSON) {
        guard let id = j["idTeam"]?.string, let name = j["strTeam"]?.string else { return nil }
        self.id = id
        self.name = name
        short = j["strTeamShort"]?.string ?? ""
        league = j["strLeague"]?.string ?? ""
        colours = (j["colours"]?.array ?? [j["strColour1"], j["strColour2"], j["strColour3"]].compactMap { $0 })
            .compactMap { normalizeHex($0.string) }
        loved = j["loved"]?.number ?? 0
        alt = j["alt"]?.array?.compactMap(\.string) ?? []
    }

    var names: [String] { ([name, short] + alt).filter { !$0.isEmpty }.map(Self.fold) }
    /// Lower case without accents, so "sao paulo" finds São Paulo.
    static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}

/// Finds clubs and their squads, from the same public sources as the website.
enum TeamSearch {
    static let clubs: [Club] = {
        guard let url = Bundle.main.url(forResource: "teams-index", withExtension: "json"),
              let data = try? Data(contentsOf: url), let json = try? JSON.parse(data) else { return [] }
        return (json["teams"]?.array ?? []).compactMap { Club(json: $0) }
    }()

    /// The bundled clubs that match. Names that start with it come first, then the better known.
    static func known(_ query: String) -> [Club] {
        let needle = Club.fold(query.trimmed)
        guard !needle.isEmpty else { return [] }
        var starts: [Club] = [], holds: [Club] = []
        for club in clubs {
            let names = club.names
            if names.contains(where: { n in
                n.hasPrefix(needle) || n.split(whereSeparator: { $0.isWhitespace || $0 == "/" || $0 == "-" }).contains { $0.hasPrefix(needle) }
            }) { starts.append(club) } else if names.contains(where: { $0.contains(needle) }) { holds.append(club) }
        }
        func rank(_ a: Club, _ b: Club) -> Bool { a.loved != b.loved ? a.loved > b.loved : a.name < b.name }
        return starts.sorted(by: rank) + holds.sorted(by: rank)
    }

    struct Busy: Error {}

    private static func get(_ base: String, _ query: [String: String]) async throws -> JSON {
        var parts = URLComponents(string: base)!
        parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        let (data, response) = try await URLSession.shared.data(from: parts.url!)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 429 { throw Busy() }
        guard status == 200 else { throw URLError(.badServerResponse) }
        return try JSON.parse(data)
    }

    private static let sportsDB = "https://www.thesportsdb.com/api/v1/json/123/"

    static func search(_ query: String) async throws -> [Club] {
        let found = try await get(sportsDB + "searchteams.php", ["t": query])
        return (found["teams"]?.array ?? []).filter { $0["strSport"]?.string == "Soccer" }.compactMap { Club(json: $0) }
    }

    /// The current squad, attackers first, and where it came from.
    static func squad(_ club: Club) async throws -> (players: [SquadPlayer], source: String) {
        var source = "Wikipedia (current squad)"
        var found = (try? await wikipedia(club.name)) ?? []
        try Task.checkCancellation()
        if found.isEmpty {
            source = "TheSportsDB (may be outdated)"
            // these free lists can be years out of date, so they are only a fallback
            let json = try await get(sportsDB + "lookup_all_players.php", ["id": club.id])
            found = (json["player"]?.array ?? []).compactMap { p in
                let position = p["strPosition"]?.string ?? ""
                guard let name = p["strPlayer"]?.string, !name.isEmpty,
                      !matches(position, "coach|manager|director|physio|analyst|scout|president") else { return nil }
                return SquadPlayer(name: name, number: p["strNumber"]?.string ?? "", position: position)
            }
        }
        func rank(_ p: SquadPlayer) -> Int {
            if matches(p.position, #"^(fw|fwd|forward|striker|winger|attacker)|\b(st|cf|lw|rw)\b"#) { return 0 }
            if matches(p.position, #"^(mf|mid|midfielder)|\b(cm|dm|am|lm|rm)\b"#) { return 1 }
            if matches(p.position, #"^(df|def|defender|back)|\b(cb|lb|rb|lwb|rwb)\b"#) { return 2 }
            if matches(p.position, #"^(gk|goalkeeper|keeper)\b"#) { return 3 }
            return 1
        }
        return (found.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element), source)
    }

    private static func matches(_ s: String, _ pattern: String) -> Bool {
        s.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func wiki(_ query: [String: String]) async throws -> JSON {
        try await get("https://en.wikipedia.org/w/api.php", query.merging(["format": "json"]) { a, _ in a })
    }

    private static func wikipedia(_ team: String) async throws -> [SquadPlayer] {
        let found = try await wiki(["action": "query", "list": "search", "srsearch": "\(team) football", "srlimit": "6"])
        let titles = (found["query"]?["search"]?.array ?? []).compactMap { $0["title"]?.string }
            .filter { !matches($0, #"season|list of|w\.f\.c|women|under-\d|records|history"#) }.prefix(3)
        for title in titles {
            guard let page = try? await wiki(["action": "parse", "page": title, "prop": "sections"]) else { continue }
            let sections = page["parse"]?["sections"]?.array ?? []
            let wanted = ["^current squad", "first[ -]team squad", "^(squad|players)$"]
            guard let section = wanted.lazy.compactMap({ w in sections.first { matches($0["line"]?.string ?? "", w) } }).first,
                  let index = section["index"]?.string ?? section["index"]?.number.map({ String(Int($0)) }),
                  let text = try? await wiki(["action": "parse", "page": title, "prop": "wikitext", "section": index])
            else { continue }
            let squad = parse(text["parse"]?["wikitext"]?["*"]?.string ?? "")
            if squad.count >= 5 { return squad }
        }
        return []
    }

    /// The players in a squad section, each a `{{fs player|...}}` or its national-team form.
    static func parse(_ text: String) -> [SquadPlayer] {
        func swap(_ s: String, _ pattern: String, _ with: String = "") -> String {
            s.replacingOccurrences(of: pattern, with: with, options: [.regularExpression, .caseInsensitive])
        }
        var out: [SquadPlayer] = []
        var from = text.startIndex
        while let start = text.range(of: #"\{\{\s*(?:fs player|football squad player|nat fs g player|nat fs player)\s*\|"#,
                                     options: [.regularExpression, .caseInsensitive], range: from..<text.endIndex) {
            var depth = 1, i = start.upperBound
            while i < text.endIndex, depth > 0 {
                if text[i...].hasPrefix("{{") { depth += 1; i = text.index(i, offsetBy: 2) }
                else if text[i...].hasPrefix("}}") { depth -= 1; i = text.index(i, offsetBy: 2) }
                else { i = text.index(after: i) }
            }
            from = i
            guard depth == 0 else { break }
            var body = String(text[start.upperBound..<text.index(i, offsetBy: -2)])
            body = swap(body, #"<ref[\s\S]*?(?:/>|</ref>)"#)
            while matches(body, #"\{\{[^{}]*\}\}"#) { body = swap(body, #"\{\{[^{}]*\}\}"#) }
            body = swap(body, #"\[\[(?:[^\]|]*\|)?([^\]|]*)\]\]"#, "$1")
            var fields: [String: String] = [:]
            for part in body.components(separatedBy: "|") {
                guard let eq = part.firstIndex(of: "=") else { continue }
                fields[String(part[..<eq]).trimmed.lowercased()] = String(part[part.index(after: eq)...]).trimmed
            }
            let name = swap(fields["name"] ?? "", "<[^>]*>").trimmed
            if !name.isEmpty { out.append(SquadPlayer(name: name, number: fields["no"] ?? "", position: fields["pos"] ?? "")) }
        }
        return out
    }
}
