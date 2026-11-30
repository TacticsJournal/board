import Foundation

/// How a board draws its pieces. Only what differs from the default is stored,
/// as the same nested tree the website saves.
struct Look: Equatable, Sendable {
    enum Spec {
        case number(ClosedRange<Double>, step: Double, def: Double)
        case color(String)
        case autoColor
        case choice([String], def: String)
        case font
    }

    struct Property: Identifiable {
        let key: String, group: String, label: String, spec: Spec
        var id: String { key }
    }

    static let properties: [Property] = [
        .init(key: "font", group: "type", label: "Font", spec: .font),
        .init(key: "tracking", group: "type", label: "Letter spacing", spec: .number(-3...12, step: 0.25, def: 0)),
        .init(key: "player.outline", group: "player", label: "Outline", spec: .number(0...1.2, step: 0.02, def: 0.38)),
        .init(key: "player.outlineColor", group: "player", label: "Outline colour", spec: .color("#0b0b0e")),
        .init(key: "player.shadow", group: "player", label: "Shadow", spec: .number(0...6, step: 0.25, def: 1)),
        .init(key: "player.shadowColor", group: "player", label: "Shadow colour", spec: .color("#000000")),
        .init(key: "player.shadowAngle", group: "player", label: "Shadow angle", spec: .number(0...360, step: 8, def: 56)),
        .init(key: "player.numberColor", group: "player", label: "Number colour", spec: .autoColor),
        .init(key: "player.nameColor", group: "player", label: "Name colour", spec: .color("#111827")),
        .init(key: "player.nameWeight", group: "player", label: "Name weight", spec: .choice(["normal", "bold"], def: "bold")),
        .init(key: "player.nameHalo", group: "player", label: "Name halo", spec: .number(0...10, step: 0.5, def: 0)),
        .init(key: "player.nameHaloColor", group: "player", label: "Halo colour", spec: .autoColor),
        .init(key: "marker.nameColor", group: "marker", label: "Name colour", spec: .color("#ffffff")),
        .init(key: "marker.nameHalo", group: "marker", label: "Name halo", spec: .number(0...10, step: 0.5, def: 4)),
        .init(key: "marker.nameHaloColor", group: "marker", label: "Halo colour", spec: .color("#000000")),
        .init(key: "arrow.shadow", group: "arrow", label: "Shadow", spec: .number(0...6, step: 0.25, def: 0)),
        .init(key: "arrow.head", group: "arrow", label: "Head size", spec: .number(0.3...3, step: 0.05, def: 1)),
        .init(key: "arrow.opacity", group: "arrow", label: "Opacity", spec: .number(0.1...1, step: 0.05, def: 1)),
        .init(key: "zone.border", group: "zone", label: "Border", spec: .number(0...16, step: 0.5, def: 0)),
        .init(key: "zone.borderStyle", group: "zone", label: "Border style", spec: .choice(["solid", "dashed"], def: "solid")),
        .init(key: "zone.borderColor", group: "zone", label: "Border colour", spec: .autoColor),
        .init(key: "zone.labelColor", group: "zone", label: "Label colour", spec: .autoColor),
        .init(key: "text.halo", group: "text", label: "Halo", spec: .number(0...12, step: 0.5, def: 0)),
        .init(key: "text.haloColor", group: "text", label: "Halo colour", spec: .autoColor),
    ]
    private static let byKey = Dictionary(uniqueKeysWithValues: properties.map { ($0.key, $0) })

    private var values: [String: JSON] = [:]
    var isDefault: Bool { values.isEmpty }

    init() {}

    init(json: JSON?) {
        guard let json, json.object != nil else { return }
        for prop in Self.properties {
            var at: JSON? = json[prop.key]
            if at == nil {
                at = json
                for part in prop.key.split(separator: ".") { at = at?[String(part)] }
            }
            if let at, at != .null { self[prop.key] = at }
        }
    }

    var json: JSON? {
        if values.isEmpty { return nil }
        var out: JSONObject = [:]
        for (key, value) in values {
            let parts = key.split(separator: ".").map(String.init)
            if parts.count == 1 { out[key] = value; continue }
            var inner = out[parts[0]]?.object ?? [:]
            inner[parts[1]] = value
            out[parts[0]] = .obj(inner)
        }
        return .obj(out)
    }

    static func defaultValue(_ key: String) -> JSON {
        switch byKey[key]!.spec {
        case .number(_, _, let def): .num(def)
        case .color(let def): .str(def)
        case .autoColor: .str("auto")
        case .choice(_, let def): .str(def)
        case .font: .str("default")
        }
    }

    private static func coerce(_ key: String, _ value: JSON) -> JSON {
        let def = defaultValue(key)
        switch byKey[key]!.spec {
        case .number(let range, _, _):
            return value.number.map { .num($0.clamped(range.lowerBound, range.upperBound)) } ?? def
        case .color: return normalizeHex(value.string).map { .str($0) } ?? def
        case .autoColor: return value.string == "auto" ? def : normalizeHex(value.string).map { .str($0) } ?? def
        case .choice(let all, _): return all.contains(value.string ?? "") ? value : def
        case .font:
            // a family this device cannot draw is kept, and drawn in the default
            guard let id = value.string, !id.isEmpty, id.count <= 80 else { return def }
            return value
        }
    }

    subscript(key: String) -> JSON {
        get { values[key] ?? Self.defaultValue(key) }
        set {
            let v = Self.coerce(key, newValue)
            values[key] = v == Self.defaultValue(key) ? nil : v
        }
    }

    func num(_ key: String) -> Double { self[key].number ?? 0 }
    func str(_ key: String) -> String { self[key].string ?? "" }

    /// A player's name ink, which turns light on dark paper until someone picks a colour.
    func nameColor(dark: Bool) -> String {
        dark && values["player.nameColor"] == nil ? "#f5f5f7" : str("player.nameColor")
    }
}

func rgb(_ hex: String) -> (r: Double, g: Double, b: Double)? {
    guard let h = normalizeHex(hex), let n = Int(h.dropFirst(), radix: 16) else { return nil }
    return (Double(n >> 16 & 255), Double(n >> 8 & 255), Double(n & 255))
}

func isLight(_ hex: String) -> Bool {
    guard let c = rgb(hex) else { return false }
    return (0.299 * c.r + 0.587 * c.g + 0.114 * c.b) / 255 > 0.62
}

func isWhiteish(_ hex: String) -> Bool {
    guard let c = rgb(hex) else { return false }
    return min(c.r, c.g, c.b) >= 232
}

func isBlackish(_ hex: String) -> Bool {
    guard let c = rgb(hex) else { return false }
    return max(c.r, c.g, c.b) <= 56
}

/// `auto` ink is whichever of black and white reads against what is under it.
func inkOn(_ value: String, _ under: String) -> String {
    value == "auto" ? (isLight(under) ? "#111827" : "#ffffff") : value
}
func paperInk(_ dark: Bool) -> String { dark ? "#f5f5f7" : "#0b0b0e" }
func headNeedsLine(_ hex: String, _ dark: Bool) -> Bool { dark ? isBlackish(hex) : isWhiteish(hex) }
