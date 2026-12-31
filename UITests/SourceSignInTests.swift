import XCTest

/// The sign-ins of the sources of scripts/test-server.py. They are in the Keychain of the simulator, and an older
/// version of the app kept them in the settings file of each source.
final class SourceSignInTests: XCTestCase {
    private var app: XCUIApplication!
    private var server = ""
    private var root: URL!

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard let url = ProcessInfo.processInfo.environment["SERVER_URL"], !url.isEmpty else { throw XCTSkip("SERVER_URL is not set.") }
        server = url
        root = FileManager.default.temporaryDirectory.appendingPathComponent("asabunko-ui-\(UUID().uuidString)")
        app = XCUIApplication()
        app.launchEnvironment["ASABUNKO_ROOT"] = root.path
        app.launch()
    }

    func testMovesTheSignInsOfAnOlderVersionToTheKeychain() throws {
        app.saveSourceLine(server + "/aidoku/index.min.json\n" + server + "/paperback/versioning.json")
        app.waitForInstalled(2)
        app.terminate()

        // The files of the older version. A text of Aidoku has its length before it.
        func text(_ value: String) -> String { (Data([UInt8(value.utf8.count)]) + Data(value.utf8)).base64EncodedString() }
        let aidoku = try settingsFile(of: "en.test"), paperback = try settingsFile(of: "Quiet")
        let signIn = ["login": text("logged_in"), "login.username": text("mina@site.test"), "login.password": text("old-tea")]
        try JSONSerialization.data(withJSONObject: signIn).write(to: aidoku)
        try JSONSerialization.data(withJSONObject: ["plain": ["loud": "true"], "secure": ["token": "\"old-token\""]]).write(to: paperback)

        // The first start moves the values. The second start has them only in the Keychain.
        for start in ["first", "second"] {
            app.launch()
            openSources()
            openSettings(of: "Test Aidoku")
            XCTAssertTrue(app.staticTexts["mina@site.test"].waitForExistence(timeout: 5), "The Aidoku source keeps its sign-in at the \(start) start.")
            openSourcesAgain()
            openSettings(of: "Quiet Paper")
            XCTAssertTrue(app.staticTexts["old-token"].waitForExistence(timeout: 5), "The extension keeps its sign-in at the \(start) start.")
            XCTAssertEqual(try object(aidoku).count, 0, "The file has no part of the sign-in.")
            XCTAssertEqual(try object(paperback)["secure"] as? [String: String], [:])
            XCTAssertEqual(try object(paperback)["plain"] as? [String: String], ["loud": "true"], "The other state stays in the file.")
            openSourcesAgain()
            if start == "first" { app.terminate() }
        }

        // The entries go with their sources, so a source that comes back has no sign-in.
        for (name, left) in [("Test Aidoku", 1), ("Quiet Paper", 0)] {
            app.button(containing: name).swipeLeft()
            app.buttons["Remove"].tap()
            if left > 0 { app.waitForInstalled(left) }
        }
        app.buttons["Edit the source list"].tap()
        XCTAssertTrue(app.textViews["Source list"].waitForExistence(timeout: 5))
        app.saveSourceList()
        app.goBack()
        app.waitForInstalled(2)
        openSettings(of: "Test Aidoku")
        XCTAssertTrue(app.button(containing: "Sign in").waitForExistence(timeout: 5), "The sign-in of the Aidoku source went with it.")
        openSourcesAgain()
        openSettings(of: "Quiet Paper")
        XCTAssertTrue(app.button(containing: "Sign in with Quiet").waitForExistence(timeout: 5), "The sign-in of the extension went with it.")
    }

    private func openSources() {
        app.tab("Settings").tap()
        let sources = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sources'")).firstMatch
        XCTAssertTrue(sources.waitForExistence(timeout: 5))
        sources.tap()
        app.waitForInstalled(2)
    }

    private func openSettings(of source: String) {
        app.button(containing: source).tap()
        let settings = app.buttons["Source settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
    }

    /// Goes back from the settings of a source to the Sources page.
    private func openSourcesAgain() {
        app.goBack()
        XCTAssertTrue(app.buttons["Source settings"].waitForExistence(timeout: 5))
        app.goBack()
    }

    /// The settings file of a source, next to its code.
    private func settingsFile(of source: String) throws -> URL {
        let files = FileManager.default.enumerator(at: root.appendingPathComponent("Sources"), includingPropertiesForKeys: nil)
        let code = try XCTUnwrap(files?.compactMap { $0 as? URL }.first { $0.lastPathComponent == source + ".code" })
        return code.deletingPathExtension().appendingPathExtension("settings.json")
    }

    private func object(_ file: URL) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
    }
}
