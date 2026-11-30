import Foundation
import UIKit
import zlib

enum Gzip {
    /// `limit` is the most it may unpack to. Nil means it is bigger than that or isn't gzip.
    static func unpack(_ data: Data, limit: Int) -> Data? {
        var z = z_stream()
        guard inflateInit2_(&z, 15 + 16, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return nil }
        defer { inflateEnd(&z) }
        return run(data, limit) { input, output in
            z.next_in = input.0; z.avail_in = input.1
            return { room in
                z.next_out = output; z.avail_out = room
                let status = inflate(&z, Z_NO_FLUSH)
                return (status, z.avail_out)
            }
        }
    }

    static func pack(_ data: Data) -> Data? {
        var z = z_stream()
        guard deflateInit2_(&z, Z_BEST_COMPRESSION, Z_DEFLATED, 15 + 16, 8, Z_DEFAULT_STRATEGY,
                            ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return nil }
        defer { deflateEnd(&z) }
        return run(data, .max) { input, output in
            z.next_in = input.0; z.avail_in = input.1
            return { room in
                z.next_out = output; z.avail_out = room
                let status = deflate(&z, Z_FINISH)
                return (status, z.avail_out)
            }
        }
    }

    private typealias Step = (UInt32) -> (Int32, UInt32)
    private static func run(_ data: Data, _ limit: Int,
                            _ start: ((UnsafeMutablePointer<UInt8>, UInt32), UnsafeMutablePointer<UInt8>) -> Step) -> Data? {
        var input = [UInt8](data), chunk = [UInt8](repeating: 0, count: 65536), out = Data()
        guard !input.isEmpty else { return nil }
        let size = chunk.count
        return input.withUnsafeMutableBufferPointer { source in
            chunk.withUnsafeMutableBufferPointer { space in
                let step = start((source.baseAddress!, UInt32(source.count)), space.baseAddress!)
                while true {
                    let (status, left) = step(UInt32(size))
                    let made = size - Int(left)
                    guard status == Z_OK || status == Z_STREAM_END, out.count + made <= limit else { return nil }
                    out.append(space.baseAddress!, count: made)
                    if status == Z_STREAM_END { return out }
                    if made == 0 { return nil } // the data stops early
                }
            }
        }
    }
}

struct LinkError: LocalizedError, Equatable {
    var errorDescription: String?
    var tooLarge = false
    init(_ text: String, tooLarge: Bool = false) { errorDescription = text; self.tooLarge = tooLarge }
    static let invalid = LinkError("This project link is invalid.")
}

/// The website's share links, made and opened here.
enum Links {
    enum Scope: String { case board, project }
    static let origin = "https://board.tacticsjournal.com"
    private static let drafts = URL(string: origin + "/api/board/import-drafts")!

    struct Limits {
        var payload: Int, gzip = 6000, json = 64 * 1024
        static let inline = Limits(payload: 8000), board = Limits(payload: 4000)
        static let project = Limits(payload: 350_000, gzip: 256 * 1024, json: 2 * 1024 * 1024)
    }

    // MARK: making one

    private static func matches(_ s: String, _ pattern: String) -> Bool {
        s.range(of: "^\(pattern)$", options: .regularExpression) != nil && !s.contains("\n")
    }
    static func base64url(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func payload(_ scope: Scope, _ name: String, _ project: Project, _ limits: Limits) throws -> String {
        let name = String(name.trimmed.prefix(40)).trimmed
        guard !name.isEmpty, scope == .project || project.boards.count == 1 else {
            throw LinkError("This \(scope.rawValue) could not be linked.")
        }
        var random = SystemRandomNumberGenerator()
        let id = base64url(Data((0..<18).map { _ in UInt8.random(in: 0...255, using: &random) }))
        let json = try JSON.obj(["v": .num(1), "draftId": .str(id), "name": .str(name), "document": project.json]).data()
        let tooLarge = LinkError("This \(scope.rawValue) is too large for a reliable link.", tooLarge: true)
        guard json.count <= limits.json else { throw tooLarge }
        guard let packed = Gzip.pack(json) else { throw LinkError("This \(scope.rawValue) could not be linked.") }
        let text = base64url(packed)
        guard packed.count <= limits.gzip, text.count <= limits.payload else { throw tooLarge }
        return text
    }

    /// The picture people see when the link is posted somewhere.
    static func preview(_ scene: BoardScene) throws -> String {
        let size = CGSize(width: 1200, height: 630)
        let k = min(size.width / boardW, size.height / scene.h)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { r in
            UIColor(hex: "#f2f1ed").setFill()
            r.fill(CGRect(origin: .zero, size: size))
            r.cgContext.translateBy(x: (size.width - boardW * k) / 2, y: (size.height - scene.h * k) / 2)
            r.cgContext.scaleBy(x: k, y: k)
            r.cgContext.clip(to: scene.bounds)
            Painter(r.cgContext, scene, scale: k).all()
        }
        for quality in [0.72, 0.5, 0.32] {
            if let data = image.jpegData(compressionQuality: quality) {
                let text = "data:image/jpeg;base64," + data.base64EncodedString()
                if text.count <= 500_000 { return text }
            }
        }
        throw LinkError("This board preview could not be created.")
    }

    static func make(_ scope: Scope, name: String, project: Project) async throws -> URL {
        let word = scope.rawValue
        var body: JSONObject = [:]
        if scope == .board { body["preview"] = .str(try preview(project.boards[0].scene)) }
        body["payload"] = .str(try payload(scope, name, project, scope == .board ? .board : .project))
        var request = URLRequest(url: drafts)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(origin, forHTTPHeaderField: "Origin")
        request.httpBody = try JSON.obj(body).data()
        let again = LinkError("This \(word) link could not be created. Try again.")
        let data: Data, status: Int
        do {
            let (d, response) = try await URLSession.shared.data(for: request)
            (data, status) = (d, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch is CancellationError { throw CancellationError() } catch { throw again }
        if status == 429 { throw LinkError("Too many \(word) links have been created. Try again later.") }
        if status == 413 || (scope == .project && status == 400) {
            throw LinkError("This \(word) is too large for a reliable link.", tooLarge: true)
        }
        guard (200..<300).contains(status), let id = (try? JSON.parse(data))?["id"]?.string,
              matches(id, "[A-Za-z0-9_-]{22}"),
              let url = URL(string: origin + (scope == .board ? "/import?board=" : "/import#project-copy=") + id) else { throw again }
        return url
    }

    // MARK: opening one

    enum Source: Equatable { case stored(String), payload(String, project: Bool) }

    static func source(_ url: URL) -> Source? {
        guard url.scheme == "https", url.host() == "board.tacticsjournal.com", url.path() == "/import",
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        func stored(_ s: String) -> Bool { matches(s, "[A-Za-z0-9_-]{22}") }
        let query = parts.queryItems ?? [], hash = parts.fragment ?? ""
        if hash.isEmpty, query.count == 1, ["board", "community"].contains(query[0].name) {
            return query[0].value.flatMap { stored($0) ? .stored($0) : nil }
        }
        let pair = hash.split(separator: "=", omittingEmptySubsequences: false).map(String.init)
        guard query.isEmpty, pair.count == 2, matches(pair[1], "[A-Za-z0-9_-]+") else { return nil }
        switch pair[0] {
        case "draft": return .payload(pair[1], project: false)
        case "project-copy": return stored(pair[1]) ? .stored(pair[1]) : nil
        case "project", "board": return stored(pair[1]) ? .stored(pair[1]) : .payload(pair[1], project: pair[0] == "project")
        default: return nil
        }
    }

    static func fetch(_ id: String) async throws -> String {
        var parts = URLComponents(url: drafts, resolvingAgainstBaseURL: false)!
        parts.queryItems = [URLQueryItem(name: "id", value: id)]
        let unavailable = LinkError("This project link is temporarily unavailable.")
        guard let (data, response) = try? await URLSession.shared.data(from: parts.url!) else { throw unavailable }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { throw LinkError("This project link has expired or is invalid.") }
        guard (200..<300).contains(status) else { throw unavailable }
        guard let body = (try? JSON.parse(data))?.object, Array(body.keys) == ["payload"],
              let payload = body["payload"]?.string else { throw LinkError.invalid }
        return payload
    }

    static func decode(_ payload: String, _ limits: Limits) throws -> (name: String, project: Project) {
        guard payload.count <= limits.payload, matches(payload, "[A-Za-z0-9_-]+") else { throw LinkError.invalid }
        let plain = payload.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        guard let packed = Data(base64Encoded: plain + String(repeating: "=", count: (4 - plain.count % 4) % 4))
        else { throw LinkError.invalid }
        guard packed.count <= limits.gzip else { throw LinkError("This project link is too large to open.") }
        guard let data = Gzip.unpack(packed, limit: limits.json), let json = try? JSON.parse(data),
              Set((json.object ?? [:]).keys) == ["v", "draftId", "name", "document"], json["v"]?.number == 1,
              let id = json["draftId"]?.string, matches(id, "[A-Za-z0-9_-]{24}"),
              let name = json["name"]?.string, !name.isEmpty, name == name.trimmed, name.utf16.count <= 40
        else { throw LinkError.invalid }
        guard let project = Project(document: json["document"]) else {
            throw LinkError("This project uses a format this version cannot open.")
        }
        return (name, project)
    }

    @MainActor
    static func open(_ url: URL, in editor: Editor, _ chrome: Chrome) async {
        if url.isFileURL {
            chrome.importFile(url)
            return
        }
        guard let source = source(url) else { editor.show(LinkError.invalid.errorDescription!); return }
        do {
            let found: (name: String, project: Project)
            switch source {
            case .stored(let id): found = try decode(try await fetch(id), .project)
            case .payload(let text, let project): found = try decode(text, project ? .project : .inline)
            }
            chrome.offer(found.name, found.project)
        } catch { editor.show((error as? LinkError)?.errorDescription ?? LinkError.invalid.errorDescription!) }
    }
}

/// The file the website's "Move to another device" reads and writes.
enum BoardsFile {
    static func write(_ library: Library) throws -> URL {
        var boards: JSONObject = [:]
        for p in library.newestFirst {
            let base = String(p.name.trimmed.prefix(40))
            var name = base, n = 2
            while boards[name] != nil { name = "\(base) (\(n))"; n += 1 }
            let saved = Date(timeIntervalSince1970: p.updated / 1000).formatted(.iso8601)
            boards[name] = .obj(["savedAt": .str(saved), "scene": p.json])
        }
        let json = JSON.obj(["app": .str("tactics-board-mapper"), "version": .num(1),
                             "exportedAt": .str(Date.now.formatted(.iso8601)), "boards": .obj(boards)])
        let url = try Exporter.folder().appending(path: "tactics-boards.json")
        try json.data().write(to: url)
        return url
    }

    /// Each project in the file, as a copy with ids of its own.
    static func read(_ data: Data) -> [Project]? {
        guard let boards = (try? JSON.parse(data))?["boards"]?.object else { return nil }
        return boards.sorted { $0.key < $1.key }.compactMap { name, saved in
            guard let project = Project(document: saved["scene"]) else { return nil }
            let name = String(name.trimmed.prefix(40))
            return project.copy(name: name.isEmpty ? "Imported board" : name)
        }
    }
}
