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

    @Test func findsWordsAndMovesThePageToThem() async throws {
        let page = await Page(Self.paragraphs(60))
        #expect(try await page.run("return window.asabunko.find('Line 50.')") as? Bool == true)
        #expect(try await page.run("return document.getElementById('p50').getBoundingClientRect().top < window.innerHeight") as? Bool == true)
        #expect(try await page.run("return window.asabunko.find('not in the chapter')") as? Bool == false)
    }
}
