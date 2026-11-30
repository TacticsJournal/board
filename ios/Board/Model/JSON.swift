import CoreGraphics
import Foundation

/// A JSON value. Documents are kept as these wherever the app does not own the
/// field, so something a newer website wrote survives a trip through the app.
enum JSON: Equatable, Sendable {
    case null
    case bool(Bool)
    case num(Double)
    case str(String)
    case arr([JSON])
    case obj([String: JSON])

    init(_ any: Any?) {
        switch any {
        case let s as String: self = .str(s)
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() { self = .bool(n.boolValue) }
            else { self = .num(n.doubleValue) }
        case let a as [Any]: self = .arr(a.map { JSON($0) })
        case let d as [String: Any]: self = .obj(d.mapValues { JSON($0) })
        default: self = .null
        }
    }

    static func parse(_ data: Data) throws -> JSON {
        JSON(try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]))
    }

    var any: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let b): return b
        case .num(let n): return n.isFinite ? n : 0
        case .str(let s): return s
        case .arr(let a): return a.map(\.any)
        case .obj(let o): return o.mapValues(\.any)
        }
    }

    func data(pretty: Bool = false) throws -> Data {
        var options: JSONSerialization.WritingOptions = [.sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes]
        if pretty { options.insert(.prettyPrinted) }
        return try JSONSerialization.data(withJSONObject: any, options: options)
    }

    subscript(_ key: String) -> JSON? {
        if case .obj(let o) = self { return o[key] }
        return nil
    }

    var string: String? { if case .str(let s) = self { return s }; return nil }
    var number: Double? { if case .num(let n) = self, n.isFinite { return n }; return nil }
    var isTrue: Bool { self == .bool(true) }
    var isFalse: Bool { self == .bool(false) }
    var array: [JSON]? { if case .arr(let a) = self { return a }; return nil }
    var object: [String: JSON]? { if case .obj(let o) = self { return o }; return nil }
}

typealias JSONObject = [String: JSON]

extension Double {
    func clamped(_ lo: Double, _ hi: Double) -> Double { Swift.min(hi, Swift.max(lo, self)) }
    /// An angle brought inside one turn.
    var turn360: Double { (truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) }
    var radians: Double { self * .pi / 180 }
}

func finite(_ v: JSON?, _ fallback: Double, _ lo: Double = -10000, _ hi: Double = 10000) -> Double {
    v?.number.map { $0.clamped(lo, hi) } ?? fallback
}

/// Text with control characters taken out, cut at `max` UTF-16 units as the website counts them.
func bounded(_ v: JSON?, _ max: Int) -> String {
    guard let s = v?.string else { return "" }
    return boundedText(s, max)
}

func boundedText(_ s: String, _ max: Int) -> String {
    let clean = String(String.UnicodeScalarView(s.unicodeScalars.filter { $0.value > 0x1f && $0.value != 0x7f }))
    guard clean.utf16.count > max else { return clean }
    var out = ""
    var used = 0
    for ch in clean {
        used += ch.utf16.count
        if used > max { break }
        out.append(ch)
    }
    return out
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

func normalizeHex(_ v: String?) -> String? {
    guard var s = v?.trimmed.lowercased() else { return nil }
    if s.hasPrefix("#") { s.removeFirst() }
    let hex = s.allSatisfy { $0.isASCII && $0.isHexDigit }
    return hex && s.count == 6 ? "#" + s : nil
}

private let idAlphabet = Array("0123456789abcdefghijklmnopqrstuvwxyz")
func uid(_ prefix: String = "o") -> String {
    let now = String(Int(Date().timeIntervalSince1970 * 1000), radix: 36)
    return prefix + now + String((0..<6).map { _ in idAlphabet.randomElement()! })
}

func safeId(_ v: JSON?) -> String {
    let id = bounded(v, 100).trimmed
    let ok = !id.isEmpty && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
    return ok ? id : uid()
}

extension CGFloat {
    func clamped(_ lo: CGFloat, _ hi: CGFloat) -> CGFloat { Swift.min(hi, Swift.max(lo, self)) }
}
