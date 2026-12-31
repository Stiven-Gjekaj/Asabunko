import Foundation
import Testing
import WAT
@testable import AsaCore

/// Bytes as the text of a data segment in WAT.
private func wat(_ data: Data) -> String { data.map { String(format: "\\%02x", $0) }.joined() }

/// A result buffer of aidoku-rs: the total length, the capacity, and the postcard data.
private func buffer(_ write: (inout PostcardWriter) -> Void) -> Data {
    var w = PostcardWriter()
    write(&w)
    var total = Int32(w.data.count + 8).littleEndian
    return Data(bytes: &total, count: 4) + Data(count: 4) + w.data
}

/// A list of pages. Each item writes its content, and the list adds the fields that each page has.
private func pageList(_ contents: [(inout PostcardWriter) -> Void]) -> Data {
    buffer { w in w.list(contents) { w, write in write(&w); w.u8(0); w.bool(false); w.u8(0) } }
}

private func urlPage(_ url: String) -> (inout PostcardWriter) -> Void { { $0.unsigned(0); $0.string(url); $0.u8(0) } }
private func textPage(_ text: String) -> (inout PostcardWriter) -> Void { { $0.unsigned(1); $0.string(text) } }
private func zipPage(_ url: String, _ path: String) -> (inout PostcardWriter) -> Void { { $0.unsigned(3); $0.string(url); $0.string(path) } }

private func manga(_ key: String = "a", chapters: [Aidoku.Chapter]? = nil) -> Data {
    buffer { w in
        var manga = Aidoku.Manga(key: key, title: key)
        manga.chapters = chapters
        manga.write(&w)
    }
}

/// The exports of a source with fixed details and a fixed list of pages.
private func fixedPages(_ list: Data) -> String {
    """
    (data (i32.const 1024) "\(wat(list))")
    (data (i32.const 2048) "\(wat(manga()))")
    (func (export "get_manga_update") (param i32 i32 i32) (result i32) (i32.const 2048))
    (func (export "get_page_list") (param i32 i32) (result i32) (i32.const 1024))
    """
}

private let netImports = """
(import "net" "init" (func $init (param i32) (result i32)))
(import "net" "set_url" (func $url (param i32 i32 i32) (result i32)))
(import "net" "set_body" (func $body (param i32 i32 i32) (result i32)))
(import "net" "set_timeout" (func $timeout (param i32 f64) (result i32)))
(import "net" "send" (func $send (param i32) (result i32)))
(import "env" "sleep" (func $sleep (param i32)))
"""

private func answer(_ data: Data) -> Fetcher {
    { request in (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!) }
}

/// A source from the exports of a small module in WAT.
private func makeSource(_ body: String, imports: String = "", id: String = UUID().uuidString, url: String = "https://site.test",
                        fetcher: @escaping Fetcher = answer(Data())) throws -> AidokuSource {
    let module = """
    (module
      (import "std" "read_buffer" (func $read (param i32 i32 i32) (result i32)))
      \(imports)
      (memory (export "memory") 1)
      (func (export "start"))
      (func (export "free_result") (param i32))
      \(body))
    """
    let file = try temporaryFolder().appendingPathComponent("x.aix")
    let manifest = #"{"info":{"id":"x","name":"X","url":"\#(url)","languages":["en"]}}"#
    try writeArchive(.zip, to: file, files: [("Payload/main.wasm", Data(try wat2wasm(module))), ("Payload/source.json", Data(manifest.utf8))])
    let info = SourceInfo(id: id, name: id, language: "en", version: "1", icon: nil, code: URL(string: "https://x.test/a")!, novels: false)
    return try AidokuSource(info: info, package: file, settings: nil, fetcher: fetcher)
}

private let chapterOne = OnlineChapter(id: "1", title: "One")
private let seriesA = OnlineSeries(id: "a", title: "A")

private func pages(of source: AidokuSource, chapter: OnlineChapter = chapterOne) async throws -> [URLRequest] {
    guard case let .pages(pages) = try await source.content(of: chapter, in: seriesA) else { return [] }
    return pages
}

/// A source from a module in WAT, with its network and its settings.
@Suite struct AidokuSourceTests {
    @Test func givesNoNumberToAChapterWhoseNumberIsNotFinite() async throws {
        let list = [Aidoku.Chapter(key: "2", chapterNumber: 2.5), Aidoku.Chapter(key: "1", chapterNumber: .infinity)]
        let source = try makeSource("""
        (data (i32.const 2048) "\(wat(manga(chapters: list)))")
        (func (export "get_manga_update") (param i32 i32 i32) (result i32) (i32.const 2048))
        """)
        #expect(try await source.details(of: seriesA).chapters.map(\.number) == [nil, 2.5])
    }

    /// Two series have the chapter "1", with another title in each. get_page_list gives one page, and the last
    /// letter of its URL is the first letter of the title of the chapter that it got.
    @Test func keepsTheChaptersOfTwoSeriesApart() async throws {
        let list = pageList([urlPage("https://x.test/_")])
        let letter = 4096 + 8 + 1 + 1 + 1 + "https://x.test/".count
        let source = try makeSource("""
        (data (i32.const 1024) "\(wat(manga("a", chapters: [Aidoku.Chapter(key: "1", title: "A")])))")
        (data (i32.const 2048) "\(wat(manga("b", chapters: [Aidoku.Chapter(key: "1", title: "B")])))")
        (data (i32.const 4096) "\(wat(list))")
        (func (export "get_manga_update") (param $m i32) (param i32 i32) (result i32)
          (drop (call $read (local.get $m) (i32.const 512) (i32.const 2)))
          (if (result i32) (i32.eq (i32.load8_u (i32.const 513)) (i32.const 97)) (then (i32.const 1024)) (else (i32.const 2048))))
        (func (export "get_page_list") (param i32) (param $c i32) (result i32)
          (drop (call $read (local.get $c) (i32.const 512) (i32.const 5)))
          (i32.store8 (i32.const \(letter)) (i32.load8_u (i32.const 516)))
          (i32.const 4096))
        """)
        _ = try await source.details(of: seriesA)
        _ = try await source.details(of: OnlineSeries(id: "b", title: "B"))
        #expect(try await pages(of: source).map { $0.url?.absoluteString } == ["https://x.test/A"])
    }

    /// The source gives the series "a" when the app asks for the series "old".
    @Test func findsTheChapterOfASeriesThatChangedItsKey() async throws {
        let list = pageList([urlPage("https://x.test/_")])
        let letter = 4096 + 8 + 1 + 1 + 1 + "https://x.test/".count
        let source = try makeSource("""
        (data (i32.const 1024) "\(wat(manga("a", chapters: [Aidoku.Chapter(key: "1", title: "A")])))")
        (data (i32.const 4096) "\(wat(list))")
        (func (export "get_manga_update") (param i32 i32 i32) (result i32) (i32.const 1024))
        (func (export "get_page_list") (param i32) (param $c i32) (result i32)
          (drop (call $read (local.get $c) (i32.const 512) (i32.const 5)))
          (i32.store8 (i32.const \(letter)) (i32.load8_u (i32.const 516)))
          (i32.const 4096))
        """)
        guard case let .pages(pages) = try await source.content(of: chapterOne, in: OnlineSeries(id: "old", title: "A")) else { Issue.record("no pages"); return }
        #expect(pages.map { $0.url?.absoluteString } == ["https://x.test/A"], "The source gets its own title, not the title of the app.")
    }

    @Test func keepsAPageThatTheSourceDoesNotProcess() async throws {
        let source = try makeSource(fixedPages(pageList([urlPage("https://x.test/1"), urlPage("https://x.test/2")])) + """
        (func (export "process_page_image") (param i32 i32) (result i32) (i32.const -1))
        """, fetcher: answer(pngData()))
        #expect(try await pages(of: source).map { $0.url?.absoluteString } == ["https://x.test/1", "https://x.test/2"])
    }

    @Test func keepsTheBodyAndTheTimeLimitOfAnImageRequest() async throws {
        // The source writes the ID of its request as a varint into the result at 3200.
        let source = try makeSource(fixedPages(pageList([urlPage("https://x.test/1")])) + """
        (data (i32.const 3000) "https://x.test/img")
        (data (i32.const 3100) "page=1")
        (data (i32.const 3200) "\\09\\00\\00\\00\\00\\00\\00\\00\\00")
        (func (export "get_image_request") (param i32 i32) (result i32)
          (local $r i32)
          (local.set $r (call $init (i32.const 1)))
          (drop (call $url (local.get $r) (i32.const 3000) (i32.const 18)))
          (drop (call $body (local.get $r) (i32.const 3100) (i32.const 6)))
          (drop (call $timeout (local.get $r) (f64.const 12)))
          (i32.store8 (i32.const 3208) (i32.mul (local.get $r) (i32.const 2)))
          (i32.const 3200))
        """, imports: netImports)
        let request = try #require(try await pages(of: source).first)
        #expect(request.url?.absoluteString == "https://x.test/img")
        #expect(request.httpMethod == "POST")
        #expect(request.httpBody == Data("page=1".utf8))
        #expect(request.timeoutInterval == 12)
    }

    @Test(arguments: ["https://site.test", "https://site.test/"])
    func sendsARefererWithOneSlashAtItsEnd(address: String) throws {
        let source = try makeSource("", url: address)
        #expect(source.imageRequest(URL(string: "https://x.test/c.jpg")!).value(forHTTPHeaderField: "Referer") == "https://site.test/")
    }

    @Test func keepsThePlaceOfAPageWithNoAddress() async throws {
        let source = try makeSource(fixedPages(pageList([urlPage(""), urlPage("https://x.test/2")])))
        let requests = try await pages(of: source)
        #expect(requests.count == 2)
        #expect(requests.last?.url?.absoluteString == "https://x.test/2")
        let missing = try #require(requests.first?.url)
        #expect(missing.isFileURL && !FileManager.default.fileExists(atPath: missing.path), "The page shows as a page that did not load.")
    }

    @Test func givesAFaultWhenNoPageCanShow() async throws {
        let bad = try makeSource(fixedPages(pageList([urlPage("")])))
        await #expect(throws: AidokuHost.Failure.self) { try await pages(of: bad) }
        let empty = try makeSource(fixedPages(pageList([])))
        await #expect(throws: AidokuHost.Failure.self) { try await pages(of: empty) }
    }

    @Test func takesThePagesOutOfAZip() async throws {
        let file = try temporaryFolder().appendingPathComponent("pages.zip")
        let one = pngData(gray: 0.2), two = pngData(gray: 0.8)
        try writeArchive(.zip, to: file, files: [("1.png", one), ("in/2.png", two)])
        let zip = try Data(contentsOf: file)
        let asked = Counter()
        let source = try makeSource(fixedPages(pageList([
            zipPage("https://x.test/c.zip", "in/2.png"), zipPage("https://x.test/c.zip", "none.png"), zipPage("https://x.test/c.zip", "1.png"),
        ])), fetcher: { request in asked.add(1); return try await answer(zip)(request) })
        let files = try await pages(of: source).compactMap(\.url)
        #expect(files.map { try? Data(contentsOf: $0) } == [two, nil, one])
        #expect(asked.values.count == 1, "The pages of one ZIP need one download.")
    }

    @Test func showsATextPageBetweenImages() async throws {
        let source = try makeSource(fixedPages(pageList([urlPage("https://x.test/1"), textPage("A note"), urlPage("https://x.test/3")])))
        let requests = try await pages(of: source)
        #expect(requests.count == 3)
        #expect(requests.first?.url?.absoluteString == "https://x.test/1")
        let note = try #require(requests[safe: 1]?.url)
        try #require(note.isFileURL)
        let image = try #require(AidokuImages.decode(try Data(contentsOf: note)))
        #expect(image.width > 0 && image.height >= image.width)
    }

    /// A source that draws the one page of each chapter.
    private func drawingSource(id: String) throws -> AidokuSource {
        try makeSource("""
        (data (i32.const 1024) "\\0e\\00\\00\\00\\00\\00\\00\\00\\01\\02\\00\\00\\00\\00")
        (data (i32.const 2048) "\(wat(manga()))")
        (func (export "get_manga_update") (param i32 i32 i32) (result i32) (i32.const 2048))
        (func (export "get_page_list") (param i32 i32) (result i32)
          (i32.store8 (i32.const 1034) (i32.mul (call $image (call $context (f32.const 4) (f32.const 4))) (i32.const 2)))
          (i32.const 1024))
        """, imports: """
        (import "canvas" "new_context" (func $context (param f32 f32) (result i32)))
        (import "canvas" "get_image" (func $image (param i32) (result i32)))
        """, id: id)
    }

    @Test func removesTheDrawnPagesOfOldChapters() async throws {
        let manager = FileManager.default
        let source = try drawingSource(id: "drawn-" + UUID().uuidString)
        var files: [URL] = []
        for number in 1...6 {
            files.append(try #require(try await pages(of: source, chapter: OnlineChapter(id: "\(number)", title: "")).first?.url))
        }
        defer { try? manager.removeItem(at: files[0].deletingLastPathComponent().deletingLastPathComponent()) }
        #expect(try await pages(of: source, chapter: OnlineChapter(id: "6", title: "")).first?.url == files[5], "The same page has the same file.")
        #expect(files.allSatisfy { manager.fileExists(atPath: $0.path) }, "The reader can still show a chapter of the last hour.")
        for (index, file) in files.enumerated() {
            let date = Date(timeIntervalSinceNow: TimeInterval(-2 * 60 * 60 + index))
            try manager.setAttributes([.modificationDate: date], ofItemAtPath: file.deletingLastPathComponent().path)
        }
        files.append(try #require(try await pages(of: source, chapter: OnlineChapter(id: "7", title: "")).first?.url))
        #expect(files.map { manager.fileExists(atPath: $0.path) } == [false, false, false, true, true, true, true])
        #expect(try manager.contentsOfDirectory(atPath: files[6].deletingLastPathComponent().deletingLastPathComponent().path).count == 4)
    }

    /// A source whose page 1 waits for the network, whose page 2 sleeps, and whose other pages answer at once.
    private func slowSource(_ fetcher: @escaping Fetcher) throws -> AidokuSource {
        try makeSource("""
        (data (i32.const 1024) "\(wat(buffer { w in w.unsigned(0); w.bool(false) }))")
        (data (i32.const 3000) "https://x.test/img")
        (func (export "get_search_manga_list") (param i32) (param $page i32) (param i32) (result i32)
          (local $r i32)
          (if (i32.eq (local.get $page) (i32.const 1)) (then
            (local.set $r (call $init (i32.const 0)))
            (drop (call $url (local.get $r) (i32.const 3000) (i32.const 18)))
            (drop (call $send (local.get $r)))
            (drop (call $send (local.get $r)))))
          (if (i32.eq (local.get $page) (i32.const 2)) (then (call $sleep (i32.const 8))))
          (i32.const 1024))
        """, imports: netImports, fetcher: fetcher)
    }

    @Test(arguments: [1, 2]) func endsACallThatTheUserLeft(page: Int) async throws {
        let asked = Counter()
        let source = try slowSource { request in
            asked.add(1)
            try await Task.sleep(for: .seconds(8))
            return try await answer(Data())(request)
        }
        let left = Task { try await source.search("old", page: page) }
        try await Task.sleep(for: .milliseconds(200))
        let queued = Task { try await source.search("queued", page: 1) }
        try await Task.sleep(for: .milliseconds(50))
        queued.cancel()
        left.cancel()
        let start = ContinuousClock.now
        _ = try await source.search("new", page: 3)
        #expect(ContinuousClock.now - start < .seconds(6), "The next call does not wait for the call that the user left.")
        await #expect(throws: CancellationError.self) { try await left.value }
        await #expect(throws: CancellationError.self) { try await queued.value }
        #expect(asked.values.count == (page == 1 ? 1 : 0), "A call that the user left asks the network for nothing more.")
    }

    @Test func keepsTheOtherEntriesOfAListWithAWrongEntry() throws {
        let entries = #"[{"id":"a","name":"A","version":1,"downloadURL":"a.aix"},{"id":"b","version":1,"downloadURL":"b.aix"},7]"#
        let url = URL(string: "https://x.test/index.min.json")!
        for list in [entries, #"{"name":"L","sources":\#(entries)}"#] {
            #expect(try AidokuIndex.parse(Data(list.utf8), url: url).map(\.id) == ["a"])
        }
        #expect(throws: (any Error).self) { try AidokuIndex.parse(Data(#"{"error":"none"}"#.utf8), url: url) }
    }

    @Test func readsTheNumberOfAChapterInItsDigits() async throws {
        let source = try makeSource("""
        (data (i32.const 2048) "\(wat(manga(chapters: [Aidoku.Chapter(key: "1", chapterNumber: 10.1)])))")
        (func (export "get_manga_update") (param i32 i32 i32) (result i32) (i32.const 2048))
        """)
        #expect(try await source.details(of: seriesA).chapters.map(\.number) == [10.1])
    }

    /// The pages of a long chapter are too large to have all of them in the memory.
    @Test func processesAChapterInSmallGroupsOfPages() async throws {
        let lock = NSLock()
        nonisolated(unsafe) var now = 0, most = 0
        let list = pageList((1...30).map { urlPage("https://x.test/\($0)") })
        let source = try makeSource("""
        (data (i32.const 1024) "\(wat(list))")
        (data (i32.const 4096) "\(wat(manga()))")
        (func (export "get_manga_update") (param i32 i32 i32) (result i32) (i32.const 4096))
        (func (export "get_page_list") (param i32 i32) (result i32) (i32.const 1024))
        (func (export "process_page_image") (param i32 i32) (result i32) (i32.const -1))
        """, fetcher: { request in
            lock.withLock { now += 1; most = max(most, now) }
            try await Task.sleep(for: .milliseconds(20))
            lock.withLock { now -= 1 }
            return try await answer(pngData())(request)
        })
        #expect(try await pages(of: source).map { $0.url?.absoluteString } == (1...30).map { "https://x.test/\($0)" })
        #expect(most <= 8)
    }
}
