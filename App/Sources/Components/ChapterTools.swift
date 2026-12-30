import AVFoundation
import SwiftUI
import WebKit

/// The calls of the novel reader to the page of a chapter: the sentences for the speech, the search, and the marks.
/// The scripts are in ChapterPage.
@MainActor final class ChapterControl {
    weak var view: WKWebView?
    /// The words of a highlight that the user made from a selection, with the place of the selection.
    var onHighlight: ((String, Double) -> Void)?

    private func call(_ script: String) async -> Any? {
        guard let view else { return nil }
        return try? await view.callAsyncJavaScript(script, arguments: [:], contentWorld: .defaultClient)
    }

    private static func quoted(_ text: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [text])) ?? Data("[\"\"]".utf8)
        return String(String(decoding: data, as: UTF8.self).dropFirst().dropLast())
    }

    func sentences() async -> [String] { await call("return window.asabunko.sentences()") as? [String] ?? [] }
    func markSentence(_ index: Int) async { _ = await call("window.asabunko.markSentence(\(index)); return true") }
    func clearSentence() async { _ = await call("window.asabunko.clear('asabunko-speech'); return true") }
    /// Shows the first place of the words in the chapter. It gives false when the chapter does not have them.
    func find(_ words: String) async -> Bool { await call("return window.asabunko.find(\(Self.quoted(words)))") as? Bool ?? false }
    func showMarks(_ texts: [String]) async {
        let list = String(decoding: (try? JSONSerialization.data(withJSONObject: texts)) ?? Data("[]".utf8), as: UTF8.self)
        _ = await call("window.asabunko.marks(\(list)); return true")
    }
    /// The words that the user selected, or nil.
    func selection() async -> String? {
        let text = await call("return window.asabunko.selection()") as? String
        return text?.isEmpty == false ? text : nil
    }
    /// The first words at the top of the screen, for the title of a bookmark.
    func visibleText() async -> String { await call("return window.asabunko.visible()") as? String ?? "" }
}

/// A web view of a chapter with "Highlight" in the menu of a selection.
final class ChapterWebView: WKWebView {
    var onHighlight: (() -> Void)?

    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        let highlight = UIAction(title: String(localized: "Highlight"), image: UIImage(systemName: "highlighter")) { [weak self] _ in self?.onHighlight?() }
        builder.insertChild(UIMenu(title: "", options: .displayInline, children: [highlight]), atStartOfMenu: .standardEdit)
    }
}

/// Reads the sentences of a chapter aloud, one at a time. The reader shows the sentence that it reads.
@MainActor final class Speaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var speaking = false
    @Published private(set) var index = 0
    @Published private(set) var count = 0
    private let synthesizer = AVSpeechSynthesizer()
    private var sentences: [String] = []
    private var language: String?
    var onSentence: ((Int) -> Void)?
    var onEnd: (() -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func start(_ sentences: [String], language: String? = nil) {
        stop()
        self.sentences = sentences
        self.language = language
        count = sentences.count
        guard !sentences.isEmpty else { onEnd?(); return }
        speaking = true
        speak(0)
    }

    func stop() {
        speaking = false
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func speak(_ index: Int) {
        self.index = index
        onSentence?(index)
        let utterance = AVSpeechUtterance(string: sentences[index])
        utterance.voice = AVSpeechSynthesisVoice(language: language)
        synthesizer.speak(utterance)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard self.speaking else { return }
            if self.index + 1 < self.sentences.count { self.speak(self.index + 1) } else { self.speaking = false; self.onEnd?() }
        }
    }
}
