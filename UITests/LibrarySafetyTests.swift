import XCTest

/// Starts the app with a library file that it cannot read. The app must not write over the file.
final class LibrarySafetyTests: XCTestCase {
    func testKeepsALibraryFileThatDoesNotLoad() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("asabunko-ui-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("library.json")
        let broken = Data(#"{"form":1,"books":[{"id":"not a book"}],"defaultMode":"rightToLeft"}"#.utf8)
        try broken.write(to: file)

        let app = XCUIApplication()
        app.launchEnvironment["ASABUNKO_ROOT"] = folder.path
        app.launch()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format: "label CONTAINS 'cannot be read'")).firstMatch.exists)
        alert.buttons["OK"].tap()

        // A change of the reading mode saves the library in a normal case.
        app.tab("Settings").tap()
        XCTAssertTrue(app.buttons["Start a new library"].waitForExistence(timeout: 5))
        let mode = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reading mode'")).firstMatch
        app.reveal(mode)
        mode.tap()
        app.buttons["Vertical scroll"].tap()
        sleep(2)
        XCTAssertEqual(try Data(contentsOf: file), broken, "The file stays as it was.")
        let copies = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("library.broken-") }
        XCTAssertEqual(copies.count, 1, "A copy of the file is next to it.")

        app.reveal(app.buttons["Start a new library"])
        app.buttons["Start a new library"].tap()
        app.buttons.matching(NSPredicate(format: "label == 'Start a new library'")).element(boundBy: 1).tap()
        sleep(2)
        XCTAssertNotEqual(try Data(contentsOf: file), broken, "A new library writes the file.")
        XCTAssertFalse(app.buttons["Start a new library"].exists)
    }

    /// A tap on a file starts the app. The app tells about the library, and then why it refuses the file.
    func testRefusesAFileWhileTheLibraryDoesNotLoad() throws {
        continueAfterFailure = false
        let library = try SeededLibrary()
        try Data("{ broken".utf8).write(to: library.root.appendingPathComponent("library.json"))
        let comic = library.root.deletingLastPathComponent().appendingPathComponent("New_Harbor.cbz")
        try StoredZip.write([("1.jpg", Data([0xFF, 0xD8, 0xFF, 0xD9]))], to: comic)
        let app = XCUIApplication()
        app.launchEnvironment["ASABUNKO_ROOT"] = library.root.path
        app.open(comic)
        for words in ["cannot be read", "did not import the file"] {
            let text = app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
            XCTAssertTrue(text.waitForExistence(timeout: 10), words)
            app.alerts.buttons["OK"].tap()
        }
        XCTAssertFalse(app.button(containing: "New Harbor").exists)
        XCTAssertFalse(FileManager.default.fileExists(atPath: library.root.appendingPathComponent("Books").path))
    }

    func testTellsAboutTheFileInTheLanguageOfTheDevice() throws {
        let library = try SeededLibrary()
        try Data("{ broken".utf8).write(to: library.root.appendingPathComponent("library.json"))
        let app = XCUIApplication()
        app.launchEnvironment["ASABUNKO_ROOT"] = library.root.path
        app.launchArguments += ["-AppleLanguages", "(zh-Hans-CN)", "-AppleLocale", "zh_CN"]
        app.launch()
        let text = app.alerts.firstMatch.staticTexts.matching(NSPredicate(format: "label CONTAINS '无法读取书库文件' AND label CONTAINS 'library.broken-'")).firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 10))
    }
}
