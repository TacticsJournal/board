import AVFoundation
import ImageIO
import UIKit
import XCTest
@testable import TacticsBoard

/// Compares the app with what the website's own code made of the same boards
/// (`npm run ios:fixtures`).
@MainActor
final class ModelTests: XCTestCase {
    private lazy var site = try! JSON.parse(fixture("website"))

    private func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "json")))
    }

    /// Where two pieces of JSON differ.
    private func differences(_ ours: JSON?, _ theirs: JSON?, _ path: String = "") -> [String] {
        switch (ours, theirs) {
        case (.obj(let a)?, .obj(let b)?):
            Set(a.keys).union(b.keys).sorted().flatMap { differences(a[$0], b[$0], "\(path).\($0)") }
        case (.arr(let a)?, .arr(let b)?) where a.count == b.count:
            zip(a, b).enumerated().flatMap { i, pair in differences(pair.0, pair.1, "\(path)[\(i)]") }
        case (.num(let a)?, .num(let b)?) where abs(a - b) < 0.01: []
        default: ours == theirs ? [] : ["\(path): \(brief(ours)), website \(brief(theirs))"]
        }
    }
    private func brief(_ j: JSON?) -> String { String(String(describing: j).prefix(90)) }

    private func same(_ ours: JSON, _ theirs: JSON?, _ what: String, line: UInt = #line) {
        let found = differences(ours, theirs)
        XCTAssert(found.isEmpty, "\(what)\n\(found.prefix(12).joined(separator: "\n"))", line: line)
    }

    func testReadsBoardsLikeTheWebsite() throws {
        for (i, pair) in try XCTUnwrap(site["scenes"]?.array).enumerated() {
            let scene = BoardScene(json: try XCTUnwrap(pair["raw"]))
            // the website puts fields it does not know back when it saves; the app never drops them
            var ours = scene.json.object ?? [:]
            XCTAssertEqual(ours.removeValue(forKey: "future"), pair["raw"]?["future"])
            same(.obj(ours), pair["read"], "scene \(i)")
            XCTAssertEqual(BoardScene(json: scene.json), scene, "scene \(i) changes when it is saved")
        }
    }

    func testKeepsWhatItDoesNotKnow() throws {
        var json = try XCTUnwrap(site["films"]?.array?.first?["project"]?.object)
        json["later"] = .str("kept")
        let project = try XCTUnwrap(Project(json: .obj(json)))
        XCTAssertEqual(project.json["later"], .str("kept"))
        same(project.json, .obj(json), "project")
    }

    func testMovesBoardsBetweenPitchesLikeTheWebsite() throws {
        let scene = BoardScene(json: try XCTUnwrap(site["scenes"]?.array?[0]["raw"]))
        let big = BoardSizes(player: 13, name: 18, arrow: 4.5, measure: 3, text: 22)
        let small = BoardSizes(player: 8, name: 12, arrow: 3, measure: 2, text: 16)
        func plain(_ objects: [Obj]) -> JSON { strip(.arr(objects.map(\.json))) }
        func strip(_ j: JSON?) -> JSON {
            .arr((j?.array ?? []).map { o in
                var o = o.object ?? [:]
                o["id"] = nil // copies get a new one
                o["copyOf"] = nil
                return .obj(o)
            })
        }
        for move in try XCTUnwrap(site["moves"]?.array) {
            let to = Pitch.find(move["to"]?.string), h = move["h"]?.number ?? 0
            let there = remapObjects(scene.objects, from: scene.style, scene.h, to: to, h, sizes: (big, small))
            same(plain(there), strip(move["there"]), "to \(to.id)")
            let back = remapObjects(there, from: to, h, to: scene.style, scene.h, sizes: (small, big))
            same(plain(back), strip(move["back"]), "back from \(to.id)")
        }
    }

    func testPlaysLikeTheWebsite() throws {
        for film in try XCTUnwrap(site["films"]?.array) {
            let project = try XCTUnwrap(Project(json: film["project"]))
            XCTAssertEqual(project.duration, try XCTUnwrap(film["total"]?.number))
            XCTAssertEqual(project.exportAspect, try XCTUnwrap(film["aspect"]?.number), accuracy: 0.0001)
            for frame in try XCTUnwrap(film["frames"]?.array) {
                let ms = frame["ms"]?.number ?? 0, ours = project.frame(at: ms)
                let what = "\(project.boards[0].link.style?.rawValue ?? "") at \(ms)"
                XCTAssertEqual(Double(ours.index), frame["index"]?.number, what)
                XCTAssertEqual(ours.noteAlpha, try XCTUnwrap(frame["noteAlpha"]?.number), accuracy: 0.001, what)
                XCTAssertEqual(ours.blend?.alpha ?? -1, frame["blend"]?.number ?? -1, accuracy: 0.001, what)
                XCTAssertEqual(ours.view.width, frame["view"]?["w"]?.number ?? 0, accuracy: 0.01, what)
                same(.arr(ours.scene.objects.map(\.json)), frame["objects"], what)
            }
        }
    }

    // MARK: sharing

    func testOpensTheWebsitesLinks() throws {
        let film = try Links.decode(XCTUnwrap(site["links"]?["project"]?.string), .project)
        XCTAssertEqual(film.name, "Film")
        XCTAssertEqual(film.project.boards.count, 2)
        XCTAssertEqual(film.project.boards[0].scene.objects.count, 16)
        let one = try Links.decode(XCTUnwrap(site["links"]?["board"]?.string), .board)
        XCTAssertEqual(one.project.boards.count, 1)

        let again = try Links.decode(Links.payload(.project, "Film", film.project, .project), .project)
        XCTAssertEqual(again.project.boards.map(\.scene), film.project.boards.map(\.scene))
        XCTAssertThrowsError(try Links.decode("nonsense", .project))
    }

    func testKnowsABoardLink() {
        func source(_ s: String) -> Bool { Links.source(URL(string: s)!) != nil }
        let id = String(repeating: "a", count: 22)
        XCTAssert(source("https://board.tacticsjournal.com/import?board=\(id)"))
        XCTAssert(source("https://board.tacticsjournal.com/import#project-copy=\(id)"))
        XCTAssert(source("https://board.tacticsjournal.com/import#draft=H4sI"))
        XCTAssertFalse(source("https://example.com/import?board=\(id)"))
        XCTAssertFalse(source("http://board.tacticsjournal.com/import?board=\(id)"))
        XCTAssertFalse(source("https://board.tacticsjournal.com/import?board=short"))
    }

    func testProjectFileComesBack() throws {
        let library = try XCTUnwrap(Library(json: JSON.parse(fixture("library"))))
        let read = try XCTUnwrap(BoardsFile.read(Data(contentsOf: BoardsFile.write(library))))
        XCTAssertEqual(read.map(\.name), ["Arsenal v City"])
        XCTAssertEqual(read[0].boards.map(\.scene), library.projects[0].boards.map(\.scene))
        XCTAssertNil(BoardsFile.read(Data("{}".utf8)))
    }

    private func film() throws -> Project { try XCTUnwrap(Project(json: site["films"]?.array?.first?["project"])) }

    func testExportsPictures() throws {
        let project = try film()
        let url = try Exporter.png(project.boards[0].scene, name: "A board")
        let image = try XCTUnwrap(UIImage(contentsOfFile: url.path))
        XCTAssertEqual(image.size.width * image.scale, 2048)
        add(XCTAttachment(image: image))
        if let folder = ProcessInfo.processInfo.environment["SHOTS"] {
            try? Data(contentsOf: url).write(to: URL(fileURLWithPath: "\(folder)/export.png"))
        }
    }

    func testExportsFilms() async throws {
        let project = try film()
        let seconds = project.duration / 1000
        let (gif, frames) = try await Task.detached {
            let url = try Exporter.gif(project, notes: true) { _ in }
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            XCTAssertNotNil(CGImageSourceCreateImageAtIndex(source, CGImageSourceGetCount(source) - 1, nil))
            return (url, CGImageSourceGetCount(source))
        }.value
        XCTAssertEqual(Double(frames), seconds * 30, accuracy: 2)
        if let folder = ProcessInfo.processInfo.environment["SHOTS"] {
            try? Data(contentsOf: gif).write(to: URL(fileURLWithPath: "\(folder)/film.gif"))
        }

        let video = try await Task.detached { try await Exporter.video(project, notes: true) { _ in } }.value
        let asset = AVURLAsset(url: video)
        let length = try await asset.load(.duration).seconds
        XCTAssertEqual(length, seconds, accuracy: 0.1)
        let image = try await AVAssetImageGenerator(asset: asset).image(at: CMTime(seconds: 1.3, preferredTimescale: 600)).image
        XCTAssertEqual(image.width, 1040)
        if let folder = ProcessInfo.processInfo.environment["SHOTS"] {
            try? UIImage(cgImage: image).pngData()?.write(to: URL(fileURLWithPath: "\(folder)/film.png"))
        }
    }

    func testEveryFontLoads() {
        let plain = UIFont.systemFont(ofSize: 20, weight: .bold).familyName
        for font in BoardFont.bundled {
            XCTAssertNotEqual(BoardFont.font(font.id, size: 20, bold: true).familyName, plain, font.id)
        }
    }

    func testEveryPitchAndIconIsInTheApp() {
        for pitch in Pitch.offered {
            for paper in Paper.allCases { XCTAssertNotNil(Art.background(pitch, paper), "\(pitch.id) on \(paper)") }
        }
        for name in ["ball", "cone", "goal-small", "goal-full", "tj-logo"] { XCTAssertNotNil(Art.image(name), name) }
        XCTAssertNotNil(Art.marker)
    }
}
