import AsaCore
import SwiftUI
import WebKit

/// One chapter of a novel in a web view. The scripts of the book do not run.
/// The scripts of the app run in their own world: they apply the style, keep the place, and report taps.
struct ChapterView: UIViewRepresentable {
    let file: URL
    let folder: URL
    /// True for a chapter of a source, whose images can be on a server. A book from a file asks no server.
    let online: Bool
    let css: String
    /// The place to go to when the chapter opens.
    let place: ChapterPlace
    let onPosition: (Double) -> Void
    let onTap: () -> Void
    /// A link to a file of the book, which can be the open chapter.
    let onLink: (URL) -> Void
    /// The calls of the reader to the page, for the speech, the search, and the marks.
    var control: ChapterControl?
    /// The page loaded and has its style.
    var onReady: () -> Void = {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let controller = configuration.userContentController
        controller.add(context.coordinator, contentWorld: .defaultClient, name: "reader")
        for script in [ChapterPage.tools, ChapterPage.reports] {
            controller.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        }
        let view = ChapterWebView(frame: .zero, configuration: configuration)
        control?.view = view
        view.onHighlight = { [weak control] in
            Task { @MainActor in
                guard let control, let place = await control.selection() else { return }
                control.onHighlight?(place)
            }
        }
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.scrollView.contentInsetAdjustmentBehavior = .never
        let coordinator = context.coordinator
        if online {
            coordinator.load(in: view)
        } else {
            WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "book", encodedContentRuleList: ChapterPage.noServer) { [weak view] rules, _ in
                guard let view else { return }
                if let rules { controller.add(rules) }
                coordinator.load(in: view)
            }
        }
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        let old = context.coordinator.parent
        context.coordinator.parent = self
        if old.file != file {
            context.coordinator.load(in: view)
        } else if old.css != css {
            context.coordinator.applyStyle(in: view, keepPlace: true)
        }
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeAllScriptMessageHandlers()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: ChapterView

        init(_ parent: ChapterView) { self.parent = parent }

        func load(in view: WKWebView) {
            view.alpha = 0
            view.loadFileURL(parent.file, allowingReadAccessTo: parent.folder)
        }

        func applyStyle(in view: WKWebView, keepPlace: Bool) {
            let go = keepPlace ? "" : "window.asabunko.go(\(ChapterControl.json(parent.place)));"
            let js = "window.asabunko.applyStyle(\(ChapterControl.json(parent.css + ChapterPage.css))); \(go) true"
            view.evaluateJavaScript(js, in: nil, in: .defaultClient) { [weak self] _ in
                UIView.animate(withDuration: 0.2) { view.alpha = 1 }
                if !keepPlace { self?.parent.onReady() }
            }
        }

        func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
            applyStyle(in: view, keepPlace: false)
        }

        func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            guard action.navigationType == .linkActivated, let url = action.request.url else {
                // A frame of a chapter can name a page of a server. That page does not load.
                decisionHandler(["http", "https"].contains(action.request.url?.scheme?.lowercased()) ? .cancel : .allow)
                return
            }
            decisionHandler(.cancel)
            if url.isFileURL {
                parent.onLink(url)
            } else if url.scheme == "http" || url.scheme == "https" {
                UIApplication.shared.open(url)
            }
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any] else { return }
            if let position = body["position"] as? Double { parent.onPosition(position) }
            if body["tap"] != nil { parent.onTap() }
        }
    }
}
