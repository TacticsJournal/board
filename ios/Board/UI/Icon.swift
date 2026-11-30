import SwiftUI

/// The website's own icons, drawn from its SVGs so the app's match exactly.
struct SVGIcon {
    struct Mark {
        var path: CGPath
        var fill: String?
        var stroke: Bool
        var width: Double
        var dash: [CGFloat]
        var cap: CGLineCap
    }
    var size: CGSize
    var marks: [Mark]

    private static let source: JSONObject = {
        guard let url = Bundle.main.url(forResource: "icons", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSON.parse(data))?.object ?? [:]
    }()
    @MainActor private static var cache: [String: SVGIcon] = [:]

    @MainActor static func named(_ name: String) -> SVGIcon? {
        if let hit = cache[name] { return hit }
        guard let j = source[name], let body = j["body"]?.string else { return nil }
        let icon = SVGIcon(body, width: j["w"]?.number ?? 24, height: j["h"]?.number ?? 24, line: j["line"]?.number)
        cache[name] = icon
        return icon
    }

    /// `line` is how wide an icon with no strokes of its own is drawn.
    init(_ body: String, width: Double, height: Double, line: Double? = nil) {
        size = CGSize(width: width, height: height)
        let reader = Reader(line: line)
        let xml = XMLParser(data: Data("<svg>\(body)</svg>".utf8))
        xml.delegate = reader
        xml.parse()
        marks = reader.marks
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var marks: [Mark] = []
        private var stack: [(style: [String: String], transform: CGAffineTransform)]

        init(line: Double?) {
            let base = line.map { ["fill": "none", "stroke": "currentColor", "stroke-width": "\($0)",
                                   "stroke-linecap": "round", "stroke-linejoin": "round"] } ?? [:]
            stack = [(base, .identity)]
        }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes a: [String: String]) {
            var (style, transform) = stack.last!
            for key in ["fill", "stroke", "stroke-width", "stroke-linecap", "stroke-dasharray"] {
                if let v = a[key] { style[key] = v }
            }
            if let t = a["transform"] { transform = Self.transform(t).concatenating(transform) }
            stack.append((style, transform))
            func n(_ key: String) -> Double { Double(a[key] ?? "") ?? 0 }
            let path: CGPath
            switch name {
            case "path": path = svgPath(a["d"] ?? "")
            case "rect":
                let rect = CGRect(x: n("x"), y: n("y"), width: n("width"), height: n("height"))
                let r = min(n("rx"), rect.width / 2, rect.height / 2)
                path = CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
            case "circle":
                path = CGPath(ellipseIn: CGRect(x: n("cx") - n("r"), y: n("cy") - n("r"), width: n("r") * 2, height: n("r") * 2), transform: nil)
            default: return
            }
            let fill = style["fill"] ?? "currentColor"
            let stroke = style["stroke"] ?? "none"
            marks.append(Mark(path: path.copy(using: &transform) ?? path, fill: fill == "none" ? nil : fill,
                              stroke: stroke != "none", width: Double(style["stroke-width"] ?? "") ?? 1,
                              dash: (style["stroke-dasharray"] ?? "").split(whereSeparator: { " ,".contains($0) })
                                  .compactMap { Double($0).map { CGFloat($0) } },
                              cap: style["stroke-linecap"] == "round" ? .round : .butt))
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            stack.removeLast()
        }

        private static func transform(_ s: String) -> CGAffineTransform {
            var out = CGAffineTransform.identity
            for match in s.matches(of: /(\w+)\(([^)]*)\)/) {
                let v = match.2.split(whereSeparator: { " ,".contains($0) }).compactMap { Double($0) }
                guard let x = v.first else { continue }
                switch match.1 {
                case "scale": out = CGAffineTransform(scaleX: x, y: v.count > 1 ? v[1] : x).concatenating(out)
                case "translate": out = CGAffineTransform(translationX: x, y: v.count > 1 ? v[1] : 0).concatenating(out)
                default: break
                }
            }
            return out
        }
    }
}

/// Reads the `d` of an SVG path.
func svgPath(_ d: String) -> CGPath {
    let path = CGMutablePath()
    let chars = Array(d.unicodeScalars)
    var i = 0
    func skip() { while i < chars.count, " ,\n\t".unicodeScalars.contains(chars[i]) { i += 1 } }
    func digit(_ c: Unicode.Scalar) -> Bool { ("0"..."9").contains(c) }
    func hasNumber() -> Bool { skip(); return i < chars.count && (digit(chars[i]) || "+-.".unicodeScalars.contains(chars[i])) }
    func number() -> Double {
        skip()
        var s = "", dot = false, exp = false
        while i < chars.count {
            let c = chars[i]
            if digit(c) {}
            else if c == "." , !dot, !exp { dot = true }
            else if c == "-" || c == "+", s.isEmpty || s.hasSuffix("e") {}
            else if c == "e", !s.isEmpty, !exp { exp = true }
            else { break }
            s.unicodeScalars.append(c)
            i += 1
        }
        return Double(s) ?? 0
    }
    // an arc's flags are single digits and may run straight into the next number
    func flag() -> Bool { skip(); defer { i += 1 }; return i < chars.count && chars[i] == "1" }

    var at = Pt.zero, start = Pt.zero, control: Pt?, quad: Pt?
    var command: Character = "M"
    while true {
        skip()
        guard i < chars.count else { break }
        if chars[i].properties.isAlphabetic { command = Character(chars[i]); i += 1 }
        else if !hasNumber() { break }
        let relative = command.isLowercase
        func point() -> Pt { let p = Pt(x: number(), y: number()); return relative ? p + at : p }
        var nextControl: Pt?, nextQuad: Pt?
        switch command.uppercased() {
        case "M":
            at = point(); start = at
            path.move(to: at)
            command = relative ? "l" : "L"
        case "L": at = point(); path.addLine(to: at)
        case "H": let x = number(); at.x = relative ? at.x + x : x; path.addLine(to: at)
        case "V": let y = number(); at.y = relative ? at.y + y : y; path.addLine(to: at)
        case "C":
            let a = point(), b = point(), end = point()
            path.addCurve(to: end, control1: a, control2: b)
            nextControl = b; at = end
        case "S":
            let a = control.map { at * 2 - $0 } ?? at
            let b = point(), end = point()
            path.addCurve(to: end, control1: a, control2: b)
            nextControl = b; at = end
        case "Q":
            let a = point(), end = point()
            path.addQuadCurve(to: end, control: a)
            nextQuad = a; at = end
        case "T":
            let a = quad.map { at * 2 - $0 } ?? at, end = point()
            path.addQuadCurve(to: end, control: a)
            nextQuad = a; at = end
        case "A":
            let rx = number(), ry = number(), turn = number(), large = flag(), sweep = flag(), end = point()
            arc(path, from: at, to: end, rx: abs(rx), ry: abs(ry), turn: turn, large: large, sweep: sweep)
            at = end
        case "Z":
            path.closeSubpath()
            at = start
        default: return path
        }
        control = nextControl
        quad = nextQuad
    }
    return path
}

private func arc(_ path: CGMutablePath, from a: Pt, to b: Pt, rx: Double, ry: Double, turn: Double, large: Bool, sweep: Bool) {
    guard rx > 0, ry > 0, a != b else { path.addLine(to: b); return }
    let half = ((a - b) * 0.5).rotated(-turn)
    let grow = max(1, sqrt(pow(half.x / rx, 2) + pow(half.y / ry, 2)))
    let rx = rx * grow, ry = ry * grow
    let top = rx * rx * ry * ry - rx * rx * half.y * half.y - ry * ry * half.x * half.x
    let low = rx * rx * half.y * half.y + ry * ry * half.x * half.x
    let k = (large == sweep ? -1 : 1) * sqrt(max(0, top / low))
    let c = Pt(x: k * rx * half.y / ry, y: -k * ry * half.x / rx)
    let from = atan2((half.y - c.y) / ry, (half.x - c.x) / rx)
    var by = atan2((-half.y - c.y) / ry, (-half.x - c.x) / rx) - from
    if sweep, by < 0 { by += 2 * .pi }
    if !sweep, by > 0 { by -= 2 * .pi }
    let centre = c.rotated(turn) + (a + b) * 0.5
    let t = CGAffineTransform(translationX: centre.x, y: centre.y).rotated(by: turn.radians).scaledBy(x: rx, y: ry)
    path.addRelativeArc(center: .zero, radius: 1, startAngle: from, delta: by, transform: t)
}

struct Icon: View {
    let name: String
    var size: Double = 22
    /// Overrides how wide the icon's own lines are.
    var line: Double?

    var body: some View {
        Canvas { ctx, box in
            guard let icon = SVGIcon.named(name) else { return }
            draw(icon, &ctx, box, line: line)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A one-off drawing written as SVG.
struct Drawing: View {
    private let icon: SVGIcon
    private let size: CGSize
    init(_ body: String, _ w: Double, _ h: Double, line: Double? = nil, scale: Double = 1) {
        icon = SVGIcon(body, width: w, height: h, line: line)
        size = CGSize(width: w * scale, height: h * scale)
    }
    var body: some View {
        Canvas { ctx, box in draw(icon, &ctx, box, line: nil) }
            .frame(width: size.width, height: size.height)
            .accessibilityHidden(true)
    }
}

private func draw(_ icon: SVGIcon, _ ctx: inout GraphicsContext, _ box: CGSize, line: Double?) {
    let k = min(box.width / icon.size.width, box.height / icon.size.height)
    ctx.translateBy(x: (box.width - icon.size.width * k) / 2, y: (box.height - icon.size.height * k) / 2)
    ctx.scaleBy(x: k, y: k)
    for m in icon.marks {
        let path = Path(m.path)
        if let fill = m.fill {
            let shade: GraphicsContext.Shading = fill.hasPrefix("#") ? .color(Color(hex: fill))
                : fill.hasPrefix("var(") ? .color(.card) : .foreground
            ctx.fill(path, with: shade)
        }
        if m.stroke {
            ctx.stroke(path, with: .foreground, style: StrokeStyle(
                lineWidth: line ?? m.width, lineCap: m.cap, lineJoin: .round, dash: m.dash))
        }
    }
}
