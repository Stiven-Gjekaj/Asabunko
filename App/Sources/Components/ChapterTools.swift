import AsaCore
import AVFoundation
import SwiftUI
import WebKit

/// The calls of the novel reader to the page of a chapter: the sentences for the speech, the search, and the marks.
/// The scripts are in ChapterPage.
@MainActor final class ChapterControl {
    weak var view: WKWebView?
    /// The place of a highlight that the user made from a selection.
    var onHighlight: ((ChapterPlace) -> Void)?

    private func call(_ script: String) async -> Any? {
        guard let view else { return nil }
        return try? await view.callAsyncJavaScript(script, arguments: [:], contentWorld: .defaultClient)
    }

    /// A value as JSON, which is also a value of a script.
    static func json(_ value: some Encodable) -> String {
        (try? JSONEncoder().encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "null"
    }

    func sentences() async -> [String] { await call("return window.asabunko.sentences()") as? [String] ?? [] }
    func markSentence(_ index: Int) async { _ = await call("window.asabunko.markSentence(\(index)); return true") }
    func clearSentence() async { _ = await call("window.asabunko.clear('asabunko-speech'); return true") }
    /// Moves the page to a place of its chapter.
    func go(_ place: ChapterPlace) async { _ = await call("window.asabunko.go(\(Self.json(place))); return true") }
    func showMarks(_ marks: [ChapterPlace]) async {
        _ = await call("window.asabunko.marks(\(Self.json(marks))); return true")
    }
    /// The words that the user selected, or nil.
    func selection() async -> ChapterPlace? {
        guard let place = await call("return window.asabunko.selection()") as? [String: Any], let words = place["words"] as? String else { return nil }
        return .words(words, start: place["start"] as? Int, part: place["part"] as? Double)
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
