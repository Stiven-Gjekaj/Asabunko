import XCTest

/// Gives the Aidoku source of scripts/test-server.py a new version. An installed source gets the version of its list,
/// and it keeps its settings and its sign-in. The title of the source ends with the number of the version.
final class SourceUpdateTests: XCTestCase {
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
        launch(lookedNow: true)
    }

    override func tearDownWithError() throws {
        if !server.isEmpty { try control("reset") }
    }

    func testASaveGivesAnInstalledSourceItsNewVersionAndKeepsItsSignIn() throws {
        app.saveSourceLine(server + "/aidoku/index.min.json")
        app.waitForInstalled(1)
        app.terminate()
        // A text of Aidoku has its length before it.
        func text(_ value: String) -> String { (Data([UInt8(value.utf8.count)]) + Data(value.utf8)).base64EncodedString() }
        let signIn = ["login": text("logged_in"), "login.username": text("mina@site.test"), "login.password": text("old-tea")]
        try JSONSerialization.data(withJSONObject: signIn).write(to: settingsFile())
        launch(lookedNow: true)
        openSources()

        let start = try downloads()
        try control("aidoku?version=2")
        saveTheSameList()
        XCTAssertEqual(try waitForDownloads(start + 1), start + 1, "The new version downloads one time.")
        openList()
        XCTAssertTrue(element("Version 2").waitForExistence(timeout: 10), "The list shows the new version.")
        XCTAssertFalse(element("is available").exists)
        app.goBack()
        app.waitForInstalled(1)

        app.button(containing: "Test Aidoku").tap()
        XCTAssertTrue(element("Aidoku Sunrise 2").waitForExistence(timeout: 15), "The new code runs.")
        app.buttons["Source settings"].tap()
        XCTAssertTrue(app.staticTexts["mina@site.test"].waitForExistence(timeout: 5), "The source keeps its sign-in.")
    }

    func testAVersionThatDoesNotLoadLeavesTheOldVersion() throws {
        app.saveSourceLine(server + "/aidoku/index.min.json")
        app.waitForInstalled(1)
        let start = try downloads()
        try control("aidoku?version=2&broken=1")
        saveTheSameList()
        XCTAssertEqual(try waitForDownloads(start + 1), start + 1)
        app.waitForInstalled(1)
        app.button(containing: "Test Aidoku").tap()
        XCTAssertTrue(app.staticTexts["Aidoku Sunrise"].firstMatch.waitForExistence(timeout: 15), "The old code runs.")
        app.goBack()

        // The button of the list tells why a source did not update, and it can try again.
        openList()
        XCTAssertTrue(element("Version 2 is available").waitForExistence(timeout: 10))
        XCTAssertTrue(element("Version 1").exists, "The list shows the version on the device.")
        shot("1 An update in the list")
        app.buttons["Update"].tap()
        let fault = app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Test Aidoku did not update'")).firstMatch
        XCTAssertTrue(fault.waitForExistence(timeout: 10))
        app.alerts.buttons["OK"].tap()
        XCTAssertTrue(element("Version 2 is available").exists)
        try control("aidoku?version=2")
        app.buttons["Update"].tap()
        XCTAssertTrue(app.buttons["Update"].waitForNonExistence(timeout: 15), "The source has the version of the list.")
        XCTAssertTrue(element("Version 2").exists)
    }

    func testTheFirstStartOfADayUpdatesOnlyTheInstalledSources() throws {
        app.saveSourceLine(server + "/aidoku/index.min.json\n" + server + "/paperback/versioning.json")
        app.waitForInstalled(2)
        app.button(containing: "Quiet Paper").swipeLeft()
        app.buttons["Remove"].tap()
        app.waitForInstalled(1)
        app.terminate()

        let start = try downloads()
        try control("aidoku?version=2")
        launch(lookedNow: true)
        openSources()
        sleep(3)
        XCTAssertEqual(try downloads(), start, "The app looks one time a day.")
        app.terminate()

        launch(lookedNow: false)
        XCTAssertEqual(try waitForDownloads(start + 1), start + 1)
        openSources()
        app.button(containing: "Test Aidoku").tap()
        XCTAssertTrue(element("Aidoku Sunrise 2").waitForExistence(timeout: 15))
        app.goBack()
        app.waitForInstalled(1)
        XCTAssertFalse(app.button(containing: "Quiet Paper").exists, "A source that the user removed does not come back.")
    }

    // MARK: Steps

    /// Starts the app. The argument takes the place of the time of the last look for new versions.
    private func launch(lookedNow: Bool) {
        app.launchArguments = ["-sources.looked", lookedNow ? "\(Date().timeIntervalSince1970)" : "0"]
        app.launch()
    }

    private func openSources() {
        app.tab("Settings").tap()
        let sources = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sources'")).firstMatch
        XCTAssertTrue(sources.waitForExistence(timeout: 5))
        sources.tap()
        app.waitForInstalled(1)
    }

    private func saveTheSameList() {
        app.buttons["Edit the source list"].tap()
        XCTAssertTrue(app.textViews["Source list"].waitForExistence(timeout: 5))
        app.saveSourceList()
        app.goBack()
    }

    /// Opens the page of the list of the Aidoku sources. Its row has the address of the server.
    private func openList() {
        let row = app.button(containing: "127.0.0.1")
        app.reveal(row)
        row.tap()
    }

    /// An element of the screen with the text in its label.
    private func element(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func control(_ command: String) throws {
        _ = try Data(contentsOf: XCTUnwrap(URL(string: server + "/control/" + command)))
    }

    private func downloads() throws -> Int {
        let text = try String(contentsOf: XCTUnwrap(URL(string: server + "/aidoku/downloads")), encoding: .utf8)
        return try XCTUnwrap(Int(text.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    /// Waits for the number of downloads, and gives the number at the end.
    private func waitForDownloads(_ count: Int) throws -> Int {
        for _ in 0..<15 where try downloads() < count { sleep(1) }
        return try downloads()
    }

    /// The settings file of the Aidoku source, next to its code.
    private func settingsFile() throws -> URL {
        let files = FileManager.default.enumerator(at: root.appendingPathComponent("Sources"), includingPropertiesForKeys: nil)
        let code = try XCTUnwrap(files?.compactMap { $0 as? URL }.first { $0.lastPathComponent == "en.test.code" })
        return code.deletingPathExtension().appendingPathExtension("settings.json")
    }
}
