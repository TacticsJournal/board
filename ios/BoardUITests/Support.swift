import XCTest

class BoardUITestCase: XCTestCase {
    let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    /// Start from the sample project, or with `keep` from what the last launch saved.
    func launch(keep: Bool = false) throws {
        app.launchEnvironment["BOARD_TEST"] = "ui"
        app.launchEnvironment["BOARD_LIBRARY"] = keep ? nil : try String(
            contentsOf: XCTUnwrap(Bundle(for: Self.self).url(forResource: "library", withExtension: "json")), encoding: .utf8)
        app.launch()
        XCTAssertTrue(app.buttons["bar-undo"].waitForExistence(timeout: 10))
    }

    func tap(_ id: String) {
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), "no \(id)")
        button.tap()
    }

    func piece(_ kind: String, _ label: String? = nil) -> XCUIElement {
        let all = app.descendants(matching: .any).matching(identifier: "piece-\(kind)")
        return label.map { all.matching(NSPredicate(format: "label CONTAINS %@", $0)).firstMatch } ?? all.firstMatch
    }

    func count(_ kind: String) -> Int {
        app.descendants(matching: .any).matching(identifier: "piece-\(kind)").count
    }

    func middle(_ e: XCUIElement) -> XCUICoordinate { e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)) }

    func at(_ x: Double, _ y: Double) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }

    func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 0.7)
        let image = XCUIScreen.main.screenshot()
        if let folder = ProcessInfo.processInfo.environment["SHOTS"] {
            try? image.pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
        }
    }
}
