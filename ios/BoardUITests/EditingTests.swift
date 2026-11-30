import XCTest

final class EditingTests: BoardUITestCase {
    private var pad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    func testMovingUndoingAndSaving() throws {
        try launch()
        let ball = piece("ball")
        XCTAssertTrue(ball.waitForExistence(timeout: 5))
        let before = ball.frame
        // the first drag moves a piece without selecting it
        middle(ball).press(forDuration: 0.01, thenDragTo: middle(ball).withOffset(CGVector(dx: 40, dy: 70)))
        XCTAssertEqual(ball.frame.midX, before.midX + 40, accuracy: 14)
        XCTAssertEqual(ball.frame.midY, before.midY + 70, accuracy: 14)
        XCTAssertFalse(ball.isSelected)
        let moved = ball.frame

        tap("bar-undo")
        XCTAssertEqual(ball.frame.midX, before.midX, accuracy: 1)
        XCTAssertFalse(app.buttons["bar-undo"].isEnabled)
        tap("bar-redo")
        XCTAssertEqual(ball.frame.midX, moved.midX, accuracy: 1)

        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 1)
        try launch(keep: true)
        XCTAssertTrue(ball.waitForExistence(timeout: 5))
        XCTAssertEqual(ball.frame.midX, moved.midX, accuracy: 1)
        XCTAssertEqual(ball.frame.midY, moved.midY, accuracy: 1)
    }

    func testSelectingEditingAndDeleting() throws {
        try launch()
        let players = count("player")
        middle(piece("player", "Kane")).tap()
        XCTAssertTrue(piece("player", "Kane").isSelected)
        let name = app.textFields["player-name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText(" Jr\n")
        XCTAssertTrue(piece("player", "Kane Jr").waitForExistence(timeout: 5))

        app.buttons["Duplicate"].firstMatch.tap()
        XCTAssertEqual(count("player"), players + 1)
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertEqual(count("player"), players)
    }

    func testDrawingAndAddingPieces() throws {
        try launch()
        let arrows = count("arrow"), zones = count("box"), players = count("player")
        let goal = middle(piece("goal"))

        app.buttons["Add a home player"].firstMatch.tap()
        XCTAssertEqual(count("player"), players + 1)
        show("Shapes")
        app.buttons["Add the away starting XI"].firstMatch.tap()
        XCTAssertEqual(count("player"), players + 12)
        tap("bar-undo")
        XCTAssertEqual(count("player"), players + 1)

        show("Shapes")
        pick("Arrows", "Solid arrow")
        goal.withOffset(CGVector(dx: 60, dy: 12)).press(forDuration: 0.01, thenDragTo: goal.withOffset(CGVector(dx: 110, dy: -20)))
        XCTAssertEqual(count("arrow"), arrows + 1)

        show("Shapes")
        pick("Zones", "Box")
        goal.withOffset(CGVector(dx: 50, dy: -60)).press(forDuration: 0.01, thenDragTo: goal.withOffset(CGVector(dx: 90, dy: -30)))
        XCTAssertEqual(count("box"), zones + 1)
        shot("drawn")
    }

    private func show(_ tab: String) {
        let button = app.buttons["tab-\(tab.lowercased())"].firstMatch
        guard button.exists, !button.isSelected else { return }
        button.tap()
    }

    private func pick(_ section: String, _ tool: String) {
        let tab = app.buttons[section].firstMatch
        if tab.exists, tab.isHittable { tab.tap() }
        let rail = app.buttons["rail-\(section.lowercased())"].firstMatch
        if rail.exists { rail.tap() }
        Thread.sleep(forTimeInterval: 0.6)
        app.buttons[tool].firstMatch.tap()
    }

    func testWritingOnTheBoard() throws {
        try launch()
        let texts = count("text")
        // the board is drawn larger on iPad, so step by the goal's own width
        let goal = middle(piece("goal")), step = piece("goal").frame.width
        if app.buttons["tab-text"].exists { tap("tab-text") } else { tap("rail-text") }
        goal.withOffset(CGVector(dx: step * 0.9, dy: 5)).tap()
        let field = app.descendants(matching: .any)["board-text"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("Press")
        XCTAssertGreaterThan(field.frame.height, 13, "what is being typed cannot be seen")
        shot("typing")
        goal.withOffset(CGVector(dx: step * 1.3, dy: step * -1.17)).tap()
        XCTAssertTrue(piece("text", "Press").waitForExistence(timeout: 5))
        XCTAssertEqual(count("text"), texts + 1)
    }

    func testSelectingSeveral() throws {
        try launch()
        let cone = piece("cone"), goal = piece("goal")
        let from = cone.frame.union(goal.frame)
        at(from.minX - 6, from.minY - 8).press(forDuration: 0.5, thenDragTo: at(from.maxX + 8, from.maxY + 6))
        shot("several")
        XCTAssertTrue(cone.isSelected)
        XCTAssertTrue(goal.isSelected)
        XCTAssertFalse(piece("player", "Messi").isSelected)
    }

    func testZooming() throws {
        try launch()
        let ball = piece("ball"), before = ball.frame.width
        app.windows.firstMatch.pinch(withScale: 2, velocity: 2)
        XCTAssertGreaterThan(piece("goal").frame.width, 0)
        XCTAssertGreaterThanOrEqual(ball.frame.width, before)
        XCTAssertFalse(app.buttons["bar-undo"].isEnabled, "pinching changed the board")
        shot("zoomed")
    }

    func testWritingANote() throws {
        try launch()
        tap("bar-note")
        let note = app.textViews["note-text"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        note.typeText(" Hold.")
        tap("note-done")
        tap("bar-note")
        XCTAssertTrue((note.value as? String ?? "").contains("Hold."))
    }

    func testBoards() throws {
        try launch()
        tap("bar-boards")
        XCTAssertTrue(app.buttons["Board 2, board 2 of 2"].waitForExistence(timeout: 5))
        app.buttons["Board 2, board 2 of 2"].firstMatch.tap()
        XCTAssertTrue(app.buttons["bar-previous-board"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["bar-previous-board"].isEnabled)
        tap("bar-previous-board")
        shot("previous")
        tap("bar-play")
        shot("playing")
    }
}
