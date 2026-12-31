import XCTest

/// A check for new chapters finds a chapter before the open one, while its reader shows.
final class OpenReaderTests: XCTestCase {
    private var app: XCUIApplication!
    private var server = ""
    private var root: URL!

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard let url = ProcessInfo.processInfo.environment["SERVER_URL"], !url.isEmpty else { throw XCTSkip("SERVER_URL is not set.") }
        server = url
        try control("reset")
        root = FileManager.default.temporaryDirectory.appendingPathComponent("asabunko-ui-\(UUID().uuidString)")
        app = XCUIApplication()
        app.launchEnvironment["ASABUNKO_ROOT"] = root.path
        app.launch()
    }

    override func tearDown() { try? control("reset") }

    private func control(_ state: String) throws { _ = try Data(contentsOf: URL(string: server + "/control/" + state)!) }

    func testKeepsTheChapterOfANovelThatIsOpen() throws {
        app.saveSourceLine(server + "/lnreader/plugins.min.json")
        app.waitForInstalled(1)
        app.search("dawn")
        open(app.button(containing: "Dawn Tea"))
        app.button(containing: "First Cup").tap()
        XCTAssertTrue(app.staticTexts["Chapter 1 of 2"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS 'kettle sang'")).firstMatch.waitForExistence(timeout: 10))
        app.buttons["Close"].tap()

        try startWithANewFirstChapter()
        app.button(containing: "Dawn Tea").tap()
        XCTAssertTrue(app.staticTexts["Chapter 1 of 2"].waitForExistence(timeout: 5), "The reader opens before the list of the source comes.")
        XCTAssertTrue(app.staticTexts["Chapter 2 of 3"].waitForExistence(timeout: 20), "The open chapter has its new number.")
        XCTAssertTrue(app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS 'kettle sang'")).firstMatch.exists, "The page stays.")
        app.buttons["Next chapter"].tap()
        XCTAssertTrue(app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Rain came'")).firstMatch.waitForExistence(timeout: 10))
        app.buttons["Close"].tap()
        XCTAssertEqual(try savedChapter(), "novel/dawn/2")
    }

    func testKeepsTheChapterOfAComicThatIsOpen() throws {
        app.saveSourceLine(server + "/paperback/versioning.json")
        app.waitForInstalled(1)
        app.button(containing: "Quiet Paper").tap()
        open(app.button(containing: "Paper Moon"))
        app.buttons["Downloads"].tap()
        app.buttons["Download all chapters"].tap()
        XCTAssertTrue(app.images["Downloaded"].waitForExistence(timeout: 20), "The reader needs no network for this chapter.")
        app.button(containing: "Lanterns").tap()
        XCTAssertTrue(app.staticTexts["1 of 2"].waitForExistence(timeout: 10))
        app.buttons["Close"].tap()

        try startWithANewFirstChapter()
        app.button(containing: "Paper Moon").tap()
        XCTAssertTrue(app.staticTexts["1 of 2"].waitForExistence(timeout: 5))
        XCTAssertEqual(try savedChapter(), "p1")
        // The check ends when the file of the chapters has the new one.
        let deadline = Date().addingTimeInterval(20)
        while try chapters().count < 2, Date() < deadline { usleep(300_000) }
        XCTAssertEqual(try chapters(), ["p0", "p1"])
        // The next page writes the place.
        app.windows.firstMatch.swipeRight()
        if !app.staticTexts["2 of 2"].waitForExistence(timeout: 3) { app.windows.firstMatch.swipeLeft() }
        XCTAssertTrue(app.staticTexts["2 of 2"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Previous chapter"].waitForExistence(timeout: 5), "The new chapter is before the open one.")
        app.buttons["Close"].tap()
        XCTAssertEqual(try savedChapter(), "p1")
    }

    /// Opens the title and adds it to the read list, because the check asks only for the books of that list.
    private func open(_ series: XCUIElement) {
        XCTAssertTrue(series.waitForExistence(timeout: 15))
        series.tap()
        XCTAssertTrue(app.buttons["Add to the read list"].waitForExistence(timeout: 10))
        app.buttons["Add to the read list"].tap()
        XCTAssertTrue(app.buttons["Remove from the read list"].waitForExistence(timeout: 5))
    }

    /// Starts the app again with a check for new chapters. The source answers after ten seconds.
    private func startWithANewFirstChapter() throws {
        sleep(1)
        app.terminate()
        try control("first-chapter")
        app.launchEnvironment["ASABUNKO_CHECK_NOW"] = "1"
        app.launch()
        XCTAssertTrue(app.staticTexts["Continue reading"].waitForExistence(timeout: 5))
    }

    private func book() throws -> [String: Any] {
        let library = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("library.json"))) as? [String: Any])
        return try XCTUnwrap((library["books"] as? [[String: Any]])?.first)
    }

    /// The IDs of the chapters on the device, in their order.
    private func chapters() throws -> [String] {
        let file = root.appendingPathComponent("Books/\(try XCTUnwrap(book()["id"] as? String))/novel.json")
        let novel = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        return try XCTUnwrap(novel["chapters"] as? [[String: Any]]).compactMap { $0["remote"] as? String }
    }

    /// The ID of the chapter of the saved place. The app saves a short time after each change.
    private func savedChapter() throws -> String {
        sleep(1)
        return try chapters()[try XCTUnwrap(book()["page"] as? Int)]
    }
}
