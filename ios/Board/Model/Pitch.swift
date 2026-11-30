import CoreGraphics
import Foundation

enum Paper: String, CaseIterable, Sendable, Identifiable {
    case white, cream, steel, slate, dark, grass
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var isDark: Bool { self != .white && self != .cream }
    var hex: String {
        switch self {
        case .white: "#ffffff"
        case .cream: "#fff5e3"
        case .steel: "#4a525a"
        case .slate: "#1b1e24"
        case .dark: "#1b1c1f"
        case .grass: "#173626"
        }
    }
}

struct BoardSizes: Equatable, Sendable {
    static let names = ["player", "name", "arrow", "measure", "text"]
    var player = 13.0, name = 18.0, arrow = 4.5, measure = 3.0, text = 22.0
    subscript(_ key: String) -> Double {
        switch key {
        case "player": player
        case "name": name
        case "arrow": arrow
        case "measure": measure
        default: text
        }
    }
}

struct Pitch: Identifiable, Equatable, Sendable {
    enum Orientation: Sendable { case horizontal, verticalHalf, verticalFull, sideBySide }
    struct Scoreboard: Equatable, Sendable { var x: Double, y: Double, logo = false }
    struct Surface: Equatable, Sendable {
        var x: [ClosedRange<Double>]
        var y: ClosedRange<Double>
        static let whole = Surface(x: [0...1], y: 0...1)
    }

    var id: String
    var label: String
    var art = ""
    var boardH: Double
    var sides = 1
    var surface: Surface?
    var scoreboard: Scoreboard?
    var awayCodeLift = 0.0
    var live = false
    var custom = false
    var missing = false
    var hidden = false
    var orientation: Orientation = .horizontal
    var sizes = BoardSizes()
    var snapX: [Double] = []
    var snapY: [Double] = []

    var hasPapers: Bool { !live && !custom }
    /// Objects are drawn at half size where the board holds two pitches.
    var k: Double { sides == 2 ? 0.5 : 1 }

    static let all: [Pitch] = [
        Pitch(id: "pitch", label: "Pitch", art: "pitch_marked", boardH: 618,
              surface: .init(x: [0.00223...0.99777], y: 0.08767...0.90909), scoreboard: .init(x: 745, y: 86),
              snapX: [42, 125, 155, 401, 645, 673, 758], snapY: [72, 158, 241, 309, 375, 460, 546]),
        Pitch(id: "pitch-up", label: "Vertical", art: "pitch_up_marked", boardH: 640,
              surface: .init(x: [-0.00131...1.00006], y: -0.01198...0.93594), scoreboard: .init(x: 75, y: 133),
              orientation: .verticalHalf,
              snapX: [161, 295, 400, 510, 637], snapY: [68, 184, 334, 601]),
        Pitch(id: "full-pitch", label: "Full Pitch", art: "full_pitch_marked", boardH: 1066,
              surface: .init(x: [-0.00025...0.999], y: -0.00135...1.00041), scoreboard: .init(x: 75, y: 133),
              orientation: .verticalFull, sizes: BoardSizes(player: 15, name: 20, text: 23),
              snapX: [163, 292, 400, 508, 637], snapY: [56, 168, 533, 899, 1010]),
        Pitch(id: "training", label: "Training", art: "training_marked", boardH: 418,
              surface: .init(x: [0.05563...0.94312], y: 0.11364...0.88636),
              scoreboard: .init(x: 745, y: 86, logo: true), awayCodeLift: 44),
        Pitch(id: "sidebyside", label: "Two pitches", art: "sidebyside_marked", boardH: 533, sides: 2,
              surface: .init(x: [0.03315...0.45372, 0.54503...0.9656], y: 0.00646...0.99354),
              scoreboard: .init(x: 400, y: 95), orientation: .sideBySide,
              snapX: [96, 150, 240, 295, 401, 504, 560, 650, 705], snapY: [32, 86, 267, 447, 503]),
        Pitch(id: "live", label: "Live", boardH: 372, live: true, hidden: true, sizes: BoardSizes(arrow: 3)),
        Pitch(id: "classic", label: "Classic", art: "pitch", boardH: 418,
              surface: .init(x: [0.00164...0.99649], y: -0.1104...1.10203),
              scoreboard: .init(x: 745, y: 86, logo: true), hidden: true),
    ]
    static let offered = all.filter { !$0.hidden }
    private static let byId = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    /// The photos saved on this device, published by `Backgrounds`.
    nonisolated(unsafe) static var custom: [String: Pitch] = [:]

    static func find(_ id: String?) -> Pitch {
        guard let id else { return all[0] }
        if let p = byId[id] ?? custom[id] { return p }
        // someone else's photo keeps its id, so the board finds it again if it turns up
        if id.hasPrefix("bg:") {
            return Pitch(id: id, label: "Missing background", boardH: 418, live: true, custom: true,
                         missing: true, sizes: BoardSizes(arrow: 3))
        }
        return all[0]
    }

    func artName(_ paper: Paper) -> String {
        paper == .white ? art : "\(art)_\(paper.rawValue)"
    }
}
