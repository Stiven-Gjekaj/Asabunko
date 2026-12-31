import UIKit
import XCTest

/// Reads a book, then puts the Continue reading widget on the Home Screen. The widget shows the book.
final class WidgetTests: XCTestCase {
    func testShowsTheBookThatTheUserReadsInTheWidget() throws {
        continueAfterFailure = false
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("asabunko-ui-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let app = XCUIApplication()
        app.launchEnvironment["ASABUNKO_ROOT"] = folder.appendingPathComponent("library").path
        app.launch()
        let file = folder.appendingPathComponent("Widget_Harbor.cbz")
        try StoredZip.write((1...3).map { ("\($0).jpg", Self.page($0)) }, to: file)
        app.open(file)
        let book = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Widget Harbor'")).firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 30))
        book.tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 10))
        app.buttons["Close"].tap()
        sleep(2)

        // The Home Screen: hold an empty place, then add the widget of Asabunko.
        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let existing = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Widget Harbor'")).firstMatch
        if !existing.waitForExistence(timeout: 3) {
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 1.5)
            // The edit button at the top left has only an icon.
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.19, dy: 0.037)).tap()
            let add = springboard.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).firstMatch
            XCTAssertTrue(add.waitForExistence(timeout: 5), "The Home Screen can add a widget.")
            add.tap()
            let entry = springboard.staticTexts["Asabunko"].firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 10), "The widget of Asabunko is in the gallery.")
            entry.tap()
            let confirm = springboard.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).firstMatch
            XCTAssertTrue(confirm.waitForExistence(timeout: 5))
            confirm.tap()
            sleep(3)
            XCUIDevice.shared.press(.home)
        }
        XCTAssertTrue(existing.waitForExistence(timeout: 15), "The widget shows the book.")
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "Widget"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private static func page(_ number: Int) -> Data {
        let size = CGSize(width: 600, height: 900)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor(hue: CGFloat(number) / 6, saturation: 0.35, brightness: 0.9, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        return image.jpegData(compressionQuality: 0.7)!
    }

    /// The save that waits updates the widget too. The app goes to the background before that save.
    func testTheWidgetGetsThePageThatTheUserLeft() throws {
        continueAfterFailure = false
        let library = try SeededLibrary(), id = UUID()
        try library.comic(id, Array(repeating: CGSize(width: 600, height: 900), count: 9))
        let folder = library.root.appendingPathComponent("Books/\(id.uuidString)")
        try FileManager.default.copyItem(at: folder.appendingPathComponent("0001.jpg"), to: folder.appendingPathComponent("cover.jpg"))
        try library.write([library.book(id, "Shelf Harbor", format: "comic", count: 9)])
        let app = XCUIApplication()
        app.launchEnvironment["ASABUNKO_ROOT"] = library.root.path
        app.launchArguments += ["-reader.taps", "edges", "-reading.private", "NO"]
        app.launch()
        let tile = app.button(containing: "Shelf Harbor")
        XCTAssertTrue(tile.waitForExistence(timeout: 20))
        tile.tap()
        XCTAssertTrue(app.staticTexts["1 of 9"].waitForExistence(timeout: 10))
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5))
        edge.tap()
        sleep(2)
        edge.tap()
        XCUIDevice.shared.press(.home)
        sleep(3)
        let page = try XCTUnwrap(library.savedBook(id)["page"] as? Int)
        XCTAssertGreaterThan(page, 0)
        XCTAssertEqual(try shelfPlace(of: id), "Page \(page + 1) of 9")
        XCTAssertFalse(try shelfFiles("\(id.uuidString).jpg").isEmpty, "The widget has the cover of the book.")

        // The cover goes with its book.
        app.activate()
        app.buttons["Close"].tap()
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.press(forDuration: 1.2)
        app.buttons["Delete"].firstMatch.tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label == 'Delete'")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        sleep(3)
        XCTAssertNil(try shelfPlace(of: id))
        XCTAssertTrue(try shelfFiles("\(id.uuidString).jpg").isEmpty, "The cover of a deleted book leaves the widget.")
    }

    /// The place of the book in the file of the widget.
    private func shelfPlace(of id: UUID) throws -> String? {
        for file in try shelfFiles("shelf.json") {
            guard let shelf = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any], let items = shelf["items"] as? [[String: Any]],
                  let item = items.first(where: { $0["id"] as? String == id.uuidString }) else { continue }
            return item["place"] as? String
        }
        return nil
    }

    /// The files with this name in the shelf of the widget, from the App Group of the app in this simulator.
    private func shelfFiles(_ name: String) throws -> [URL] {
        var data = URL(fileURLWithPath: NSHomeDirectory())
        while data.lastPathComponent != "Containers", data.path != "/" { data.deleteLastPathComponent() }
        return try FileManager.default.contentsOfDirectory(at: data.appendingPathComponent("Shared/AppGroup"), includingPropertiesForKeys: nil)
            .map { $0.appendingPathComponent("Shelf/\(name)") }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }
}
