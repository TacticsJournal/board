import AVFoundation
import UIKit

/// Another pitch or background to export on, without changing the boards.
struct ExportLook: Equatable {
    var pitch: String?
    var paper: Paper?

    static func canRestyle(_ s: BoardScene) -> Bool { s.style.hasPapers }

    func apply(_ scene: BoardScene, sizes: (String) -> BoardSizes) -> BoardScene {
        guard Self.canRestyle(scene) else { return scene }
        var s = scene
        if let pitch, pitch != s.pitch { s.setPitch(pitch, from: sizes(s.pitch), to: sizes(pitch)) }
        if let paper { s.setPaper(paper) }
        return s
    }

    func apply(_ project: Project, sizes: (String) -> BoardSizes) -> Project {
        guard self != ExportLook() else { return project }
        var p = project
        for i in p.boards.indices {
            let was = p.boards[i].scene.pitch
            p.boards[i].scene = apply(p.boards[i].scene, sizes: sizes)
            if p.boards[i].scene.pitch != was { p.boards[i].view = p.boards[i].scene.bounds }
        }
        return p
    }
}

struct ExportError: LocalizedError {
    var errorDescription: String?
    static let failed = ExportError(errorDescription: "That export did not work on this device.")
}

enum Exporter {
    typealias Progress = @Sendable (Double) -> Void
    private static let width = 1040, fps = 30

    /// An empty folder for one export, so old files never pile up.
    static func folder() throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "Export", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func fileName(_ s: String, _ fallback: String = "tactics-board") -> String {
        let plain = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return plain.isEmpty ? fallback : String(plain.prefix(80))
    }

    static func png(_ scene: BoardScene, name: String) throws -> URL {
        let url = try folder().appending(path: "\(fileName(name)).png")
        guard let data = Render.image(scene, width: 2048).pngData() else { throw ExportError.failed }
        try data.write(to: url)
        return url
    }

    static func images(_ p: Project, _ progress: Progress) throws -> [URL] {
        let folder = try folder(), digits = max(2, String(p.boards.count).count)
        return try p.boards.indices.map { i in
            try Task.checkCancellation()
            return try autoreleasepool {
                let number = String(repeating: "0", count: max(0, digits - String(i + 1).count)) + String(i + 1)
                let url = folder.appending(path: "\(number)-\(fileName(p.title(i), "board")).png")
                guard let data = Render.image(p.boards[i].scene, width: 2048).pngData() else { throw ExportError.failed }
                try data.write(to: url)
                progress(Double(i + 1) / Double(p.boards.count))
                return url
            }
        }
    }

    // MARK: frames

    /// Draws any moment of a project, the same way the player shows it.
    private struct Film {
        let project: Project
        let notes: Bool
        let aspect: Double
        let boardH: Int, height: Int, count: Int

        init(_ project: Project, notes: Bool) {
            self.project = project
            self.notes = notes
            aspect = project.exportAspect
            boardH = Int((Double(width) * aspect).rounded())
            // video needs an even number of rows
            height = (boardH + (notes ? Int((Double(width) * 0.13).rounded()) : 0) + 1) / 2 * 2
            count = max(2, Int((project.duration / 1000 * Double(fps)).rounded(.up)))
        }

        /// The context's origin must be its top left corner.
        func draw(_ i: Int, in ctx: CGContext) {
            let f = project.frame(at: min(Double(i) * 1000 / Double(fps), project.duration))
            ctx.setFillColor(UIColor(hex: notes ? "#f7f3ec" : f.scene.shownPaper.hex).cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            FrameView.draw(f, in: ctx, size: CGSize(width: width, height: boardH))
            if notes { caption(f, ctx) }
        }

        private func caption(_ f: PlayFrame, _ ctx: CGContext) {
            let note = project.boards[f.current].note.components(separatedBy: "\n").map { line in
                line.replacingOccurrences(of: #"^#{1,6}\s*"#, with: "", options: .regularExpression)
                    .replacingOccurrences(of: #"^[-*]\s+"#, with: "• ", options: .regularExpression)
                    .filter { !"*_`>".contains($0) }.trimmed
            }.filter { !$0.isEmpty }.joined(separator: "  ")
            let text = note.isEmpty ? project.title(f.current) : String(note.prefix(240))
            let size = (Double(width) * 0.028).rounded(), line = Double(width) * 0.036
            let para = NSMutableParagraphStyle()
            para.minimumLineHeight = line
            para.maximumLineHeight = line
            let words = NSAttributedString(string: text, attributes: [
                .font: UIFont.systemFont(ofSize: size), .paragraphStyle: para,
                .foregroundColor: UIColor(hex: "#5f574a", alpha: f.noteAlpha.clamped(0, 1))])
            UIGraphicsPushContext(ctx)
            words.draw(with: CGRect(x: 18, y: Double(boardH) + 11, width: Double(width) - 36, height: line * 3 + 1),
                       options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
            UIGraphicsPopContext()
        }
    }

    private static func flipped(_ ctx: CGContext, _ height: Int) {
        ctx.translateBy(x: 0, y: Double(height))
        ctx.scaleBy(x: 1, y: -1)
    }

    static func gif(_ p: Project, notes: Bool, _ progress: Progress) throws -> URL {
        let film = Film(p, notes: notes)
        let url = try folder().appending(path: "\(fileName(p.name)).gif")
        guard let ctx = CGContext(data: nil, width: width, height: film.height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue), let data = ctx.data else { throw ExportError.failed }
        flipped(ctx, film.height)
        let bytes = UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: width * 4 * film.height)
        let writer = try GifWriter(url, width: width, height: film.height)
        for i in 0..<film.count {
            try Task.checkCancellation()
            try autoreleasepool {
                film.draw(i, in: ctx)
                // GIF times are whole hundredths, so frames alternate to average 30 a second
                func at(_ n: Int) -> Int { Int((Double(n) * 100 / Double(fps)).rounded()) }
                try writer.add(bytes, hundredths: at(i + 1) - at(i))
            }
            progress(Double(i + 1) / Double(film.count))
        }
        try writer.finish()
        return url
    }

    static func video(_ p: Project, notes: Bool, _ progress: Progress) async throws -> URL {
        let film = Film(p, notes: notes)
        let url = try folder().appending(path: "\(fileName(p.name)).mp4")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: film.height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 8_000_000],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: film.height,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? ExportError.failed }
        writer.startSession(atSourceTime: .zero)
        do {
            for i in 0..<film.count {
                while !input.isReadyForMoreMediaData {
                    guard writer.status == .writing else { throw writer.error ?? ExportError.failed }
                    try await Task.sleep(for: .milliseconds(5))
                }
                try Task.checkCancellation()
                try autoreleasepool {
                    var made: CVPixelBuffer?
                    guard let pool = adaptor.pixelBufferPool,
                          CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made) == kCVReturnSuccess, let buffer = made else { throw ExportError.failed }
                    CVPixelBufferLockBaseAddress(buffer, [])
                    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
                    guard let ctx = CGContext(
                        data: CVPixelBufferGetBaseAddress(buffer), width: width, height: film.height, bitsPerComponent: 8,
                        bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
                    else { throw ExportError.failed }
                    flipped(ctx, film.height)
                    film.draw(i, in: ctx)
                    guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(fps)))
                    else { throw writer.error ?? ExportError.failed }
                }
                progress(Double(i + 1) / Double(film.count))
            }
        } catch {
            writer.cancelWriting()
            throw error
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? ExportError.failed }
        return url
    }
}
