import XCTest

/// A book that came from a file has all its files, so its reader asks no server.
final class BookFilesTests: XCTestCase {
    private var app: XCUIApplication!
    private var library: SeededLibrary!
    private var server = ""
    private let id = UUID()

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard let url = ProcessInfo.processInfo.environment["SERVER_URL"], !url.isEmpty else { throw XCTSkip("SERVER_URL is not set.") }
        server = url
        library = try SeededLibrary()
        app = XCUIApplication()
        app.launchEnvironment["ASABUNKO_ROOT"] = library.root.path
    }

    private func open(_ body: String, extra: [String: Any] = [:]) throws {
        try library.novel(id, [("One", body)])
        try library.write([library.book(id, "Small Novel", format: "novel", count: 1, extra: extra)])
        app.launch()
        let tile = app.button(containing: "Small Novel")
        XCTAssertTrue(tile.waitForExistence(timeout: 20))
        tile.tap()
    }

    /// The height of the picture of the server, which is 600 points when it loads.
    private var picture: CGFloat {
        XCTAssertTrue(app.webViews.staticTexts["Before the picture"].waitForExistence(timeout: 10))
        sleep(3)
        let image = app.webViews.images["Picture"].firstMatch
        return image.exists ? image.frame.height : 0
    }

    private var body: String { "<p>Before the picture</p><p><img alt=\"Picture\" src=\"\(server)/pages/1\"/></p>" }

    func testABookFromAFileShowsNoImageOfAServer() throws {
        try open(body)
        XCTAssertLessThan(picture, 200)
    }

    func testAChapterOfASourceShowsTheImagesOfItsServer() throws {
        try open(body, extra: ["origin": ["list": UUID().uuidString, "source": "test", "series": "s"]])
        XCTAssertGreaterThan(picture, 200)
    }

    func testAChapterShowsNoPageOfAServerInAFrame() throws {
        try open("<p>Before the picture</p><iframe width=\"300\" height=\"300\" src=\"\(server)/site/list\"></iframe>",
                 extra: ["origin": ["list": UUID().uuidString, "source": "test", "series": "s"]])
        XCTAssertLessThan(picture, 200)
        XCTAssertEqual(app.webViews.links.count, 0, "The frame is empty.")
    }
}
