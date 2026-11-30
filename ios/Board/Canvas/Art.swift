import CoreText
import UIKit

extension UIColor {
    convenience init(hex: String, alpha: Double = 1) {
        let c = rgb(hex) ?? (0, 0, 0)
        self.init(red: c.r / 255, green: c.g / 255, blue: c.b / 255, alpha: alpha)
    }
}

/// The pictures boards are drawn with, loaded once. The bundled ones are the
/// website's own files.
enum Art {
    static let coneAspect = 154.0 / 256, smallGoalAspect = 288.0 / 512, bigGoalAspect = 209.0 / 512
    static let markerAspect = 1563.0 / 2844, liveScoreboardAspect = 778.0 / 3176
    /// The ground ellipse inside the marker picture, as fractions of it.
    static let markerEllipse = (cx: 1300.0 / 2844, cy: 561.0 / 1563, rx: 1013.0 / 2844, ry: 314.5 / 1563)

    private static let cache = NSCache<NSString, UIImage>()

    private static func cached(_ key: String, _ load: () -> UIImage?) -> UIImage? {
        if let hit = cache.object(forKey: key as NSString) { return hit }
        // decoded now, so the first frame that draws it isn't slow
        guard let image = load().map({ $0.preparingForDisplay() ?? $0 }) else { return nil }
        cache.setObject(image, forKey: key as NSString)
        return image
    }

    static func image(_ name: String) -> UIImage? {
        cached(name) {
            for ext in ["png", "jpeg", "jpg"] {
                if let url = Bundle.main.url(forResource: name, withExtension: ext) {
                    return UIImage(contentsOfFile: url.path)
                }
            }
            return nil
        }
    }

    static let marker: UIImage? = {
        guard let sheet = image("live_player")?.cgImage else { return nil }
        let k = Double(sheet.width) / 4096
        return sheet.cropping(to: CGRect(x: 752 * k, y: 1486 * k, width: 2844 * k, height: 1563 * k))
            .map { UIImage(cgImage: $0) }
    }()

    static func background(_ style: Pitch, _ paper: Paper) -> UIImage? {
        if style.custom { return style.missing ? nil : cached(style.id) { Backgrounds.image(style.id) } }
        return style.live ? nil : image(style.artName(paper))
    }

    static func forget(_ id: String) { cache.removeObject(forKey: id as NSString) }
}

/// The faces a board's lettering can be set in.
enum BoardFont {
    struct Choice: Identifiable { let id: String, label: String }
    static let system = [Choice(id: "default", label: "Board default"), Choice(id: "condensed", label: "Condensed"),
                         Choice(id: "humanist", label: "Humanist"), Choice(id: "serif", label: "Serif"),
                         Choice(id: "mono", label: "Mono")]
    static let bundled = [
        ("barlow-condensed", "Barlow Condensed"), ("roboto-condensed", "Roboto Condensed"),
        ("fira-sans-condensed", "Fira Sans Condensed"), ("oswald", "Oswald"), ("teko", "Teko"),
        ("anton", "Anton"), ("bebas-neue", "Bebas Neue"), ("archivo", "Archivo"),
        ("inter-tight", "Inter Tight"), ("work-sans", "Work Sans"), ("ibm-plex-sans", "IBM Plex Sans"),
        ("space-grotesk", "Space Grotesk"), ("rubik", "Rubik"), ("source-serif-4", "Source Serif 4"),
        ("playfair-display", "Playfair Display"), ("jetbrains-mono", "JetBrains Mono"),
    ].map { Choice(id: $0.0, label: $0.1) }

    static let all = system + bundled

    static func label(_ id: String) -> String {
        all.first { $0.id == id }?.label ?? id
    }

    private static let descriptors = NSCache<NSString, CTFontDescriptor>()

    private static func descriptor(_ id: String, bold: Bool) -> CTFontDescriptor? {
        guard bundled.contains(where: { $0.id == id }) else { return nil }
        let key = "\(id)-\(bold ? 700 : 400)" as NSString
        if let hit = descriptors.object(forKey: key) { return hit }
        let url = Bundle.main.url(forResource: key as String, withExtension: "woff2")
            ?? Bundle.main.url(forResource: "\(id)-400", withExtension: "woff2")
        guard let url, let found = (CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor])?.first
        else { return nil }
        descriptors.setObject(found, forKey: key)
        return found
    }

    static func font(_ id: String, size: Double, bold: Bool) -> UIFont {
        func named(_ plain: String, _ heavy: String) -> UIFont? { UIFont(name: bold ? heavy : plain, size: size) }
        let fallback = UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        switch id {
        case "condensed": return UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular, width: .condensed)
        case "humanist": return named("TrebuchetMS", "TrebuchetMS-Bold") ?? fallback
        case "serif": return named("Georgia", "Georgia-Bold") ?? fallback
        case "mono": return .monospacedSystemFont(ofSize: size, weight: bold ? .bold : .regular)
        case "helvetica": return named("Helvetica", "Helvetica-Bold") ?? fallback
        default:
            guard let d = descriptor(id, bold: bold) else { return fallback }
            return CTFontCreateWithFontDescriptor(d, size, nil) as UIFont
        }
    }
}

/// Lettering laid out the way the website's canvas does it: one font size per
/// line, with the letters centred in it.
struct Lettering {
    let lines: [CTLine]
    let widths: [Double]
    let lineH: Double
    let drop: Double
    var width: Double { widths.max() ?? 0 }
    var height: Double { lineH * Double(lines.count) }

    init(_ text: String, font id: String, size: Double, bold: Bool, tracking: Double = 0, lineHeight: Double = 1) {
        let font = BoardFont.font(id, size: size, bold: bold)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font, .kern: tracking,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]
        lines = text.components(separatedBy: "\n").map {
            CTLineCreateWithAttributedString(NSAttributedString(string: $0, attributes: attrs))
        }
        widths = lines.map { CTLineGetTypographicBounds($0, nil, nil, nil) }
        lineH = size * lineHeight
        drop = lineH / 2 + (font.ascender + font.descender) / 2
    }

    enum Align { case left, centre, right }

    /// `at` is the top left of the block, or the top of the edge it hangs from.
    func draw(_ ctx: CGContext, at: Pt, color: UIColor, align: Align = .left, halo: (width: Double, color: UIColor)? = nil) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        func lay() {
            for (i, line) in lines.enumerated() {
                let dx = align == .left ? 0 : align == .centre ? -widths[i] / 2 : -widths[i]
                ctx.textPosition = CGPoint(x: at.x + dx, y: at.y + Double(i) * lineH + drop)
                CTLineDraw(line, ctx)
            }
        }
        if let halo, halo.width > 0 {
            ctx.setTextDrawingMode(.stroke)
            ctx.setLineWidth(halo.width)
            ctx.setLineJoin(.round)
            ctx.setStrokeColor(halo.color.cgColor)
            lay()
        }
        ctx.setTextDrawingMode(.fill)
        ctx.setFillColor(color.cgColor)
        lay()
    }
}
