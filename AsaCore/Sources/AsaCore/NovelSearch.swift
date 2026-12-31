import Foundation

/// Searches the chapters of a novel that are on the device, away from the main thread.
/// It keeps the text of each chapter, so that the next letter of a search does not read the files again.
public actor NovelSearch {
    /// The first place of the words in one chapter.
    public struct Match: Sendable, Equatable, Identifiable {
        public var chapter: Int
        /// The words as they are in the chapter.
        public var words: String
        /// The number of the UTF-16 units before the words with no white space, as in a ChapterPlace.
        public var start: Int
        public var before: String
        public var after: String
        public var id: Int { chapter }
        public var snippet: String { "\u{2026}" + before + words + after + "\u{2026}" }
    }

    private let folder: URL
    private let chapters: [Novel.Chapter]
    private var texts: [Int: String] = [:]

    public init(folder: URL, chapters: [Novel.Chapter]) {
        self.folder = folder
        self.chapters = chapters
    }

    /// The chapters that have the words, and the number of the chapters that are not on the device.
    /// The search stops with a CancellationError when its task is cancelled.
    public func find(_ words: String, limit: Int = 100) throws -> (matches: [Match], missing: Int) {
        var matches: [Match] = [], missing = 0
        for index in chapters.indices {
            try Task.checkCancellation()
            guard let text = text(index) else { missing += 1; continue }
            guard let range = text.range(of: words, options: [.caseInsensitive, .diacriticInsensitive]) else { continue }
            matches.append(Match(
                chapter: index, words: String(text[range]),
                start: text[..<range.lowerBound].unicodeScalars.reduce(0) { $0 + ($1.properties.isWhitespace ? 0 : UTF16.width($1)) },
                before: String(text[..<range.lowerBound].suffix(40)), after: String(text[range.upperBound...].prefix(60))
            ))
            if matches.count >= limit { break }
        }
        return (matches, missing)
    }

    private func text(_ index: Int) -> String? {
        if let text = texts[index] { return text }
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(chapters[index].path)) else { return nil }
        let text = ChapterText.plain(TextDecoding.decodeMarkup(data))
        texts[index] = text
        return text
    }
}
