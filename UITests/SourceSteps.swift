import XCTest

extension XCTestCase {
    /// Keeps a picture of the app in the result of the test.
    func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIApplication().screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

/// The steps that many tests share: the source list in Settings, and the search.
extension XCUIApplication {
    /// The button of a tab. An iPad and an iPhone Duo show the tabs outside a tab bar, so the search is for the button.
    func tab(_ name: String) -> XCUIElement { buttons[name].firstMatch }

    /// The part of the screen that holds the tabs, or a null frame when a reader covers them.
    func tabsFrame(_ names: [String]) -> CGRect {
        if tabBars.firstMatch.exists { return tabBars.firstMatch.frame }
        return names.map { tab($0) }.filter { $0.exists }.reduce(CGRect.null) { $0.union($1.frame) }
    }

    /// Goes back one screen. A folded iPhone Duo shows the back button outside the navigation bar.
    func goBack(file: StaticString = #filePath, line: UInt = #line) {
        let inBar = navigationBars.buttons.firstMatch, outside = buttons["BackButton"].firstMatch
        XCTAssertTrue(outside.waitForExistence(timeout: 5) || inBar.exists, "The screen has a back button.", file: file, line: line)
        if outside.exists { outside.tap() } else { inBar.tap() }
    }

    /// Saves the source list. The keyboard can cover the button, so it goes away first.
    func saveSourceList(done: String = "Done", save: String = "Save") {
        if buttons[done].firstMatch.exists { buttons[done].firstMatch.tap() }
        // A swipe in the text box moves only its text, so the drag starts above the box.
        for _ in 0..<4 where !buttons[save].isHittable {
            coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.25)).press(forDuration: 0.05, thenDragTo: coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0)))
        }
        buttons[save].tap()
    }

    /// Opens Settings, Sources, and saves one line in the source list. The Sources page stays open.
    func saveSourceLine(_ line: String) {
        tab("Settings").tap()
        let sources = buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sources'")).firstMatch
        XCTAssertTrue(sources.waitForExistence(timeout: 5))
        sources.tap()
        buttons["Add sources"].tap()
        let box = textViews["Source list"]
        XCTAssertTrue(box.waitForExistence(timeout: 5))
        // A tap while the page still moves gives no keyboard, so the test taps again.
        for _ in 0..<3 {
            box.tap()
            if keyboards.firstMatch.waitForExistence(timeout: 3) { break }
        }
        box.typeText(line)
        saveSourceList()
        goBack()
    }

    /// Waits until the Sources page shows the number of installed sources.
    func waitForInstalled(_ count: Int, file: StaticString = #filePath, line: UInt = #line) {
        let header = staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Installed (\(count))")).firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 20), "The sources of the list install with no question.", file: file, line: line)
    }

    /// Searches all sources in the Search tab.
    func search(_ text: String) {
        tab("Search").tap()
        let field = textFields["Search titles"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(text + "\n")
    }

    /// Scrolls until the element is on the screen. A list loads its rows only when they come near the screen.
    func reveal(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        for up in [true, false] {
            for _ in 0..<8 where !(element.exists && element.isHittable) {
                if up { swipeUp() } else { swipeDown() }
            }
        }
        XCTAssertTrue(element.exists && element.isHittable, "The element is on the screen.", file: file, line: line)
    }

    /// Taps a row of a list after a scroll. A tap while the list still moves only stops the list, so the
    /// tap goes again when the next screen did not open.
    func tapAfterScroll(_ element: XCUIElement, opens next: XCUIElement) {
        reveal(element)
        element.tap()
        if !next.waitForExistence(timeout: 3) { element.tap() }
        XCTAssertTrue(next.waitForExistence(timeout: 5), "The row opens its screen.")
    }

    /// A button with a label that holds the text.
    func button(containing text: String) -> XCUIElement {
        buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }
}
