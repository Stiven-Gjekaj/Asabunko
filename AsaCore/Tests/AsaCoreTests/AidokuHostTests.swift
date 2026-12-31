import Foundation
import Testing
import WAT
import WasmKit
@testable import AsaCore

/// A small source in WAT that answers as the register_source! macro of aidoku-rs does.
private func fakeSource() throws -> Data {
    Data(try wat2wasm(#"""
    (module
      (import "std" "buffer_len" (func $len (param i32) (result i32)))
      (import "std" "read_buffer" (func $read (param i32 i32 i32) (result i32)))
      (import "js" "context_create" (func $js (result i32)))
      (memory (export "memory") 1)
      ;; A result: total 26, capacity 0, and the postcard of a page with one series "1" "A" and a next page.
      (data (i32.const 64) "\1a\00\00\00\00\00\00\00\01\01\31\01\41\00\00\00\00\00\00\00\00\00\00\00\00\01")
      ;; An error message: -1, capacity, total 15, and "Bad".
      (data (i32.const 128) "\ff\ff\ff\ff\00\00\00\00\0f\00\00\00Bad")
      (global $freed (mut i32) (i32.const 0))
      (func (export "start"))
      (func (export "free_result") (param i32) (global.set $freed (i32.add (global.get $freed) (i32.const 1))))
      (func (export "freed") (result i32) (global.get $freed))
      ;; The first byte of the query, as the page number, so that the test sees the argument.
      (func (export "get_search_manga_list") (param $query i32) (param $page i32) (param $filters i32) (result i32)
        (if (i32.eq (local.get $page) (i32.const 9)) (then (return (i32.const 128))))
        (if (i32.eq (local.get $page) (i32.const 8)) (then (return (i32.const -3))))
        (drop (call $read (local.get $query) (i32.const 512) (call $len (local.get $query))))
        (i32.const 64))
      (func (export "query_byte") (result i32) (i32.load8_u (i32.const 512))))
    """#))
}

@Suite struct AidokuHostTests {
    /// A source with the imports and the functions that a test gives.
    private func host(_ body: String, imports: String, fetcher: @escaping Fetcher = fixedFetcher([:])) throws -> AidokuHost {
        let module = "(module \(imports) (memory (export \"memory\") 1) (func (export \"start\")) \(body))"
        return try AidokuHost(name: "small", wasm: Data(try wat2wasm(module)), defaults: AidokuDefaults(file: nil, initial: [:]), fetcher: fetcher)
    }

    @Test func forgetsTheOldAnswerOfARequestThatFails() throws {
        let seen = SeenRequests()
        let host = try host("""
        (func (export "go") (param i32) (result i32)
          (drop (call $send (local.get 0))) (drop (call $send (local.get 0))) (call $status (local.get 0)))
        """, imports: """
        (import "net" "send" (func $send (param i32) (result i32)))
        (import "net" "get_status_code" (func $status (param i32) (result i32)))
        """) { request in
            seen.add(request)
            guard seen.all.count == 1 else { throw URLError(.timedOut) }
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let request = AidokuHost.Request()
        request.url = URL(string: "https://x.test")
        let status = try host.queue.sync { AidokuHost.i32(try host.invoke("go", [.i32(UInt32(host.add(.request(request))))])[0]) }
        #expect(seen.all.count == 2)
        #expect(status == -8)
    }

    private func host() throws -> AidokuHost {
        try AidokuHost(name: "fake", wasm: try fakeSource(), defaults: AidokuDefaults(file: nil, initial: [:]), fetcher: fixedFetcher([:]))
    }

    @Test func readsAResultAndFreesItOneTime() throws {
        let host = try host()
        let data = try host.queue.sync { try host.call("get_search_manga_list", [Data("Z".utf8), Int32(1), Data([0])]) }
        var r = PostcardReader(data)
        let page = try Aidoku.MangaPageResult.read(&r)
        #expect(page.entries.map(\.title) == ["A"])
        #expect(try host.queue.sync { AidokuHost.i32(try host.invoke("freed", [])[0]) } == 1)
        #expect(try host.queue.sync { AidokuHost.i32(try host.invoke("query_byte", [])[0]) } == 90)
    }

    @Test func givesTheMessageAndTheCodeOfAnError() throws {
        let host = try host()
        #expect(throws: AidokuHost.Failure.message("Bad")) { try host.queue.sync { try host.call("get_search_manga_list", [Data(), Int32(9), Data([0])]) } }
        #expect(throws: AidokuHost.Failure.code(-3)) { try host.queue.sync { try host.call("get_search_manga_list", [Data(), Int32(8), Data([0])]) } }
    }

    @Test func givesAStubToAnImportThatItDoesNotHave() throws {
        let functions = WasmImports.functions(in: [UInt8](try fakeSource()))
        #expect(functions.contains(WasmImports.Function(module: "js", name: "context_create", parameters: [], results: [.i32])))
        #expect(functions.contains(WasmImports.Function(module: "std", name: "read_buffer", parameters: [.i32, .i32, .i32], results: [.i32])))
    }

    @Test func readsTheListOfSourcesWithItsRelativeLinks() throws {
        let json = #"{"name":"Community","sources":[{"id":"en.guya","name":"Guya","version":2,"iconURL":"icons/en.guya-v2.png","downloadURL":"sources/en.guya-v2.aix","languages":["en"],"contentRating":0},{"id":"multi.x","name":"X","version":1,"downloadURL":"sources/x.aix","languages":["en","ja"],"contentRating":2},{"id":"en.novelbuddy","name":"NovelBuddy","version":8,"downloadURL":"sources/n.aix","languages":["en"]}]}"#
        let list = try AidokuIndex.parse(Data(json.utf8), url: URL(string: "https://aidoku.test/sources/index.min.json")!)
        #expect(list[0].code == URL(string: "https://aidoku.test/sources/sources/en.guya-v2.aix"))
        #expect(list[0].icon == URL(string: "https://aidoku.test/sources/icons/en.guya-v2.png"))
        #expect(list[1].language == "Multi")
        #expect(list[1].adult)
        #expect(list[2].novels)
        #expect(!list[0].novels)
    }

    @Test func turnsTheMarkdownOfANovelIntoHTML() {
        #expect(AidokuSource.html(fromMarkdown: "# One\n\nThe **sun** came *up* & <set>.") == "<h2>One</h2>\n<p>The <b>sun</b> came <i>up</i> &amp; &lt;set&gt;.</p>")
    }

    /// Searches real sources of Aidoku Community with a range filter. It runs only with ASABUNKO_LIVE=1.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ASABUNKO_LIVE"] == "1"), arguments: ["multi.mangafire"])
    func searchesARealSourceWithARange(id: String) async throws {
        let session: Fetcher = { request in
            let (data, response) = try await URLSession.shared.data(for: request)
            return (data, response as! HTTPURLResponse)
        }
        let listURL = URL(string: "https://aidoku-community.github.io/sources/index.min.json")!
        let list = try AidokuIndex.parse(try await session(URLRequest(url: listURL)).0, url: listURL)
        let info = try #require(list.first { $0.id == id })
        let file = try temporaryFolder().appendingPathComponent("\(id).aix")
        try await session(URLRequest(url: info.code)).0.write(to: file)
        let source = try AidokuSource(info: info, package: file, settings: nil, fetcher: session)
        let filters = await source.filterOptions()
        let range = try #require(filters.first { if case .range = $0.kind { true } else { false } }, "The source has a range filter.")
        let page = try await source.browse(page: 1, query: "", filters: [range.id: .range(from: 2015, to: 2024)])
        print("LIVE range", id, range.title, range.kind, "items", page.items.count, page.items.prefix(3).map(\.title))
        #expect(!page.items.isEmpty, "The search with a range gives titles.")
        let old = try await source.browse(page: 1, query: "", filters: [range.id: .range(from: 1990, to: 1995)])
        print("LIVE range", id, "1990 to 1995:", old.items.prefix(3).map(\.title))
        #expect(old.items.map(\.id) != page.items.map(\.id), "The source reads the range.")
    }

    /// Reads the dynamic filters of real sources of Aidoku Community. It runs only with ASABUNKO_LIVE=1.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ASABUNKO_LIVE"] == "1"), arguments: ["multi.kagane"])
    func readsTheDynamicFiltersOfARealSource(id: String) async throws {
        let session: Fetcher = { request in
            let (data, response) = try await URLSession.shared.data(for: request)
            return (data, response as! HTTPURLResponse)
        }
        let listURL = URL(string: "https://aidoku-community.github.io/sources/index.min.json")!
        let list = try AidokuIndex.parse(try await session(URLRequest(url: listURL)).0, url: listURL)
        let info = try #require(list.first { $0.id == id })
        let file = try temporaryFolder().appendingPathComponent("\(id).aix")
        try await session(URLRequest(url: info.code)).0.write(to: file)
        let source = try AidokuSource(info: info, package: file, settings: nil, fetcher: session)
        let filters = await source.filterOptions()
        #expect(!filters.isEmpty, "The source gives its filters with get_filters.")
        // A choice of the first filter that has choices.
        var values: [String: OptionValue] = [:]
        for filter in filters {
            switch filter.kind {
            case let .select(choices) where choices.count > 1: values[filter.id] = .select(choices[1].value)
            case let .sort(choices, _) where choices.count > 1: values[filter.id] = .sort(index: 1, ascending: false)
            default: continue
            }
            break
        }
        let page = try await source.browse(page: 1, query: "", filters: values)
        print("LIVE filters", id, filters.map { "\($0.title)" }, "chosen", values, "items", page.items.count)
        #expect(!page.items.isEmpty, "The search with a filter gives titles.")
    }

    /// Runs real sources of Aidoku Community from the web. It runs only with ASABUNKO_LIVE=1.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ASABUNKO_LIVE"] == "1"), arguments: ["en.guya", "en.mangabat", "multi.mangaplus"])
    func readsARealSource(id: String) async throws {
        let session: Fetcher = { request in
            var request = request
            if request.value(forHTTPHeaderField: "User-Agent") == nil {
                request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
            }
            let (data, response) = try await URLSession.shared.data(for: request)
            return (data, response as! HTTPURLResponse)
        }
        let listURL = URL(string: "https://aidoku-community.github.io/sources/index.min.json")!
        let list = try AidokuIndex.parse(try await session(URLRequest(url: listURL)).0, url: listURL)
        let info = try #require(list.first { $0.id == id })
        let file = try temporaryFolder().appendingPathComponent("\(id).aix")
        try await session(URLRequest(url: info.code)).0.write(to: file)
        let source = try AidokuSource(info: info, package: file, settings: nil, fetcher: session)
        let popular = try await source.popular(page: 1)
        #expect(!popular.items.isEmpty)
        let details = try await source.details(of: popular.items[0])
        #expect(!details.chapters.isEmpty)
        guard case let .pages(pages) = try await source.content(of: details.chapters.last!, in: details.series) else { Issue.record("no pages"); return }
        #expect(!pages.isEmpty)
        // MANGA Plus encrypts its pages. The source decrypts each one on the device with the canvas module.
        if id == "multi.mangaplus", let first = pages.first?.url {
            #expect(first.isFileURL, "The host gives the drawn page as a file.")
            let bytes = [UInt8](try Data(contentsOf: first).prefix(3))
            #expect(bytes == [0xFF, 0xD8, 0xFF], "The decrypted page is a JPEG.")
        }
        let found = try await source.search(String(popular.items[0].title.prefix(6)), page: 1)
        print("LIVE", id, popular.items.count, "series;", details.series.title, details.chapters.count, "chapters,", pages.count, "pages; search", found.items.count, "; first page", pages.first?.url?.absoluteString.prefix(80) ?? "")
    }

    /// A host for a module with the memory and the start function that each source has.
    private func host(_ body: String, imports: String = "") throws -> AidokuHost {
        let module = "(module \(imports) (memory (export \"memory\") 1) (func (export \"start\")) \(body))"
        return try AidokuHost(name: "small", wasm: Data(try wat2wasm(module)), defaults: AidokuDefaults(file: nil, initial: [:]), fetcher: fixedFetcher([:]))
    }

    @Test(arguments: ["nan", "inf", "1e20", "-1", "0"]) func refusesACanvasWithABadSize(width: String) throws {
        let host = try host("(func (export \"draw\") (result i32) (call $context (f32.const \(width)) (f32.const 4)))",
                            imports: #"(import "canvas" "new_context" (func $context (param f32 f32) (result i32)))"#)
        #expect(try host.queue.sync { AidokuHost.i32(try host.invoke("draw", [])[0]) } == -6)
    }

    @Test func refusesToReadANegativeNumberOfBytes() throws {
        let host = try host("""
        (func (export "buffer") (param i32) (result i32) (call $buffer (local.get 0) (i32.const 64) (i32.const -1)))
        (func (export "data") (param i32) (result i32) (call $data (local.get 0) (i32.const 64) (i32.const -1)))
        """, imports: """
        (import "std" "read_buffer" (func $buffer (param i32 i32 i32) (result i32)))
        (import "net" "read_data" (func $data (param i32 i32 i32) (result i32)))
        """)
        let request = AidokuHost.Request()
        request.response = (200, nil, [:], Data([1, 2]))
        let codes = try host.queue.sync {
            try [("buffer", AidokuHost.Item.bytes(Data([1, 2]))), ("data", .request(request))].map { name, item in
                AidokuHost.i32(try host.invoke(name, [.i32(UInt32(bitPattern: host.add(item)))])[0])
            }
        }
        #expect(codes == [-3, -11])
    }

    /// The length of a result is a number that the source writes.
    @Test func readsAResultWithABadLength() throws {
        let host = try host(#"""
        (data (i32.const 64) "\00\00\00\80")
        (data (i32.const 128) "\ff\ff\ff\ff\00\00\00\00\00\00\00\80")
        (func (export "result") (result i32) (i32.const 64))
        (func (export "error") (result i32) (i32.const 128))
        """#)
        #expect(try host.queue.sync { try host.call("result", []) } == Data())
        #expect(throws: AidokuHost.Failure.message("")) { try host.queue.sync { try host.call("error", []) } }
    }

    /// The address of a result is a number that the source gives.
    @Test func readsAResultWithABadAddress() throws {
        let host = try host(#"(func (export "result") (result i32) (i32.const 0x7ffffffe))"#)
        #expect(try host.queue.sync { try host.call("result", []) } == Data())
    }

    @Test func runsAModuleWithNoMemory() throws {
        let module = """
        (module (import "env" "print" (func $print (param i32 i32))) (func (export "start") (call $print (i32.const 0) (i32.const 4))))
        """
        _ = try AidokuHost(name: "bare", wasm: Data(try wat2wasm(module)), defaults: AidokuDefaults(file: nil, initial: [:]), fetcher: fixedFetcher([:]))
    }

    @Test func leavesTheMemoryWhenNothingUsesIt() throws {
        weak var left: AidokuHost?
        try autoreleasepool {
            let host = try host()
            _ = try host.queue.sync { try host.invoke("freed", []) }
            left = host
        }
        #expect(left == nil)
    }

    /// Each request waits for the other one, so requests that go one after the other do not end well.
    @Test func sendsTheRequestsOfAListAtTheSameTime() throws {
        let seen = SeenRequests()
        let host = try host("""
        (func (export "go") (param i32 i32) (result i32)
          (i32.store (i32.const 64) (local.get 0)) (i32.store (i32.const 68) (i32.const 999)) (i32.store (i32.const 72) (local.get 1))
          (call $all (i32.const 64) (i32.const 3)))
        (func (export "code") (param i32) (result i32) (i32.load (local.get 0)))
        """, imports: #"(import "net" "send_all" (func $all (param i32 i32) (result i32)))"#) { request in
            seen.add(request)
            for _ in 0..<100 where seen.all.count < 2 { try await Task.sleep(for: .milliseconds(20)) }
            guard seen.all.count == 2 else { throw URLError(.timedOut) }
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        try host.queue.sync {
            let ids = (0..<2).map { _ in
                let request = AidokuHost.Request()
                request.url = URL(string: "https://x.test")
                return Value.i32(UInt32(host.add(.request(request))))
            }
            #expect(AidokuHost.i32(try host.invoke("go", ids)[0]) == -10, "The request with no ID fails.")
            let codes = try [64, 68, 72].map { AidokuHost.i32(try host.invoke("code", [.i32($0)])[0]) }
            #expect(codes == [0, -1, 0])
        }
    }

    @Test(arguments: [
        ("text/html; charset=gbk", ""), ("text/html; Charset=GBK", ""), ("text/html;charset=\"gbk\"; x=1", ""), ("text/html", "<meta charset=gbk>"),
    ]) func readsAPageInTheEncodingThatItsHeaderOrItsTextNames(type: String, start: String) throws {
        let page = Data(start.utf8) + Data([0x3C, 0x70, 0x3E, 0xB6, 0xAB, 0x3C, 0x2F, 0x70, 0x3E])
        let host = try host("(func (export \"go\") (param i32) (result i32) (call $html (local.get 0)))",
                            imports: #"(import "net" "html" (func $html (param i32) (result i32)))"#)
        let request = AidokuHost.Request()
        request.response = (200, nil, ["Content-Type": type], page)
        try host.queue.sync {
            let id = AidokuHost.i32(try host.invoke("go", [.i32(UInt32(host.add(.request(request))))])[0])
            guard case let .document(document)? = host.item(id) else { Issue.record("no document"); return }
            #expect(try document.text() == "\u{4E1C}")
        }
    }
}
