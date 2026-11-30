import Foundation

/// Writes a looping GIF to a file one frame at a time, so a long project never
/// holds every frame in memory. Each frame gets a palette of its own, which
/// keeps both drawn pitches and photos looking right.
final class GifWriter {
    private let file: FileHandle
    private let width: Int, height: Int
    private var out: [UInt8] = []

    init(_ url: URL, width: Int, height: Int) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        file = try FileHandle(forWritingTo: url)
        self.width = width
        self.height = height
        out += Array("GIF89a".utf8)
        short(width); short(height)
        out += [0x70, 0, 0]
        out += [0x21, 0xff, 11] + Array("NETSCAPE2.0".utf8) + [3, 1, 0, 0, 0]
    }

    private func short(_ v: Int) { out += [UInt8(v & 255), UInt8(v >> 8 & 255)] }

    /// `rgba` is four bytes to a pixel, with no gaps between rows.
    func add(_ rgba: UnsafeBufferPointer<UInt8>, hundredths: Int) throws {
        out += [0x21, 0xf9, 4, 0x04]
        short(max(2, hundredths))
        out += [0, 0, 0x2c, 0, 0, 0, 0]
        short(width); short(height)
        out.append(0x87)
        let (palette, pixels) = Self.quantize(rgba, width * height)
        out += palette
        compress(pixels)
        try file.write(contentsOf: Data(out))
        out.removeAll(keepingCapacity: true)
    }

    func finish() throws {
        try file.write(contentsOf: Data(out + [0x3b]))
        try file.close()
    }

    // MARK: colours

    private struct Colour { var key: Int, rgb: (Double, Double, Double), count: Double }
    private struct Box {
        var colours: [Colour]
        var channel = 0, population = 0.0, score = 0.0
        init(_ colours: [Colour]) {
            self.colours = colours
            var lo = (255.0, 255.0, 255.0), hi = (0.0, 0.0, 0.0)
            for c in colours {
                lo = (min(lo.0, c.rgb.0), min(lo.1, c.rgb.1), min(lo.2, c.rgb.2))
                hi = (max(hi.0, c.rgb.0), max(hi.1, c.rgb.1), max(hi.2, c.rgb.2))
                population += c.count
            }
            let r = hi.0 - lo.0, g = hi.1 - lo.1, b = hi.2 - lo.2
            channel = g >= r && g >= b ? 1 : r >= b ? 0 : 2
            score = max(r, g, b) * log2(population + 1)
        }
        func split() -> (Box, Box) {
            let sorted = colours.sorted {
                switch channel {
                case 0: $0.rgb.0 < $1.rgb.0
                case 1: $0.rgb.1 < $1.rgb.1
                default: $0.rgb.2 < $1.rgb.2
                }
            }
            var seen = 0.0, cut = 1
            while cut < sorted.count {
                seen += sorted[cut - 1].count
                if seen >= population / 2 { break }
                cut += 1
            }
            cut = min(max(cut, 1), sorted.count - 1)
            return (Box(Array(sorted[..<cut])), Box(Array(sorted[cut...])))
        }
    }

    static func quantize(_ data: UnsafeBufferPointer<UInt8>, _ pixels: Int) -> (palette: [UInt8], pixels: [UInt8]) {
        let bins = 1 << 15
        var counts = [Int](repeating: 0, count: bins), r = counts, g = counts, b = counts
        func key(_ p: Int) -> Int { Int(data[p] >> 3) << 10 | Int(data[p + 1] >> 3) << 5 | Int(data[p + 2] >> 3) }
        for i in 0..<pixels {
            let p = i * 4, k = key(p)
            counts[k] += 1
            r[k] += Int(data[p]); g[k] += Int(data[p + 1]); b[k] += Int(data[p + 2])
        }
        let colours = (0..<bins).compactMap { k -> Colour? in
            guard counts[k] > 0 else { return nil }
            let n = Double(counts[k])
            return Colour(key: k, rgb: (Double(r[k]) / n, Double(g[k]) / n, Double(b[k]) / n), count: n)
        }
        var boxes = [Box(colours)]
        while boxes.count < 256 {
            guard let at = boxes.indices.filter({ boxes[$0].colours.count > 1 }).max(by: { boxes[$0].score < boxes[$1].score }) else { break }
            let (one, two) = boxes[at].split()
            boxes[at] = one
            boxes.append(two)
        }
        var palette = [UInt8](repeating: 0, count: 768)
        for (i, box) in boxes.enumerated() where box.population > 0 {
            var sum = (0.0, 0.0, 0.0)
            for c in box.colours {
                sum = (sum.0 + c.rgb.0 * c.count, sum.1 + c.rgb.1 * c.count, sum.2 + c.rgb.2 * c.count)
            }
            palette[i * 3] = UInt8((sum.0 / box.population).rounded())
            palette[i * 3 + 1] = UInt8((sum.1 / box.population).rounded())
            palette[i * 3 + 2] = UInt8((sum.2 / box.population).rounded())
        }
        var lookup = [UInt8](repeating: 0, count: bins)
        for c in colours {
            var best = 0, distance = Double.infinity
            for i in boxes.indices {
                let dr = c.rgb.0 - Double(palette[i * 3]), dg = c.rgb.1 - Double(palette[i * 3 + 1])
                let db = c.rgb.2 - Double(palette[i * 3 + 2])
                let d = dr * dr + dg * dg + db * db
                if d < distance { distance = d; best = i }
            }
            lookup[c.key] = UInt8(best)
        }
        return (palette, (0..<pixels).map { lookup[key($0 * 4)] })
    }

    // MARK: GIF's own compression

    /// Codes seen since the last reset. Each entry holds the reset it belongs
    /// to, so starting again doesn't mean clearing a million of them.
    private var table = [Int32](repeating: 0, count: 4096 * 256)
    private var round: Int32 = 0

    private func compress(_ pixels: [UInt8]) {
        let clear = 256, end = 257
        var size = 9, next = 258, bits = 0, held = 0
        var block: [UInt8] = []
        out.append(8)
        func flush() {
            guard !block.isEmpty else { return }
            out.append(UInt8(block.count))
            out += block
            block.removeAll(keepingCapacity: true)
        }
        func emit(_ code: Int) {
            bits |= code << held
            held += size
            while held >= 8 {
                block.append(UInt8(bits & 255))
                if block.count == 255 { flush() }
                bits >>= 8
                held -= 8
            }
        }
        func reset() {
            if round >= 500_000 { // the reset number shares 31 bits with a 12-bit code
                for i in table.indices { table[i] = 0 }
                round = 0
            }
            round += 1
            size = 9
            next = 258
        }
        emit(clear)
        reset()
        var prefix = Int(pixels[0])
        for pixel in pixels.dropFirst() {
            let k = prefix << 8 | Int(pixel), found = table[k]
            if found >> 12 == round { prefix = Int(found & 4095); continue }
            emit(prefix)
            // the code after the last one resets the table, so it is never looked up
            if next < 4096 { table[k] = round << 12 | Int32(next) }
            next += 1
            if next > 1 << size {
                if size < 12 { size += 1 } else { emit(clear); reset() }
            }
            prefix = Int(pixel)
        }
        emit(prefix)
        emit(end)
        if held > 0 { block.append(UInt8(bits & 255)) }
        flush()
        out.append(0)
    }
}
