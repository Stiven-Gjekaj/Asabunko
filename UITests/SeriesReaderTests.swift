import XCTest

/// The reader of a series of an online source. The chapters are on the device, so the tests need no source.
final class SeriesReaderTests: XCTestCase {
    private var app: XCUIApplication!
    private var library: SeededLibrary!
    private let id = UUID()
    private let tall = CGSize(width: 800, height: 1200), wide = CGSize(width: 1200, height: 800)

    override func setUpWithError() throws {
        continueAfterFailure = false
        library = try SeededLibrary()
        app = XCUIApplication()
        app.launchEnvironment["ASABUNKO_ROOT"] = library.root.path
        app.launchArguments += ["-reading.private", "NO", "-reader.fit", "screen", "-reader.crop", "NO", "-reader.taps", "edges"]
    }

    private func open(_ chapters: [[CGSize]], extra: [String: Any] = [:]) throws {
        try library.series(id, chapters)
        let origin = ["list": UUID().uuidString, "source": "test", "series": "s"]
        try library.write([library.book(id, "Test Series", format: "series", count: chapters.count, extra: ["origin": origin].merging(extra) { $1 })])
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        let tile = app.button(containing: "Test Series")
        XCTAssertTrue(tile.waitForExistence(timeout: 20))
        tile.tap()
    }

    /// The width of the page on the screen divided by its height.
    private var shape: CGFloat {
        let page = app.images["Page 1"].firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 10))
        sleep(2)
        return page.frame.width / page.frame.height
    }

    func testTheNextChapterShowsItsOwnPageWhenBothChaptersHaveOnePage() throws {
        try open([[tall], [wide]])
        XCTAssertLessThan(shape, 1)
        app.buttons["Next chapter"].tap()
        XCTAssertGreaterThan(shape, 1, "The page of the second chapter shows.")
        XCTAssertEqual(library.savedBook(id)["finished"] as? Bool, true, "The user read the one page of the last chapter.")
    }

    func testToOpenASeriesIsToReadIt() throws {
        try open([[tall, tall, tall], [tall]])
        XCTAssertTrue(app.staticTexts["1 of 3"].waitForExistence(timeout: 10))
        XCTAssertNotNil(library.savedBook(id)["lastRead"])
    }

    func testTryAgainKeepsThePlaceInTheChapter() throws {
        try open([[], [tall]], extra: ["position": 0.5, "lastRead": "2026-01-02T10:00:00Z"])
        XCTAssertTrue(app.buttons["Try again"].waitForExistence(timeout: 15))
        try library.download(id, chapter: 0, Array(repeating: tall, count: 5))
        app.buttons["Try again"].tap()
        XCTAssertTrue(app.staticTexts["3 of 5"].waitForExistence(timeout: 10))
    }
}
