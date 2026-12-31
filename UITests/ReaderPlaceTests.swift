import XCTest

/// The place that a reader shows and the place that the library keeps.
final class ReaderPlaceTests: XCTestCase {
    private var app: XCUIApplication!
    private var library: SeededLibrary!
    private let id = UUID()

    override func setUpWithError() throws {
        continueAfterFailure = false
        library = try SeededLibrary()
        app = XCUIApplication()
        app.launchEnvironment["ASABUNKO_ROOT"] = library.root.path
        app.launchArguments += ["-reading.private", "NO"]
    }

    private func open(_ title: String) {
        let tile = app.button(containing: title)
        XCTAssertTrue(tile.waitForExistence(timeout: 20))
        tile.tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 15))
    }

    /// True when the paragraph is on the screen, below the top bar.
    private func shows(_ paragraph: String) -> Bool {
        let text = app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", paragraph + ".")).firstMatch
        guard text.waitForExistence(timeout: 10) else { return false }
        for _ in 0..<10 {
            if text.frame.maxY > 60, text.frame.minY < app.frame.height { return true }
            usleep(300_000)
        }
        return false
    }

    private var savedPlace: Double { library.savedBook(id)["position"] as? Double ?? 0 }

    func testTheNovelGoesToThePlaceThatTheUserChooses() throws {
        try library.novel(id, [("One", "<p><a href=\"c1.xhtml#p50\">Go to the note</a></p>" + SeededLibrary.paragraphs("Alpha")), ("Two", SeededLibrary.paragraphs("Beta", 50))])
        let mark: [String: Any] = ["id": UUID().uuidString, "book": id.uuidString, "chapter": 0, "position": 0.8, "text": "Later place", "kind": "bookmark", "created": "2026-01-01T10:00:00Z"]
        try library.write([library.book(id, "Long Novel", format: "novel", count: 2)], extra: ["marks": [mark]])
        app.launch()
        open("Long Novel")
        XCTAssertTrue(shows("Alpha 1"))
        XCTAssertNotNil(library.savedBook(id)["lastRead"], "To open a novel is to read it.")

        // A bookmark in the chapter that shows moves the page.
        app.buttons["Marks"].tap()
        app.buttons["Bookmark: Later place"].tap()
        XCTAssertTrue(shows("Alpha 48"))
        XCTAssertEqual(savedPlace, 0.8, accuracy: 0.03)

        // The open chapter in the list goes to its start, and the library keeps this place.
        app.buttons["Chapters"].tap()
        app.buttons["One"].firstMatch.tap()
        XCTAssertTrue(shows("Alpha 1"))
        XCTAssertEqual(savedPlace, 0, accuracy: 0.03)

        // A link opens its chapter at the note.
        app.webViews.links["Go to the note"].tap()
        XCTAssertTrue(shows("Beta 50"))
        XCTAssertEqual(library.savedBook(id)["page"] as? Int, 1)
        XCTAssertGreaterThan(savedPlace, 0.6)

        // The speech goes with the reader into the other chapter. Each paragraph has two sentences.
        app.buttons["Previous chapter"].tap()
        XCTAssertTrue(shows("Alpha 1"))
        app.buttons["Read aloud"].tap()
        let stop = app.buttons["Stop reading aloud"]
        XCTAssertTrue(stop.waitForExistence(timeout: 10))
        XCTAssertEqual((stop.value as? String)?.hasSuffix("of 120"), true, stop.value as? String ?? "")
        app.buttons["Next chapter"].tap()
        let second = expectation(for: NSPredicate(format: "value ENDSWITH 'of 100'"), evaluatedWith: stop)
        wait(for: [second], timeout: 15)
        XCTAssertTrue(app.staticTexts["Chapter 2 of 2"].exists)
        stop.tap()
    }

    private func openComic(_ sizes: [CGSize]) throws {
        try library.comic(id, sizes)
        try library.write([library.book(id, "Test Comic", format: "comic", count: sizes.count)])
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        open("Test Comic")
    }

    /// The numbers of the pages on the screen.
    private var shownPages: [String] {
        let screen = app.windows.firstMatch.frame
        return app.images.matching(NSPredicate(format: "label BEGINSWITH 'Page '")).allElementsBoundByIndex
            .filter { screen.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }.map { String($0.label.dropFirst(5)) }
    }

    func testTheSliderShowsThePageOfItsNumber() throws {
        app.launchArguments += ["-reader.fit", "screen", "-reader.crop", "NO"]
        try openComic(Array(repeating: CGSize(width: 800, height: 1200), count: 30))
        for place in [0.9, 0.3, 0.7, 0.1, 0.95] {
            app.sliders["Page"].adjust(toNormalizedSliderPosition: place)
            sleep(2)
            let label = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH ' of 30'")).firstMatch.label
            XCTAssertEqual(shownPages, [label.replacingOccurrences(of: " of 30", with: "")])
        }
    }

    func testTheEndOfTheColumnFinishesAComicWithAShortLastPage() throws {
        let tall = CGSize(width: 800, height: 1200)
        try library.comic(id, [tall, tall, tall, CGSize(width: 800, height: 200)])
        try library.write([library.book(id, "Test Comic", format: "comic", count: 4, extra: ["mode": "vertical"])])
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        open("Test Comic")
        for _ in 0..<6 { app.swipeUp() }
        XCTAssertTrue(app.staticTexts["4 of 4"].waitForExistence(timeout: 5))
        XCTAssertEqual(library.savedBook(id)["finished"] as? Bool, true)
        // The bars and the place stay when the user scrolls back.
        app.swipeDown()
        XCTAssertFalse(app.staticTexts["4 of 4"].waitForExistence(timeout: 2))
    }

    func testAWidePageIsAloneOnAWideScreen() throws {
        app.launchArguments += ["-reader.spreads", "YES", "-reader.shift", "NO", "-reader.taps", "edges"]
        defer { XCUIDevice.shared.orientation = .portrait }
        var sizes = Array(repeating: CGSize(width: 800, height: 1200), count: 5)
        sizes[2] = CGSize(width: 1800, height: 1200)
        try openComic(sizes)
        XCUIDevice.shared.orientation = .landscapeLeft
        for label in ["2 of 5", "3 of 5", "4-5 of 5"] {
            sleep(2)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
            XCTAssertTrue(app.staticTexts[label].waitForExistence(timeout: 5), label)
        }
        XCTAssertEqual(library.savedBook(id)["finished"] as? Bool, true)
    }

    func testAPageFitsTheScreenWhenItsZoomEndsAfterATurnOfTheDevice() throws {
        app.launchArguments += ["-reader.spreads", "NO", "-reader.fit", "screen", "-reader.crop", "NO"]
        defer { XCUIDevice.shared.orientation = .portrait }
        try openComic(Array(repeating: CGSize(width: 800, height: 1200), count: 3))
        let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)), page = app.images["Page 1"]
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        let height = page.frame.height
        middle.doubleTap()
        sleep(1)
        XCTAssertGreaterThan(page.frame.height, height * 1.5, "The page zooms.")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        middle.doubleTap()
        sleep(2)
        XCTAssertEqual(page.frame.height, app.windows.firstMatch.frame.height, accuracy: 2)
    }

    /// Opens a comic of three pages. The file of the second page is damaged, and a good file comes before "Try again".
    private func tryAgain(_ mode: String) throws {
        try library.comic(id, Array(repeating: CGSize(width: 800, height: 1200), count: 3))
        let file = library.root.appendingPathComponent("Books/\(id.uuidString)/0002.jpg")
        let page = try Data(contentsOf: file)
        try Data("not an image".utf8).write(to: file)
        try library.write([library.book(id, "Test Comic", format: "comic", count: 3, extra: ["mode": mode, "page": 1, "lastRead": "2026-01-02T10:00:00Z"])])
        app.launch()
        open("Test Comic")
        XCTAssertTrue(app.staticTexts["The page did not load"].firstMatch.waitForExistence(timeout: 10))
        try page.write(to: file)
        app.buttons["Try again"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["The page did not load"].firstMatch.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["2 of 3"].exists, "The tap on the button does not turn the page.")
        XCTAssertTrue(app.images["Page 2"].firstMatch.exists)
    }

    func testAPageThatDidNotLoadGetsAnotherTry() throws { try tryAgain("leftToRight") }

    func testAPageOfTheColumnThatDidNotLoadGetsAnotherTry() throws { try tryAgain("vertical") }
}
