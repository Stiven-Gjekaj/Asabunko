import XCTest

/// Uses the Suwayomi and LNReader sources of scripts/test-server.py while the server is slow or gives faults.
/// Give the URL of the server in TEST_RUNNER_SERVER_URL. With no URL, the test is skipped.
final class SourceFaultTests: XCTestCase {
    private var app: XCUIApplication!
    private var server = ""
    private var comics: String { server.replacingOccurrences(of: "http://", with: "http://asa:morning@") + "/suwayomi" }

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard let url = ProcessInfo.processInfo.environment["SERVER_URL"], !url.isEmpty else { throw XCTSkip("SERVER_URL is not set.") }
        server = url
        try control("reset")
        app = XCUIApplication()
        app.launchEnvironment["ASABUNKO_ROOT"] = FileManager.default.temporaryDirectory.appendingPathComponent("asabunko-ui-\(UUID().uuidString)").path
        app.launch()
    }

    override func tearDown() {
        if !server.isEmpty { try? control("reset") }
    }

    private func control(_ command: String) throws {
        _ = try Data(contentsOf: XCTUnwrap(URL(string: server + "/control/" + command)))
    }

    private func text(_ part: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    func testTheListOfASourceLoadsAfterAChangeOfTheTabAndAfterAnError() throws {
        app.saveSourceLine(comics)
        app.waitForInstalled(1)
        let comic = app.button(containing: "Morning Strip")

        try control("slow?match=/suwayomi/api&seconds=5")
        app.button(containing: "Test Comics").tap()
        sleep(1)
        app.tab("Library").tap()
        sleep(1)
        app.tab("Settings").tap()
        XCTAssertTrue(comic.waitForExistence(timeout: 20), "The list loads after a change of the tab.")
        app.goBack()

        try control("reset")
        try control("fail?match=/suwayomi/api")
        app.button(containing: "Test Comics").tap()
        XCTAssertTrue(app.buttons["Try again"].waitForExistence(timeout: 10), "The page shows the error.")
        try control("reset")
        app.buttons["Try again"].tap()
        XCTAssertTrue(comic.waitForExistence(timeout: 10), "The list loads after the error.")
    }

    func testDiscoverKeepsItsTitlesWhenARefreshFails() throws {
        app.saveSourceLine(comics)
        app.waitForInstalled(1)
        app.tab("Discover").tap()
        let comic = app.button(containing: "Morning Strip")
        XCTAssertTrue(comic.waitForExistence(timeout: 20))
        try control("fail?match=/suwayomi/api")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        XCTAssertTrue(text("No source answered").waitForExistence(timeout: 10), "The page says that the refresh failed.")
        XCTAssertTrue(comic.exists, "The titles stay.")
    }

    func testTheSearchSaysThatASourceDidNotAnswerAndATitleSaysThatItsSourceIsGone() throws {
        // The second source stays, because the search shows no titles when no source is installed.
        app.saveSourceLine(comics + "\n" + server + "/paperback/versioning.json")
        app.waitForInstalled(2)
        try control("fail?match=/suwayomi/api")
        app.search("morning")
        XCTAssertTrue(text("1 of 2 sources did not answer.").waitForExistence(timeout: 15), "The search does not say that no source has the title.")
        try control("reset")
        app.buttons["Try again"].tap()
        let comic = app.button(containing: "Morning Strip")
        XCTAssertTrue(comic.waitForExistence(timeout: 10))

        app.tab("Settings").tap()
        app.button(containing: "Test Comics").swipeLeft()
        app.buttons["Remove"].tap()
        app.tab("Search").tap()
        XCTAssertTrue(comic.waitForExistence(timeout: 5))
        comic.tap()
        XCTAssertTrue(text("is not installed").waitForExistence(timeout: 10), "The page of the title says why it has no chapters.")
    }

    func testALineThatTheUserRemovesDuringTheInstallLeavesNoSource() throws {
        let list = server + "/lnreader/plugins.min.json"
        try control("slow?match=/lnreader/quiet&seconds=10")
        app.saveSourceLine(list)
        app.buttons["Edit the source list"].tap()
        let box = app.textViews["Source list"]
        XCTAssertTrue(box.waitForExistence(timeout: 5))
        box.tap()
        box.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.6)).tap()
        box.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: list.count + 5))
        app.saveSourceList()
        app.goBack()
        XCTAssertFalse(app.button(containing: "Quiet Novels").waitForExistence(timeout: 18), "The source does not come after the user removes its line.")
    }
}
