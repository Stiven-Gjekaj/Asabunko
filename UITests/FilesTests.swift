import UIKit
import XCTest

/// A book goes out with the share sheet into the Files app, and comes back from Files with the import.
final class FilesTests: XCTestCase {
    private var app: XCUIApplication!
    private var folder: URL!

    override func setUpWithError() throws {
        continueAfterFailure = false
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("asabunko-ui-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        app = XCUIApplication()
        app.launchEnvironment["ASABUNKO_ROOT"] = folder.appendingPathComponent("library").path
        app.launch()
    }

    func testSharesABookToFilesAndOpensItFromFiles() throws {
        try shareAndImport(named: "Paper Lantern", as: "cbz") { _ in (1...3).map { ("\($0).jpg", Self.page($0)) } }
    }

    func testSharesAnEPUBToFilesAndOpensItFromFiles() throws {
        try shareAndImport(named: "Paper Moon", as: "epub", files: Self.epub)
    }

    private func shareAndImport(named start: String, as kind: String, files: (_ title: String) -> [(String, Data)]) throws {
        XCTAssertTrue(app.staticTexts["Your shelf is empty"].waitForExistence(timeout: 10))
        // Each run has its own name, so Files has no file of an older run with the same name.
        let name = "\(start) \(Int.random(in: 1000...9999))"
        let source = folder.appendingPathComponent(name.replacingOccurrences(of: " ", with: "_") + "." + kind)
        try StoredZip.write(files(name), to: source)
        app.open(source)
        let book = app.button(containing: name)
        XCTAssertTrue(book.waitForExistence(timeout: 30))

        // The share sheet saves the CBZ of the book in Files, on the device.
        book.press(forDuration: 1.2)
        app.buttons["Share the file"].tap()
        let save = app.cells.matching(NSPredicate(format: "label CONTAINS 'Save to Files'")).firstMatch
        if !save.waitForExistence(timeout: 10) { app.swipeUp() }
        XCTAssertTrue(save.waitForExistence(timeout: 5), "The share sheet can save the file.")
        shot("1 Share sheet")
        save.tap()
        let device = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'On My'")).firstMatch
        if device.waitForExistence(timeout: 5) { device.tap() }
        let done = app.buttons["Save"]
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        // A tap while the sheet still moves does nothing, so the test taps again while the sheet stays.
        sleep(1)
        done.tap()
        if done.waitForExistence(timeout: 3), done.isHittable { done.tap() }
        XCTAssertTrue(done.waitForNonExistence(timeout: 10), "The sheet of Files closes after the save.")

        // The book leaves the library, and the import gets it back from Files.
        XCTAssertTrue(book.waitForExistence(timeout: 10))
        // A hold while the sheet of Files closes opens no menu, so the test holds again.
        let delete = app.buttons["Delete"]
        sleep(1)
        book.press(forDuration: 1.2)
        if !delete.waitForExistence(timeout: 3) { book.press(forDuration: 1.2) }
        delete.tap()
        app.buttons.matching(NSPredicate(format: "label == 'Delete'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Your shelf is empty"].waitForExistence(timeout: 10))
        app.buttons["Import"].tap()
        // The picker can open in the last folder, where the file is already.
        let file = app.cells.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        if !file.waitForExistence(timeout: 4) {
            let browse = app.buttons["Browse"]
            if browse.waitForExistence(timeout: 5) { browse.tap() }
            // The device is a button or a row of the list of locations.
            let row = app.cells.matching(NSPredicate(format: "label BEGINSWITH 'On My'")).firstMatch
            if device.waitForExistence(timeout: 5) { device.tap() } else if row.exists { row.tap() }
        }
        XCTAssertTrue(file.waitForExistence(timeout: 10), "Files shows the saved book.")
        shot("2 Files")
        file.tap()
        if app.buttons["Open"].waitForExistence(timeout: 2) { app.buttons["Open"].tap() }
        XCTAssertTrue(book.waitForExistence(timeout: 30), "The book from Files is in the library.")
    }

    /// An EPUB with one chapter.
    private static func epub(_ title: String) -> [(String, Data)] {
        [
            ("mimetype", "application/epub+zip"),
            ("META-INF/container.xml", """
            <?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>
            <rootfile full-path="content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>
            """),
            ("content.opf", """
            <?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0">
            <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>\(title)</dc:title></metadata>
            <manifest><item id="a" href="a.xhtml" media-type="application/xhtml+xml"/></manifest>
            <spine><itemref idref="a"/></spine></package>
            """),
            ("a.xhtml", "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><p>The moon is paper.</p></body></html>"),
        ].map { ($0.0, Data($0.1.utf8)) }
    }

    private static func page(_ number: Int) -> Data {
        let size = CGSize(width: 600, height: 900)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor(hue: CGFloat(number) / 5, saturation: 0.4, brightness: 0.9, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        return image.jpegData(compressionQuality: 0.7)!
    }
}
