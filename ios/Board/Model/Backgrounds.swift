import UIKit

/// Files the app keeps for itself.
enum Disk {
    static let root: URL = {
        #if DEBUG
        // UI tests start from boards of their own, and can come back to them
        let given = ProcessInfo.processInfo.environment
        if let name = given["BOARD_TEST"] {
            let url = URL.temporaryDirectory.appending(path: "test-\(name)", directoryHint: .isDirectory)
            if let library = given["BOARD_LIBRARY"] {
                try? FileManager.default.removeItem(at: url)
                try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                try? library.write(to: url.appending(path: "library.json"), atomically: true, encoding: .utf8)
            }
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }
        #endif
        let url = URL.applicationSupportDirectory.appending(path: "Board", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static func read(_ name: String) -> JSON? {
        (try? Data(contentsOf: root.appending(path: name))).flatMap { try? JSON.parse($0) }
    }

    /// Keep a file that cannot be read, out of the way of the one replacing it.
    static func setAside(_ name: String) {
        let from = root.appending(path: name)
        guard FileManager.default.fileExists(atPath: from.path) else { return }
        try? FileManager.default.moveItem(at: from, to: root.appending(path: "\(name)-\(Int(Date().timeIntervalSince1970))"))
    }

    @discardableResult
    static func write(_ name: String, _ json: JSON) -> Bool {
        guard let data = try? json.data() else { return false }
        return (try? data.write(to: root.appending(path: name), options: .atomic)) != nil
    }
}

/// Photos people put behind a board, kept on this device.
enum Backgrounds {
    struct Item: Identifiable, Equatable {
        var id: String, name: String
        /// A broadcast still takes live players and light arrows; a pitch is
        /// drawn on like our own.
        var broadcast: Bool
        var boardH: Double
    }

    private(set) static var items: [Item] = []

    private static func file(_ id: String) -> URL {
        Disk.root.appending(path: "bg-\(id.dropFirst(3)).jpg")
    }

    static func load() {
        items = (Disk.read("backgrounds.json")?.array ?? []).compactMap {
            guard let id = $0["id"]?.string, id.hasPrefix("bg:"), let h = $0["boardH"]?.number else { return nil }
            return Item(id: id, name: $0["name"]?.string ?? "Background", broadcast: $0["kind"]?.string != "pitch", boardH: h)
        }
        publish()
    }

    private static func publish() {
        Pitch.custom = Dictionary(uniqueKeysWithValues: items.map {
            ($0.id, Pitch(id: $0.id, label: $0.name, boardH: $0.boardH, live: $0.broadcast, custom: true,
                          sizes: BoardSizes(arrow: $0.broadcast ? 3 : 4.5)))
        })
    }

    private static func save() {
        Disk.write("backgrounds.json", .arr(items.map {
            .obj(["id": .str($0.id), "name": .str($0.name), "kind": .str($0.broadcast ? "broadcast" : "pitch"),
                  "boardH": .num($0.boardH)])
        }))
        publish()
    }

    static func add(_ image: UIImage, broadcast: Bool) -> Item? {
        guard image.size.width > 0, image.size.height > 0 else { return nil }
        let k = min(1, 1600 / max(image.size.width, image.size.height))
        let size = CGSize(width: (image.size.width * k).rounded(), height: (image.size.height * k).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let data = UIGraphicsImageRenderer(size: size, format: format)
            .jpegData(withCompressionQuality: 0.9) { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        // letters and digits only, because this is also the file's name
        let item = Item(id: "bg:" + uid("b").filter { $0.isLetter || $0.isNumber }, name: freeName("Background"),
                        broadcast: broadcast,
                        boardH: (boardW * size.height / size.width).rounded().clamped(100, 4000))
        guard (try? data.write(to: file(item.id), options: .atomic)) != nil else { return nil }
        items.insert(item, at: 0)
        save()
        return item
    }

    private static func freeName(_ base: String) -> String {
        let taken = Set(items.map(\.name))
        var name = base, n = 2
        while taken.contains(name) { name = "\(base) \(n)"; n += 1 }
        return name
    }

    static func rename(_ id: String, _ name: String) {
        guard let i = items.firstIndex(where: { $0.id == id }), !name.trimmed.isEmpty else { return }
        items[i].name = String(name.trimmed.prefix(60))
        save()
    }

    private static func update(_ id: String, _ body: (inout Item) -> Void) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        body(&items[i])
        save()
    }

    static func remove(_ id: String) {
        items.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: file(id))
        Art.forget(id)
        save()
    }

    static func image(_ id: String) -> UIImage? { UIImage(contentsOfFile: file(id).path) }
}

extension Backgrounds {
    static func setBroadcast(_ id: String, _ broadcast: Bool) {
        update(id) { $0.broadcast = broadcast }
    }

    static func duplicate(_ id: String) -> Item? {
        guard let item = items.first(where: { $0.id == id }), let image = image(id) else { return nil }
        guard let copy = add(image, broadcast: item.broadcast) else { return nil }
        rename(copy.id, freeName("\(item.name) copy"))
        return items.first { $0.id == copy.id }
    }

    /// How much room they take on this device.
    static var bytes: Int {
        items.reduce(0) { $0 + ((try? file($1.id).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }
}
