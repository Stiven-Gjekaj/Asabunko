import XCTest

/// Saves the source list many times. Each save installs the English sources that are not on the device,
/// and removes the sources of the lines that the user removed. The other sources do not download again.
/// Japanese is a language of the device, so a Japanese source of the list would install if the app used the device languages.
final class SourceSyncTests: XCTestCase {
    private var app: XCUIApplication!
    private var server = ""

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard let url = ProcessInfo.processInfo.environment["SERVER_URL"], !url.isEmpty else { throw XCTSkip("SERVER_URL is not set.") }
        server = url
        app = XCUIApplication()
        app.launchEnvironment["ASABUNKO_ROOT"] = FileManager.default.temporaryDirectory.appendingPathComponent("asabunko-ui-\(UUID().uuidString)").path
        // Japanese is a language of the device, so a list has a source in a language of the device that is not English.
        // English comes first, so the text of the app stays in English for the taps of the test.
        app.launchArguments += ["-AppleLanguages", "(en, ja)"]
        app.launch()
    }

    func testEachSaveInstallsOnlyTheChangedEnglishSources() throws {
        let start = try downloads()
        let aidoku = server + "/aidoku/index.min.json", paperback = server + "/paperback/versioning.json"
        app.saveSourceLine(aidoku)
        app.waitForInstalled(1)
        XCTAssertTrue(app.button(containing: "Test Aidoku").exists)
        XCTAssertFalse(app.button(containing: "Japanese Test").exists, "A Japanese source does not install.")
        XCTAssertEqual(try downloads() - start, 1)

        // The app starts again in the language of the device, with the same library.
        app.terminate()
        app.launchArguments = []
        app.launch()
        app.tab("Settings").tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sources'")).firstMatch.tap()
        app.waitForInstalled(1)

        // A second line installs its sources. The source of the first line does not download again.
        save(aidoku + "\n" + paperback)
        app.waitForInstalled(2)
        XCTAssertEqual(try downloads() - start, 1, "A save does not install a source that is on the device.")

        // A source that the user removed comes back at the next save.
        let row = app.button(containing: "Test Aidoku")
        row.swipeLeft()
        app.buttons["Remove"].tap()
        app.waitForInstalled(1)
        save(aidoku + "\n" + paperback)
        app.waitForInstalled(2)
        XCTAssertEqual(try downloads() - start, 2)

        // The sources of a removed line go.
        save(aidoku)
        app.waitForInstalled(1)
        XCTAssertFalse(app.button(containing: "Quiet Paper").exists, "The source of the removed line goes.")
        XCTAssertTrue(app.button(containing: "Test Aidoku").exists)
        XCTAssertEqual(try downloads() - start, 2)
    }

    /// The server asks for the user name and the password also at the code of a source.
    func testInstallsTheSourcesOfAListWithAPassword() throws {
        app.saveSourceLine(server.replacingOccurrences(of: "http://", with: "http://asa:morning@") + "/locked/aidoku/index.min.json")
        app.waitForInstalled(1)
        XCTAssertTrue(app.button(containing: "Test Aidoku").exists)
    }

    /// Replaces the text of the source list and saves it. The Sources page stays open.
    private func save(_ text: String) {
        app.buttons["Edit the source list"].tap()
        let box = app.textViews["Source list"]
        XCTAssertTrue(box.waitForExistence(timeout: 5))
        // The keyboard can cover all but one line of the box. So each turn puts the cursor at the end of the line that
        // shows, and removes the text before it. A small screen has no room for the edit menu.
        box.tap()
        for _ in 0..<6 {
            guard let old = box.value as? String, !old.isEmpty else { break }
            box.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.6)).tap()
            box.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count))
        }
        box.typeText(text)
        XCTAssertEqual(box.value as? String, text, "The box has only the new list.")
        app.saveSourceList()
        app.goBack()
    }

    /// The number of downloads of the Aidoku package from the test server.
    private func downloads() throws -> Int {
        let text = try String(contentsOf: URL(string: server + "/aidoku/downloads")!, encoding: .utf8)
        return Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? -1
    }
}
