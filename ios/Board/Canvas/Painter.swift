import UIKit

/// Draws a board. The canvas, thumbnails, playback and exports all use this,
/// so a board looks the same everywhere.
struct Painter {
    let ctx: CGContext
    let scene: BoardScene
    /// Points per board unit. Shadows ignore the context's transform, so they need it.
    let scale: Double
    var alpha: [String: Double] = [:]

    private let style: Pitch
    private let look: Look
    private let k: Double
    private let dark: Bool
    private let font: String
    private let tracking: Double

    init(_ ctx: CGContext, _ scene: BoardScene, scale: Double, alpha: [String: Double] = [:]) {
        self.ctx = ctx
        self.scene = scene
        self.scale = scale
        self.alpha = alpha
        style = scene.style
        look = scene.look
        k = style.k
        dark = scene.isDark
        font = look.str("font")
        tracking = look.num("tracking")
    }

    func all() {
        background()
        objects()
        overlay()
    }

    // MARK: ground

    func background(shadow: Bool = false) {
        let rect = scene.bounds
        ctx.saveGState()
        if shadow { ctx.setShadow(offset: .zero, blur: 14 * scale, color: UIColor(white: 0, alpha: 0.16).cgColor) }
        ctx.setFillColor(UIColor(hex: scene.shownPaper.hex).cgColor)
        ctx.fill(rect)
        ctx.restoreGState()
        if let image = Art.background(style, scene.shownPaper) {
            draw(image, rect)
        } else if style.missing {
            Lettering("This background is not saved on this device.\nPick another one in Settings, Pitch.",
                      font: "default", size: 20, bold: false, lineHeight: 1.4)
                .draw(ctx, at: Pt(x: boardW / 2, y: scene.h / 2 - 24), color: UIColor(hex: "#9ca3af"), align: .centre)
        }
    }

    private func draw(_ image: UIImage, _ rect: CGRect) {
        ctx.interpolationQuality = .high
        UIGraphicsPushContext(ctx)
        image.draw(in: rect)
        UIGraphicsPopContext()
    }

    // MARK: team names and scoreboard

    func overlay() {
        let m = scene.match
        let ink = dark ? UIColor.white : .black
        if m.showTeams {
            let size = (24 * max(1, scene.h / boardW)).rounded()
            let pad = (18 * size / 24).rounded()
            let color = UIColor(hex: scene.shownPaper == .steel ? "#9aa1a8" : dark ? "#62656d" : "#b0b4ba")
            let up = style.orientation == .verticalFull
            func code(_ name: String, away: Bool) {
                guard !name.isEmpty else { return }
                let text = Lettering(name.uppercased(), font: "default", size: size, bold: true)
                let y = away && up ? pad : scene.h - pad - text.height - (away ? style.awayCodeLift : 0)
                let right = away || up
                text.draw(ctx, at: Pt(x: right ? boardW - pad : pad, y: y), color: color, align: right ? .right : .left)
            }
            code(m.home, away: false)
            code(m.away, away: true)
        }
        guard m.showScoreboard else { return }
        if style.live { return liveScoreboard() }
        guard let sb = style.scoreboard else { return }
        func line(_ text: String, _ y: Double, bold: Bool = false) {
            Lettering(text, font: "default", size: 11, bold: bold)
                .draw(ctx, at: Pt(x: sb.x, y: y), color: ink, align: .centre)
        }
        if sb.logo {
            line("tacticsjournal.com", sb.y - 17, bold: true)
            if let logo = Art.image("tj-logo") {
                let h = 34 * logo.size.height / logo.size.width
                draw(logo, CGRect(x: sb.x - 17, y: sb.y - 24 - h, width: 34, height: h))
            }
        }
        let score = "\(m.home.isEmpty ? "Home" : m.home) \(m.homeScore)-\(m.awayScore) \(m.away.isEmpty ? "Away" : m.away)"
        for (i, text) in [m.date, score, m.clock].filter({ !$0.isEmpty }).enumerated() {
            line(text, sb.y + Double(i) * 13)
        }
    }

    private func liveScoreboard() {
        let m = scene.match
        let w = 200.0, h = w * Art.liveScoreboardAspect
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: boardW - w, y: scene.h - h)
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        func line(_ text: String, _ x: Double, _ y: Double, _ size: Double, bold: Bool, _ align: Lettering.Align) {
            Lettering(text, font: "helvetica", size: size, bold: bold)
                .draw(ctx, at: Pt(x: w * x, y: h * y), color: .black, align: align)
        }
        line(m.clock, 0.64, 0.151, 12, bold: true, .right)
        let score = [m.home, "\(m.homeScore)-\(m.awayScore)", m.away].filter { !$0.isEmpty }.joined(separator: " ")
        line(score, 0.64, 0.456, 8, bold: false, .right)
        line(m.date, 0.64, 0.654, 8, bold: false, .right)
        if let logo = Art.image("tj-logo") {
            let lw = w * 0.1225
            draw(logo, CGRect(x: w * 0.831 - lw / 2, y: h * 0.154, width: lw, height: lw * logo.size.height / logo.size.width))
        }
        line("tacticsjournal.com", 0.831, 0.687, 6.5, bold: true, .centre)
    }

    // MARK: objects

    func objects() {
        for obj in scene.objects {
            let a = alpha[obj.id] ?? 1
            if a <= 0 { continue }
            ctx.saveGState()
            if a < 1 {
                ctx.setAlpha(a)
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                object(obj)
                ctx.endTransparencyLayer()
            } else { object(obj) }
            ctx.restoreGState()
        }
    }

    func object(_ o: Obj) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        switch o.type {
        case .player: player(o)
        case .ball: picture(Art.image("ball"), o, 1)
        case .cone: picture(Art.image("cone"), o, Art.coneAspect)
        case .goal: picture(Art.image(o.bigGoal ? "goal-full" : "goal-small"), o,
                            o.bigGoal ? Art.bigGoalAspect : Art.smallGoalAspect)
        case .image: break // a picture saved in someone's browser, which isn't on this device
        case .marker: marker(o)
        case .arrow: arrow(o)
        case .box: box(o)
        case .text: text(o)
        }
    }

    private func place(_ o: Obj, flip: Bool = true) {
        ctx.translateBy(x: o.p.x, y: o.p.y)
        ctx.rotate(by: o.rotation.radians)
        if flip { ctx.scaleBy(x: o.flipX ? -1 : 1, y: o.flipY ? -1 : 1) }
    }

    private func picture(_ image: UIImage?, _ o: Obj, _ aspect: Double) {
        guard let image else { return }
        place(o)
        let w = o.size * k, h = w * aspect
        draw(image, CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
    }

    private func poly(_ pts: [Pt]) {
        ctx.beginPath()
        ctx.addLines(between: pts)
        ctx.closePath()
    }

    private func player(_ o: Obj) {
        let r = o.r * k
        place(o, flip: false)
        if let arms = o.arms {
            ctx.setFillColor(UIColor(hex: "#0b0b0e").cgColor)
            for side in [-1.0, 1.0] { poly(armPoints(arms, side, r)); ctx.fillPath() }
        }
        let kit = UIColor(hex: o.color).cgColor
        if let facing = o.facing {
            ctx.setFillColor(kit)
            poly(headPoints(facing, r))
            if headNeedsLine(o.color, dark) {
                ctx.setStrokeColor(UIColor(hex: paperInk(dark)).cgColor)
                ctx.setLineWidth(max(0.75, r * 0.12))
                ctx.setLineJoin(.round)
                ctx.drawPath(using: .fillStroke)
            } else { ctx.fillPath() }
        }
        let token = CGRect(x: -r, y: -r, width: r * 2, height: r * 2)
        let shade = look.num("player.shadow")
        ctx.saveGState()
        if shade > 0 {
            let angle = look.num("player.shadowAngle").radians, away = r * 0.22 * shade * scale
            ctx.setShadow(offset: CGSize(width: cos(angle) * away, height: sin(angle) * away),
                          blur: r * 0.35 * shade * scale,
                          color: UIColor(hex: look.str("player.shadowColor"), alpha: 0.3).cgColor)
        }
        ctx.setFillColor(kit)
        ctx.fillEllipse(in: token)
        ctx.restoreGState()
        let outline = look.num("player.outline")
        if outline > 0 {
            ctx.setStrokeColor(UIColor(hex: look.str("player.outlineColor")).cgColor)
            ctx.setLineWidth(max(1.25, r * outline))
            ctx.strokeEllipse(in: token)
        }
        if !o.label.isEmpty, o.showLabel {
            let text = Lettering(o.label, font: font, size: r * 1.05, bold: true, tracking: tracking)
            text.draw(ctx, at: Pt(x: 0, y: -text.height / 2 + 0.5),
                      color: UIColor(hex: inkOn(look.str("player.numberColor"), o.color)), align: .centre)
        }
        if !o.name.isEmpty {
            let size = o.nameSize * k, gap = 5 * k
            let color = look.nameColor(dark: dark)
            Lettering(o.shownName, font: font, size: size,
                      bold: look.str("player.nameWeight") != "normal", tracking: tracking)
                .draw(ctx, at: Pt(x: 0, y: o.resolvedNamePos == .top ? -(r + gap + size) : r + gap),
                      color: UIColor(hex: color), align: .centre,
                      halo: (look.num("player.nameHalo") * k, UIColor(hex: inkOn(look.str("player.nameHaloColor"), color))))
        }
    }

    private func marker(_ o: Obj) {
        let w = o.w * k, h = w * Art.markerAspect
        let e = Art.markerEllipse
        place(o, flip: false)
        ctx.saveGState()
        ctx.scaleBy(x: o.flipX ? -1 : 1, y: o.flipY ? -1 : 1)
        if let image = Art.marker { draw(image, CGRect(x: -w * e.cx, y: -h * e.cy, width: w, height: h)) }
        ctx.restoreGState()
        guard !o.name.isEmpty else { return }
        let size = 15 * k, gap = 7 * k, ry = h * e.ry
        Lettering(playerDisplayName(o.name, .last), font: font, size: size, bold: true, tracking: tracking)
            .draw(ctx, at: Pt(x: 0, y: o.namePos == .top ? -(ry + gap + size) : ry + gap),
                  color: UIColor(hex: look.str("marker.nameColor")), align: .centre,
                  halo: (look.num("marker.nameHalo") * k * 0.6, UIColor(hex: look.str("marker.nameHaloColor"))))
    }

    private func arrow(_ o: Obj) {
        let g = ArrowShape(o, k: k, live: style.live, headScale: look.num("arrow.head"))
        let shadow = o.shadow ?? look.num("arrow.shadow")
        if shadow > 0 {
            ctx.setShadow(offset: CGSize(width: 0, height: shadow * 1.2 * k * scale), blur: shadow * 3 * k * scale,
                          color: UIColor(white: 0, alpha: 0.45).cgColor)
        }
        // one layer, so a see-through arrow isn't darker where its head meets its line
        let opacity = look.num("arrow.opacity")
        let layer = opacity < 1 || shadow > 0
        if layer { ctx.setAlpha(opacity); ctx.beginTransparencyLayer(auxiliaryInfo: nil) }
        ctx.setStrokeColor(UIColor(hex: o.color).cgColor)
        ctx.setFillColor(UIColor(hex: o.color).cgColor)
        ctx.setLineWidth(g.shaft)
        ctx.setLineCap(g.round ? .round : .butt)
        if !g.dash.isEmpty { ctx.setLineDash(phase: 0, lengths: g.dash.map { CGFloat($0) }) }
        ctx.addPath(g.line)
        ctx.strokePath()
        if let head = g.head { ctx.addPath(head); ctx.fillPath() }
        if layer { ctx.endTransparencyLayer() }
    }

    private func box(_ o: Obj) {
        let outline = o.shape == .outline
        let width = o.border ?? look.num("zone.border")
        let dashed = o.borderDashed ?? (look.str("zone.borderStyle") == "dashed")
        let edge = look.str("zone.borderColor")
        let corners = o.corners ?? []
        let path: CGPath
        if corners.count >= 3 {
            path = corners.cgPath(closed: true)
        } else {
            place(o)
            let w = o.w * k, h = o.h * k
            if o.shape == .triangle {
                let p = CGMutablePath()
                p.addLines(between: [Pt(x: 0, y: -h / 2), Pt(x: w / 2, y: h / 2), Pt(x: -w / 2, y: h / 2)])
                p.closeSubpath()
                path = p
            } else {
                path = CGPath(ellipseIn: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), transform: nil)
            }
        }
        if outline {
            ctx.setStrokeColor(UIColor(hex: o.color).cgColor)
            ctx.setLineWidth(4 * k)
            ctx.addPath(path)
            ctx.strokePath()
        } else {
            ctx.setFillColor(UIColor(hex: o.color, alpha: o.opacity).cgColor)
            ctx.addPath(path)
            ctx.fillPath()
            if width > 0 {
                ctx.setStrokeColor(UIColor(hex: edge == "auto" ? o.color : edge,
                                           alpha: corners.count >= 3 ? 1 : o.opacity).cgColor)
                ctx.setLineWidth(width * k)
                if dashed { ctx.setLineDash(phase: 0, lengths: [9 * k, 7 * k]) }
                ctx.addPath(path)
                ctx.strokePath()
            }
        }
        guard outline, corners.count >= 3, !o.label.isEmpty else { return }
        let own = look.str("zone.labelColor")
        let text = Lettering(o.label, font: font, size: 18 * k, bold: true, tracking: tracking)
        let b = corners.bounds(closed: true), gap = 8 * k
        let at: Pt = switch o.labelPos {
        case .top: Pt(x: b.midX - text.width / 2, y: b.minY - text.height - gap)
        case .bottom: Pt(x: b.midX - text.width / 2, y: b.maxY + gap)
        case .left: Pt(x: b.minX - text.width - gap, y: b.midY - text.height / 2)
        case .right: Pt(x: b.maxX + gap, y: b.midY - text.height / 2)
        }
        text.draw(ctx, at: at, color: UIColor(hex: own == "auto" ? o.color : own))
    }

    private func text(_ o: Obj) {
        place(o)
        lettering(o).draw(ctx, at: .zero, color: UIColor(hex: o.color),
                          halo: ((o.halo ?? look.num("text.halo")) * k,
                                 UIColor(hex: inkOn(look.str("text.haloColor"), o.color))))
    }

    private func lettering(_ o: Obj) -> Lettering {
        Lettering(o.text, font: font, size: o.size * k, bold: o.bold, tracking: tracking)
    }
}

extension BoardScene {
    func textSize(_ o: Obj) -> CGSize {
        let t = Lettering(o.text, font: look.str("font"), size: o.size * style.k, bold: o.bold, tracking: look.num("tracking"))
        return CGSize(width: t.width, height: t.height)
    }
}

/// An arrow's line and head as paths.
struct ArrowShape {
    var line: CGPath
    var head: CGPath?
    var shaft: Double
    var dash: [Double] = []
    var round = false

    static func shaftWidth(_ o: Obj, live: Bool) -> Double {
        guard o.dash == .dotted, !o.measure else { return o.width }
        return live ? o.width * 1.3 : max(o.width * 1.8, 7)
    }

    init(_ o: Obj, k: Double, live: Bool, headScale: Double) {
        let width = Self.shaftWidth(o, live: live)
        shaft = width * k
        round = o.measure || o.dash == .dotted
        if !o.measure {
            switch o.dash {
            case .solid: break
            case .dashed: dash = [o.width * 2.4, o.width * 2]
            case .dotted: dash = [0.001, width * 2.1]
            }
        }
        func unit(_ v: Pt) -> Pt { v * (1 / (v.length == 0 ? 1 : v.length)) }
        let path = CGMutablePath()
        if o.measure {
            let t = unit(o.b - o.a), tick = Pt(x: -t.y, y: t.x) * (22 * k)
            path.move(to: o.a); path.addLine(to: o.b)
            for p in [o.a, o.b] { path.move(to: p - tick); path.addLine(to: p + tick) }
            line = path
            return
        }
        var size = 0.0
        if o.head {
            size = o.width / (live ? 3 : 4.5) * 14 * k * headScale
            if live, o.dash == .dotted { size *= 0.5 }
        }
        let t: Pt
        if let nodes = o.points, nodes.count >= 2 {
            t = nodes.segments(closed: false).last?.endTangent ?? Pt(x: 1, y: 0)
            line = nodes.cgPath(closed: false, shorten: size * 0.8)
        } else {
            let c = o.m * 2 - (o.a + o.b) * 0.5
            t = unit(o.curved ? o.b - c : o.b - o.a)
            let end = o.b - t * (size * 0.8)
            path.move(to: o.a)
            if o.curved { path.addQuadCurve(to: end, control: c) } else { path.addLine(to: end) }
            line = path
        }
        guard size > 0 else { return }
        let tip = o.points.flatMap { $0.count >= 2 ? $0.last?.p : nil } ?? o.b
        let side = Pt(x: -t.y, y: t.x) * (size * 0.62), base = tip - t * size
        let h = CGMutablePath()
        h.move(to: tip)
        h.addLine(to: base + side)
        h.addQuadCurve(to: base - side, control: base + t * (size * 0.3))
        h.closeSubpath()
        head = h
    }
}
