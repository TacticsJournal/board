import XCTest

/// Opens each part of the app. Set TEST_RUNNER_SHOTS to a folder to keep a picture of each.
final class TourTests: BoardUITestCase {
    private var pad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    func testPanels() throws {
        try launch()
        shot("shapes")
        for tab in ["settings", "text", "slides"] { tap("tab-\(tab)"); shot(tab) }
        tap("tab-text")
        piece("player", "Messi").tap(); shot("player")
        middle(piece("arrow")).tap(); shot("arrow")
        tap("color-button"); shot("color")
        app.buttons["Close color picker"].firstMatch.tap()
        tap("bar-more"); shot("more")
        app.buttons["Close menu"].firstMatch.tap()
        tap("tab-settings")
        openRow("Board settings"); shot("board-settings")
    }

    func testScreens() throws {
        try launch()
        tap("bar-boards"); shot("boards")
        app.buttons["Projects"].firstMatch.tap(); shot("projects")
        tap("boards-done")
        tap("bar-export"); shot("share")
        app.buttons["Close"].firstMatch.tap()
        tap("bar-note"); shot("note")
        tap("note-done")
    }

    func testLandscape() throws {
        try launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        let window = app.windows.firstMatch
        let turned = NSPredicate { _, _ in window.frame.width > window.frame.height }
        wait(for: [XCTNSPredicateExpectation(predicate: turned, object: nil)], timeout: 20)
        shot("land")
        if pad {
            for rail in ["players", "arrows", "zones", "equipment", "text", "slides"] {
                tap("rail-\(rail)"); shot("land-\(rail)")
            }
            tap("rail-settings"); shot("land-settings")
            tap("settings-done")
        }
        piece("player", "Messi").tap()
        shot("land-player")
    }

    private func settings() {
        tap("bar-more")
        tap("menu-settings")
        XCTAssertTrue(app.buttons["settings-done"].waitForExistence(timeout: 5))
    }

    private func openRow(_ label: String) {
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
        if !row.isHittable { app.swipeUp() }
        row.tap()
    }

    func testSettings() throws {
        try launch()
        settings()
        shot("set-home")
        for row in ["Pitch and background", "Move to another device", "Tool settings", "How to use", "Privacy", "Self-host", "Feedback", "Home"] {
            openRow(row)
            shot("set-\(row.prefix(4).lowercased())")
            if row == "Pitch and background" { app.swipeUp(); shot("set-pitch2") }
            tap("screen-back")
        }
        // on iPad a swipe down at the top would close the dialog
        if !app.buttons["Dark"].firstMatch.isHittable { app.swipeDown() }
        app.buttons["Dark"].firstMatch.tap()
        shot("dark-settings")
        tap("settings-done")
        shot("dark-board")
        tap("bar-boards")
        shot("dark-boards")
    }

    func testSheets() throws {
        try launch()
        tap("bar-export")
        openRow("Export")
        shot("export")
        app.terminate()
        try launch()
        tap("bar-boards")
        Thread.sleep(forTimeInterval: 0.8)
        app.buttons["Transition to board 2"].firstMatch.tap()
        shot("transition")
        app.buttons.matching(identifier: "Done").allElementsBoundByIndex.last(where: \.isHittable)?.tap()
        Thread.sleep(forTimeInterval: 0.8)
        app.buttons["View animation"].firstMatch.tap()
        shot("film")
        tap("player-close")
        app.buttons["Add board"].firstMatch.tap()
        shot("add-board")
    }

    /// The link holds its own board, so nothing is downloaded.
    func testOpeningALink() throws {
        try launch()
        settings()
        openRow("Move to another device")
        let field = app.textFields["open-link"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("https://board.tacticsjournal.com/import#project=" + Self.link)
        app.buttons["Open"].firstMatch.tap()
        // the sheet has to wait for Settings to finish closing
        XCTAssertTrue(app.staticTexts["Add “Link test”"].waitForExistence(timeout: 5))
        shot("incoming")
        openRow("New project")
        shot("imported")
        XCTAssertFalse(app.staticTexts["Add “Link test”"].exists)
    }

    private static let link = "H4sIAAAAAAACE3VSXY-bMBD8K9H0dVMZjnzgt-tVrU5qpbZpTz1V92CwUZyAjYwhyUX898qG61Wq-oLZmZ3xMssVA3hCkE5U_l6CI3tonVmuM_b1Yfcs0oOT-4_vP9zegWBEo8DxSZvjwqvOgyBt2TfKePArdJDb5pweh5t8ezhtavkq-mG89rWSi9bZgyqDtrDCyQ781ywtEhBiFzje9bqWy74FYdDqFPzP4Ixwic8T-JYxwh58nWxHQlcqo0LXoFynrQHP5hsC-E97q325B59PQiNifcXexnFvv-1AECdxAcfnu3tQZHaldYFOZ_KlDpOXtS2Pgct4kodohI_UarFT7SJlaQZCt7enKJpH865XE_pdiaabgJFgixDSX-E8x3AubbAs7DlaiVi5Kc0zeMqmfJLVlFCynj45ZwRnvfAxF0aodF2D400lFcs2INhWlNqHaN_erAi1KFRowPz6xXbg8DZso7TOKDdNdgZP0vlOthopIun2v0j-gvxR5avxiVDVuv0JXom6U1P1OFfj00gwNiYZptHmGLYkexdNGEGJLpDaLG0fcuj8Jf5AjR0UxuDet2EVEjzZ5GvGkoylWbodx98yNdwy_AIAAA"
}
