import SwiftUI

extension Color {
    init(hex: String) { self.init(uiColor: UIColor(hex: hex)) }
    private static func pair(_ light: String, _ dark: String) -> Color {
        Color(uiColor: UIColor { UIColor(hex: $0.userInterfaceStyle == .dark ? dark : light) })
    }
    static let page = pair("#ffffff", "#000000")
    static let settingsPage = pair("#f5f5f7", "#000000")
    static let panel = pair("#f5f5f7", "#1c1c1e")
    static let rule = pair("#d2d2d7", "#38383a")
    static let ink = pair("#1d1d1f", "#f5f5f7")
    static let soft = pair("#6e6e73", "#98989d")
    static let action = pair("#0071e3", "#0a84ff")
    static let pill = pair("#c7c7cc", "#48484a")
    static let track = pair("#e8e8ed", "#2c2c2e")
    static let card = pair("#ffffff", "#1c1c1e")
    static let lit = pair("#ffffff", "#2a2a2c")
    static let barIcon = pair("#333333", "#f5f5f7")
}

extension Animation {
    static let drawer = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.3)
    static let push = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.22)
}

/// A button that only dims and settles when it is pressed.
struct Press: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var off = 0.32
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(enabled ? (configuration.isPressed ? 0.6 : 1) : off)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
            .hoverEffect(.highlight)
    }
}
extension ButtonStyle where Self == Press { static var press: Press { Press() } }

extension View {
    func text(_ size: Double, _ weight: Font.Weight = .regular, _ color: Color = .ink) -> some View {
        font(.system(size: size, weight: weight)).foregroundStyle(color)
    }
    func topRule(_ color: Color = .rule) -> some View {
        overlay(alignment: .top) { Rectangle().fill(color).frame(height: 1).allowsHitTesting(false) }
    }
}

/// The dot that stands for a colour: the colour inside a dark ring.
struct ColorDot: View {
    var hex: String
    var size = 16.0
    var ring = 2.0
    var body: some View {
        Circle().fill(Color(hex: hex))
            .overlay { Circle().strokeBorder(Color(hex: "#111111"), lineWidth: ring) }
            .overlay { Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5) }
            .frame(width: size, height: size)
    }
}

/// A player in the shapes panel.
struct Token: View {
    var hex: String
    var body: some View {
        Circle().fill(Color(hex: hex))
            .overlay { Circle().stroke(Color(hex: "#0b0b0e"), lineWidth: 3.2) }
            .frame(width: 17, height: 17)
            .frame(width: 28, height: 28)
            .shadow(color: .black.opacity(0.3), radius: 1.7, x: 1, y: 1.5)
    }
}

/// The website's segmented control: a pill in a well.
struct Segments<T: Hashable>: View {
    var options: [(T, String)]
    var value: T
    var height = 30.0
    var pick: (T) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { id, label in
                let on = id == value
                Button { pick(id) } label: {
                    Text(label).text(13, on ? .semibold : .regular, on ? .ink : .soft)
                        .lineLimit(1).fixedSize()
                        .padding(.horizontal, 11)
                        .frame(height: height - 4)
                        .background {
                            if on {
                                Capsule().fill(Color.lit).shadow(color: .black.opacity(0.14), radius: 1, y: 1)
                            }
                        }
                }
                .buttonStyle(.press)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Color.track, in: Capsule())
    }
}

/// − value +
struct Stepped: View {
    var label: String
    var value: String
    var change: (Double) -> Void
    var body: some View {
        HStack(spacing: 0) {
            step("ui.minus", "Smaller", -1)
            Text(value).text(14, .semibold).monospacedDigit().frame(width: 34)
                .accessibilityLabel("\(label) \(value)")
            step("ui.plus", "Larger", 1)
        }
        .frame(height: 30)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.rule) }
    }
    private func step(_ icon: String, _ word: String, _ by: Double) -> some View {
        Button { change(by) } label: { Icon(name: icon, size: 16, line: 1.8).frame(width: 37, height: 30) }
            .buttonStyle(.press).buttonRepeatBehavior(.enabled)
            .accessibilityLabel("\(word) \(label.lowercased())")
    }
}

/// A thin track with a round thumb. Each drag is one undo step.
struct Rail: View {
    var label: String
    var range: ClosedRange<Double>
    var step: Double
    var value: Double
    var began: () -> Void = {}
    var ended: () -> Void = {}
    var set: (Double) -> Void
    @State private var dragging = false

    private var part: Double {
        ((value - range.lowerBound) / (range.upperBound - range.lowerBound)).clamped(0, 1)
    }
    private func put(_ raw: Double) {
        let v = ((raw - range.lowerBound) / step).rounded() * step + range.lowerBound
        set(((v * 1000).rounded() / 1000).clamped(range.lowerBound, range.upperBound))
    }

    var body: some View {
        GeometryReader { geo in
            let room = max(1, geo.size.width - 22)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.pill).frame(height: 3)
                Capsule().fill(Color.action).frame(width: part * room + 11, height: 3)
                Circle().fill(.white).shadow(color: .black.opacity(0.28), radius: 2, y: 1)
                    .frame(width: 22, height: 22).offset(x: part * room)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    if !dragging { dragging = true; began() }
                    put(range.lowerBound + ((g.location.x - 11) / room).clamped(0, 1) * (range.upperBound - range.lowerBound))
                }
                .onEnded { _ in dragging = false; ended() })
        }
        .frame(height: 30)
        // a drag taken away by the system never ends, so its step is closed here
        .onDisappear { if dragging { dragging = false; ended() } }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(value.formatted())")
        .accessibilityAdjustableAction { put(value + ($0 == .increment ? step : -step)) }
    }
}

/// A white card of rows.
struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).text(13, .regular, .soft).padding(.leading, 6) }
            VStack(spacing: 0) { content }
                .background(Color.card)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.rule) }
        }
    }
}

struct Row<Trailing: View>: View {
    var icon: String?
    var dot: String?
    var title: String
    var note: String?
    var color: Color = .ink
    var weight: Font.Weight = .regular
    var height = 46.0
    var first = false
    var action: (() -> Void)?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        if let action { Button(action: action) { line }.buttonStyle(.press) } else { line }
    }
    private var line: some View {
        HStack(spacing: 12) {
            if let icon { Icon(name: icon, size: 20, line: 1.6).foregroundStyle(Color.soft) }
            if let dot { ColorDot(hex: dot, size: 20, ring: 3) }
            if !title.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).text(15, weight, color)
                    if let note { Text(note).text(12.5, .regular, .soft).fixedSize(horizontal: false, vertical: true) }
                }
            }
            if !title.isEmpty { Spacer(minLength: 8) }
            trailing
        }
        .padding(.horizontal, 14)
        .padding(.vertical, note == nil ? 0 : 9)
        .frame(minHeight: height)
        .overlay(alignment: .top) { if !first { Rectangle().fill(Color.rule).frame(height: 1) } }
        .contentShape(Rectangle())
    }
}

extension Row where Trailing == RowValue {
    /// A row that goes somewhere, with what it is set to now.
    init(icon: String? = nil, dot: String? = nil, _ title: String, value: String = "", note: String? = nil,
         height: Double = 46, first: Bool = false, action: @escaping () -> Void) {
        self.init(icon: icon, dot: dot, title: title, note: note, height: height, first: first, action: action) {
            RowValue(value: value)
        }
    }
}
struct RowValue: View {
    var value: String
    var body: some View {
        Text(value).text(14, .regular, .soft).lineLimit(1)
        Icon(name: "chevron-right", size: 16).foregroundStyle(Color.soft)
    }
}

/// The heading of a full screen: a way back, what it is, and Done.
struct ScreenBar: View {
    var title: String
    var back: (label: String, run: () -> Void)?
    var done: (() -> Void)?
    var body: some View {
        ZStack {
            Text(title).text(16, .semibold).lineLimit(1).padding(.horizontal, 90)
                .accessibilityAddTraits(.isHeader)
            HStack {
                if let back {
                    Button(action: back.run) {
                        HStack(spacing: 4) { Icon(name: "chevron-left", size: 18); Text(back.label) }
                            .text(15, .regular, .soft).frame(height: 44)
                    }.buttonStyle(.press).accessibilityIdentifier("screen-back")
                }
                Spacer()
                if let done {
                    Button("Done", action: done).buttonStyle(.press).text(15, .regular, .soft).frame(height: 44)
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.rule).frame(height: 1) }
    }
}

/// A text field that keeps what is typed until it is finished, so typing a
/// name is one undo step.
struct Field: View {
    var placeholder: String
    var value: String
    var limit: Int
    var commit: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(placeholder, text: $text)
            .focused($focused)
            .submitLabel(.done)
            .autocorrectionDisabled()
            .onAppear { text = value }
            .onChange(of: value) { _, now in if !focused { text = now } }
            .onChange(of: text) { _, now in if now.count > limit { text = String(now.prefix(limit)) } }
            .onChange(of: focused) { _, now in if !now { finish() } }
            .onSubmit(finish)
            .onDisappear { if focused { finish() } }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
                if focused { finish() }
            }
    }
    private func finish() { if text.trimmed != value { commit(text.trimmed) } }
}

/// A picture of a board, drawn once for each change.
struct Thumb: View {
    var board: Board
    var scene: BoardScene?
    var aspect = 4096.0 / 3165
    @State private var image: UIImage?

    private var drawn: BoardScene { scene ?? board.scene }

    var body: some View {
        Color(hex: drawn.shownPaper.hex)
            .aspectRatio(aspect, contentMode: .fit)
            .overlay { if let image { Image(uiImage: image).resizable() } }
            .task(id: Key(scene: drawn, view: board.view)) {
                // wait out a drag rather than drawing every step of it
                if image != nil { try? await Task.sleep(for: .milliseconds(250)) }
                guard !Task.isCancelled else { return }
                image = Render.image(drawn, view: coverView(Board.fit(board.view, drawn), aspect: 1 / aspect), width: 360)
            }
            .accessibilityHidden(true)
    }
    private struct Key: Equatable { var scene: BoardScene; var view: CGRect }
}

enum Render {
    /// A board, or part of one, as a picture.
    static func image(_ scene: BoardScene, view: CGRect? = nil, width: Double) -> UIImage {
        let view = view ?? scene.bounds
        let scale = width / view.width
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: width.rounded(), height: (view.height * scale).rounded())
        return UIGraphicsImageRenderer(size: size, format: format).image { r in
            let ctx = r.cgContext
            ctx.setFillColor(UIColor(hex: scene.shownPaper.hex).cgColor)
            ctx.fill(CGRect(origin: .zero, size: size))
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -view.minX, y: -view.minY)
            Painter(ctx, scene, scale: scale).all()
        }
    }
}
