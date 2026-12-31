import Foundation
import Testing
@testable import AsaCore

@Suite struct NovelSearchTests {
    private func novel(_ chapters: [String?]) throws -> NovelSearch {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("search-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (index, body) in chapters.enumerated() {
            if let body { try Data("<html><head><style>margin-top</style></head><body>\(body)</body></html>".utf8).write(to: folder.appendingPathComponent("\(index).html")) }
        }
        return NovelSearch(folder: folder, chapters: chapters.indices.map { Novel.Chapter(title: nil, path: "\($0).html") })
    }

    @Test func findsTheChaptersOfTheWords() async throws {
        let search = try novel(["<p>Nothing here.</p>", "<p>The first line.</p><p>A <b>L</b>antern shines.</p>", nil, "<p>lantern</p>"])
        let found = try await search.find("LANTERN")
        #expect(found.matches.map(\.chapter) == [1, 3])
        #expect(found.matches.first?.words == "Lantern")
        #expect(found.matches.first?.start == "Thefirstline.A".count)
        #expect(found.matches.first?.snippet == "\u{2026}The first line. A Lantern shines.\u{2026}")
        #expect(found.missing == 1)
        #expect(try await search.find("margin-top").matches.isEmpty)
        #expect(try await search.find("lantern", limit: 1).matches.count == 1)
    }

    @Test func readsTheEncodingThatTheChapterNames() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("search-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let greek = try #require(TextDecoding.encoding(named: "iso-8859-7"))
        let html = "<html><head><meta charset=\"iso-8859-7\"></head><body><p>\u{3A4}\u{3BF} \u{3C6}\u{3B1}\u{3BD}\u{3AC}\u{3C1}\u{3B9}</p></body></html>"
        try #require(html.data(using: greek)).write(to: folder.appendingPathComponent("a.html"))
        let search = NovelSearch(folder: folder, chapters: [.init(title: nil, path: "a.html")])
        #expect(try await search.find("\u{3C6}\u{3B1}\u{3BD}\u{3AC}\u{3C1}\u{3B9}").matches.count == 1)
    }

    @Test func stopsWhenANewLetterCancelsIt() async throws {
        let search = try novel(["<p>Lantern</p>"])
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await search.find("lantern").matches.count
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
