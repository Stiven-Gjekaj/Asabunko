import XCTest

/// The sign-in to AniList, the link of a book, and the progress that goes to the tracker.
/// The test server acts as AniList.
final class TrackerTests: XCTestCase {
    private var app: XCUIApplication!
    private var server = ""

    override func setUpWithError() throws {
        continueAfterFailure = false
        server = ProcessInfo.processInfo.environment["SERVER_URL"] ?? ""
        guard !server.isEmpty else { throw XCTSkip("SERVER_URL is not set.") }
        _ = try? Data(contentsOf: URL(string: server + "/control/reset")!)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("asabunko-ui-\(UUID().uuidString)")
        app = XCUIApplication()
        app.launchEnvironment["ASABUNKO_ROOT"] = folder.appendingPathComponent("library").path
        app.launchEnvironment["ASABUNKO_TRACKER_BASE"] = server + "/trackers"
        app.launch()
    }

    func testSendsTheProgressOfABookToAniList() throws {
        app.saveSourceLine(server + "/aidoku/index.min.json")
        app.waitForInstalled(1)
        app.search("sunrise")
        let series = app.button(containing: "Aidoku Sunrise")
        XCTAssertTrue(series.waitForExistence(timeout: 15))
        series.tap()
        XCTAssertTrue(app.buttons["Add to the read list"].waitForExistence(timeout: 10))
        app.buttons["Add to the read list"].tap()

        app.tab("Settings").tap()
        if app.navigationBars["Sources"].exists { app.goBack() }
        app.tapAfterScroll(app.buttons["Trackers"], opens: app.textFields["AniList client ID"])
        signIn("AniList")
        signIn("MyAnimeList")
        shot("1 Signed in")

        // The link of the book. The sheet searches with the title of the book.
        app.tab("Library").tap()
        app.button(containing: "Aidoku Sunrise").press(forDuration: 1.2)
        app.buttons["Track"].tap()
        let hit = app.button(containing: "1 chapters")
        XCTAssertTrue(hit.waitForExistence(timeout: 15), "AniList has the title.")
        shot("2 Search")

        // AniList answers slowly. The user chooses the other tracker before the answer.
        let field = app.textFields["Title"]
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 20) + "sea\n")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Tracker'")).firstMatch.tap()
        app.buttons["MyAnimeList"].firstMatch.tap()
        XCTAssertTrue(app.button(containing: "Sunrise at Sea").waitForExistence(timeout: 5), "MyAnimeList has the title.")
        sleep(8)
        XCTAssertFalse(app.button(containing: "Sea of AniList").exists, "The late answer of AniList does not show under MyAnimeList.")
        shot("3 The other tracker")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Tracker'")).firstMatch.tap()
        app.buttons["AniList"].firstMatch.tap()
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5) + "sunrise\n")
        XCTAssertTrue(hit.waitForExistence(timeout: 15))
        hit.tap()

        // A finished book sends all of its chapters.
        app.button(containing: "Aidoku Sunrise").press(forDuration: 1.2)
        app.buttons["Mark as read"].tap()
        let sent = expectation(description: "AniList has the progress")
        poll(until: sent) { state in
            guard let entry = state["anilist"] as? [String: Any] else { return false }
            return entry["id"] as? Int == 101 && entry["progress"] as? Int == 1 && entry["status"] as? String == "COMPLETED"
        }
        wait(for: [sent], timeout: 15)

        // The user read more on another device. A new link of the book does not take that away.
        _ = try Data(contentsOf: URL(string: server + "/control/tracked?kind=anilist&id=101&progress=50&status=COMPLETED")!)
        app.button(containing: "Aidoku Sunrise").press(forDuration: 1.2)
        app.buttons["Track"].tap()
        XCTAssertTrue(hit.waitForExistence(timeout: 15))
        hit.tap()
        sleep(4)
        let state = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(string: server + "/trackers/state")!)) as? [String: Any]
        XCTAssertEqual((state?["anilist"] as? [String: Any])?["progress"] as? Int, 50, "AniList keeps the higher number.")
    }

    /// Signs in to a tracker on the screen Trackers. The Keychain of the simulator can keep a token of an older run.
    private func signIn(_ name: String) {
        let field = app.textFields["\(name) client ID"]
        app.reveal(field)
        if app.buttons["Sign out of \(name)"].exists { app.buttons["Sign out of \(name)"].tap() }
        if (field.value as? String ?? "").isEmpty || field.value as? String == "Client ID" {
            field.tap()
            field.typeText("test-client\n")
        }
        // A new simulator shows a tip of the keyboard one time.
        if app.buttons["Continue"].waitForExistence(timeout: 2) { app.buttons["Continue"].tap() }
        app.reveal(app.buttons["Sign in to \(name)"])
        app.buttons["Sign in to \(name)"].tap()
        // iOS asks before the sign-in page opens. That question is not part of the app.
        let proceed = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Continue"]
        if proceed.waitForExistence(timeout: 10) { proceed.tap() }
        XCTAssertTrue(app.buttons["Sign out of \(name)"].waitForExistence(timeout: 20), "The app keeps the token of the sign-in.")
    }

    /// Reads the state of the fake trackers until the check is true.
    private func poll(until done: XCTestExpectation, check: @escaping @Sendable ([String: Any]) -> Bool) {
        let url = URL(string: server + "/trackers/state")!
        Task.detached {
            for _ in 0..<30 {
                if let data = try? await URLSession.shared.data(from: url).0,
                   let state = try? JSONSerialization.jsonObject(with: data) as? [String: Any], check(state) {
                    done.fulfill()
                    return
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
