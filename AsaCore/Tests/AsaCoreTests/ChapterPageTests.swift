import Foundation
import Testing
import WebKit
@testable import AsaCore

/// Runs the scripts of a chapter in a web view with no window.
@Suite @MainActor struct ChapterPageTests {
    /// A page of a chapter with the scripts of the app, in the size of a phone.
    private final class Page: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let view: WKWebView
        private var loaded: CheckedContinuation<Void, Never>?

        init(_ html: String) async {
            view = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
            super.init()
            let controller = view.configuration.userContentController
            controller.add(self, contentWorld: .defaultClient, name: "reader")
            for script in [ChapterPage.tools, ChapterPage.reports] {
                controller.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
            }
            view.navigationDelegate = self
            await withCheckedContinuation { loaded = $0; view.loadHTMLString(html, baseURL: nil) }
        }

        func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) { loaded?.resume(); loaded = nil }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {}

        func run(_ script: String) async throws -> Any? {
            try await view.callAsyncJavaScript(script, arguments: [:], contentWorld: .defaultClient)
        }
    }

    private static func paragraphs(_ count: Int, style: String = "") -> String {
        let body = (1...count).map { "<p id=\"p\($0)\">Line \($0). A quiet line of the morning that is long enough for two lines.</p>" }.joined()
        return "<html><head><style>\(style)</style></head><body>\(body)</body></html>"
    }

    private func place(_ page: Page) async throws -> Double { try #require(try await page.run("return window.asabunko.place()") as? Double) }

    @Test(arguments: ["", "html { writing-mode: vertical-rl; }", "body { writing-mode: vertical-rl; }", "html { writing-mode: vertical-lr; }"])
    func keepsThePlaceInEachWritingMode(style: String) async throws {
        let page = await Page(Self.paragraphs(60, style: style))
        #expect(try await place(page) == 0, "The chapter opens at its start.")
        _ = try await page.run("window.asabunko.go({ part: 0.5 })")
        #expect(abs(try await place(page) - 0.5) < 0.02)
        #expect((try await page.run("return window.asabunko.visible()") as? String)?.hasPrefix("Line 1.") == false)
        // Larger text makes the chapter longer, and the place stays at the same part.
        _ = try await page.run("window.asabunko.applyStyle('body { font-size: 30px }')")
        #expect(abs(try await place(page) - 0.5) < 0.02)
        try await go(.words("line 50."), in: page)
        let shows = "const r = document.getElementById('p50').getBoundingClientRect(); return r.right > 0 && r.left < innerWidth && r.bottom > 0 && r.top < innerHeight"
        #expect(try await page.run(shows) as? Bool == true)
        _ = try await page.run("window.asabunko.go({ part: 1 })")
        #expect(try await place(page) > 0.98)
    }

    @Test func aStyleThatMakesAShortChapterLongKeepsItsStart() async throws {
        let page = await Page(Self.paragraphs(2))
        #expect(try await place(page) == 1, "The chapter fits the screen.")
        _ = try await page.run("window.asabunko.applyStyle('p { height: 900px }')")
        #expect(try await place(page) == 0)
    }

    private func go(_ place: ChapterPlace, in page: Page) async throws {
        _ = try await page.run("window.asabunko.go(\(String(decoding: JSONEncoder().encode(place), as: UTF8.self)))")
    }

    @Test func goesToAPartOrToWords() async throws {
        let page = await Page(Self.paragraphs(60))
        try await go(.part(0.8), in: page)
        #expect(abs(try await place(page) - 0.8) < 0.02)
        try await go(.words("not in the chapter"), in: page)
        #expect(abs(try await place(page) - 0.8) < 0.02, "With no place to go to, the page stays.")
        try await go(.words("not in the chapter", part: 0.3), in: page)
        #expect(abs(try await place(page) - 0.3) < 0.02)
        try await go(.words("Line 5.", part: 0.9), in: page)
        #expect(try await place(page) < 0.2, "The words win over the part.")
    }

    @Test func goesToAnElement() async throws {
        let text = Self.paragraphs(60).replacingOccurrences(of: "<p id=\"p40\">", with: "<a name=\"it's 40\"></a><p id=\"p40\">")
        let page = await Page(text)
        try await go(.element("p50"), in: page)
        #expect(try await page.run("const r = document.getElementById('p50').getBoundingClientRect(); return r.top > 0 && r.bottom < innerHeight") as? Bool == true)
        try await go(.element("it's 40"), in: page)
        #expect(try await page.run("const r = document.getElementById('p40').getBoundingClientRect(); return r.top > 0 && r.bottom < innerHeight") as? Bool == true)
        let before = try await place(page)
        try await go(.element("not in the chapter"), in: page)
        #expect(try await place(page) == before)
    }

    /// The text that has the color of the marks, with the ID of the paragraph where each mark starts.
    private func marked(_ page: Page) async throws -> [String] {
        try #require(try await page.run("return Array.from(CSS.highlights.get('asabunko-marks') || [], (r) => r.startContainer.parentElement.closest('p').id + ': ' + r.toString())") as? [String])
    }

    @Test func marksWordsOverTwoParagraphs() async throws {
        let page = await Page("<body><p id=\"a\">Alpha first part.</p><p id=\"b\">Alpha sec\u{ad}ond part.</p></body>")
        _ = try await page.run("window.asabunko.marks([{ words: 'first part.\\n\\nAlpha second part.' }, { words: 'not in the chapter' }])")
        #expect(try await marked(page) == ["a: first part.Alpha sec\u{ad}ond part."])
    }

    @Test func marksTheWordsThatTheUserSelected() async throws {
        let page = await Page("<body><p id=\"a\">Lantern in the window.</p>\n<p id=\"b\">Quiet street.</p>\n<p id=\"c\">The <b>Lantern</b> on the boat.</p></body>")
        #expect(try await page.run("return window.asabunko.selection()") as? [String: Any] == nil)
        _ = try await page.run("const word = document.querySelector('b').firstChild; window.getSelection().setBaseAndExtent(word, 0, word, 7)")
        let selected = try #require(try await page.run("return window.asabunko.selection()") as? [String: Any])
        #expect(selected["words"] as? String == "Lantern")
        #expect(selected["start"] as? Int == "Lanterninthewindow.Quietstreet.The".count)
        _ = try await page.run("window.asabunko.marks([window.asabunko.selection()])")
        #expect(try await marked(page) == ["c: Lantern"])
        // A mark of an older version has no start.
        _ = try await page.run("window.asabunko.marks([{ words: 'Lantern' }])")
        #expect(try await marked(page) == ["a: Lantern"])
    }

    @Test func theRulesOfABookFromAFileCompile() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try #require(WKContentRuleListStore(url: folder))
        #expect(try await store.compileContentRuleList(forIdentifier: "book", encodedContentRuleList: ChapterPage.noServer) != nil)
    }
}
