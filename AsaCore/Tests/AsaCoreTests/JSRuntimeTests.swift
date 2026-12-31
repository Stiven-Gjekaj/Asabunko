import Foundation
import Testing
@testable import AsaCore

/// A fetcher with fixed answers, by URL.
func fixedFetcher(_ pages: [String: (Int, String, String)], seen: SeenRequests? = nil) -> Fetcher {
    { request in
        seen?.add(request)
        let url = request.url!.absoluteString
        guard let page = pages[url] else { throw URLError(.cannotFindHost) }
        let response = HTTPURLResponse(url: request.url!, statusCode: page.0, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": page.1])!
        return (Data(page.2.utf8), response)
    }
}

final class SeenRequests: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [URLRequest] = []
    func add(_ request: URLRequest) { lock.lock(); list.append(request); lock.unlock() }
    var all: [URLRequest] { lock.lock(); defer { lock.unlock() }; return list }
}

@Suite struct JSRuntimeTests {
    @Test func fetchesTextAndJSONWithHeadersAndABody() async throws {
        let seen = SeenRequests()
        let runtime = try JSRuntime(name: "test", fetcher: fixedFetcher([
            "https://a.test/page": (200, "text/html; charset=utf-8", "<p>Morning</p>"),
            "https://a.test/api": (200, "application/json", #"{"chapters": 3}"#),
        ], seen: seen))
        try runtime.evaluate("""
        globalThis.work = async function () {
          const page = await fetch('https://a.test/page', { headers: { 'X-Test': 'yes' } });
          const api = await (await fetch('https://a.test/api', { method: 'POST', body: JSON.stringify({ q: 1 }) })).json();
          return { ok: page.ok, text: await page.text(), chapters: api.chapters, type: page.headers.get('Content-Type') };
        };
        """)
        struct Answer: Decodable, Equatable { let ok: Bool; let text: String; let chapters: Int; let type: String }
        let answer = try await runtime.invoke(Answer.self, "work")
        #expect(answer == Answer(ok: true, text: "<p>Morning</p>", chapters: 3, type: "text/html; charset=utf-8"))
        #expect(seen.all.first?.value(forHTTPHeaderField: "X-Test") == "yes")
        #expect(seen.all.last?.httpMethod == "POST")
        #expect(seen.all.last?.httpBody == Data(#"{"q":1}"#.utf8))
    }

    @Test func parsesHTMLWithCheerioAndDatesWithDayjs() async throws {
        let runtime = try JSRuntime(name: "test", fetcher: fixedFetcher([:]))
        try runtime.evaluate("""
        globalThis.work = function () {
          const $ = __libraries.cheerio.load('<ul><li class="c"><a href="/c/1">One</a></li><li class="c"><a href="/c/2">Two</a></li></ul>');
          const links = $('li.c a').map((i, el) => ({ name: $(el).text(), path: $(el).attr('href') })).get();
          return { links, year: __libraries.dayjs('2026-10-23').year(), url: new URL('/x?y=1', 'https://a.test/b/').href };
        };
        """)
        struct Link: Decodable, Equatable { let name: String; let path: String }
        struct Answer: Decodable { let links: [Link]; let year: Int; let url: String }
        let answer = try await runtime.invoke(Answer.self, "work")
        #expect(answer.links == [Link(name: "One", path: "/c/1"), Link(name: "Two", path: "/c/2")])
        #expect(answer.year == 2026)
        #expect(answer.url == "https://a.test/x?y=1")
    }

    @Test func decodesTextInOtherEncodings() async throws {
        let runtime = try JSRuntime(name: "test", fetcher: fixedFetcher([:]))
        try runtime.evaluate("globalThis.work = (bytes) => new TextDecoder('shift_jis').decode(new Uint8Array(bytes));")
        let bytes = Array("朝の文庫".data(using: .shiftJIS)!).map(Int.init)
        let answer = try await runtime.invoke(String.self, "work", [bytes])
        #expect(answer == "朝の文庫")
    }

    @Test func waitsForATimer() async throws {
        let runtime = try JSRuntime(name: "test", fetcher: fixedFetcher([:]))
        try runtime.evaluate("globalThis.work = () => new Promise((resolve) => setTimeout(() => resolve('later'), 20));")
        #expect(try await runtime.invoke(String.self, "work") == "later")
    }

    @Test func runsAnIntervalUntilTheSourceClearsIt() async throws {
        let runtime = try JSRuntime(name: "test", fetcher: fixedFetcher([:]))
        try runtime.evaluate("""
        globalThis.work = () => new Promise((resolve) => {
          let ticks = 0;
          const id = setInterval(() => {
            ticks += 1;
            if (ticks === 3) { clearInterval(id); setTimeout(() => resolve('ticks: ' + ticks), 100); }
          }, 10);
        });
        """)
        #expect(try await runtime.invoke(String.self, "work") == "ticks: 3")
    }

    @Test func anIntervalGoesOnAfterAnError() async throws {
        let runtime = try JSRuntime(name: "test", fetcher: fixedFetcher([:]))
        try runtime.evaluate("""
        globalThis.work = () => new Promise((resolve) => {
          let ticks = 0;
          const id = setInterval(() => {
            ticks += 1;
            if (ticks === 1) throw new Error('first');
            clearInterval(id);
            resolve('ticks: ' + ticks);
          }, 10);
        });
        """)
        #expect(try await runtime.invoke(String.self, "work") == "ticks: 2")
    }

    @Test func givesTheMessageOfAnError() async throws {
        let runtime = try JSRuntime(name: "test", fetcher: fixedFetcher([:]))
        try runtime.evaluate("globalThis.work = async () => { throw new Error('No novel here'); };")
        await #expect(throws: JSRuntimeError.script("No novel here")) { try await runtime.invoke("work") }
        // A request that fails rejects with a TypeError, as fetch does in a browser.
        let name = try await runtime.invoke(String.self, "async () => { try { await fetch('https://nowhere.test/'); return 'no error'; } catch (e) { return e.name; } }")
        #expect(name == "TypeError")
    }

    @Test func stopsAScriptThatNeverAnswers() async throws {
        let runtime = try JSRuntime(name: "test", fetcher: fixedFetcher([:]))
        runtime.timeout = 0.2
        await #expect(throws: JSRuntimeError.timeout) { try await runtime.invoke("() => new Promise(() => {})") }
    }

    @Test func stopsAScriptThatDoesNotEnd() async throws {
        let runtime = try JSRuntime(name: "test", fetcher: fixedFetcher([:]))
        runtime.timeout = 0.5
        let start = Date()
        await #expect(throws: JSRuntimeError.timeout) {
            try await runtime.invoke("() => { const end = Date.now() + 60000; while (Date.now() < end) {} return 1; }")
        }
        #expect(Date().timeIntervalSince(start) < 20)
        runtime.timeout = 20
        #expect(try await runtime.invoke(Int.self, "async () => 2") == 2)
        #expect(Date().timeIntervalSince(start) < 40, "The next call does not wait for the end of the script.")
    }

    @Test func readsTheLabelsOfTheWebAsABrowserDoes() {
        func bytes(_ text: String, _ encoding: CFStringEncodings) -> Data {
            text.data(using: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(encoding.rawValue))))!
        }
        #expect(JSRuntime.decode(bytes("朱镕基说", .GB_18030_2000), label: "gb2312") == "朱镕基说")
        #expect(JSRuntime.decode(bytes("第①章 髙橋", .dosJapanese), label: "Shift_JIS") == "第①章 髙橋")
        #expect(JSRuntime.decode(bytes("똠방각하", .dosKorean), label: "euc-kr") == "똠방각하")
        #expect(JSRuntime.decode(bytes("第一章 裏", .big5_HKSCS_1999), label: "big5") == "第一章 裏")
        #expect(JSRuntime.decode(Data([0x93, 0x41, 0x94]), label: "iso-8859-1") == "\u{201C}A\u{201D}")
        #expect(Array(JSRuntime.decode(Data([0x41, 0x81, 0xE9]), label: "windows-1252").unicodeScalars.map(\.value)) == [0x41, 0x81, 0xE9])
    }

    @Test func readsTheTextAroundABadByte() {
        let gb = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        let one = "第一章 雨".data(using: gb)!, two = " 第二章".data(using: gb)!
        #expect(JSRuntime.decode(one + [0xFF] + two, label: "gbk") == "第一章 雨\u{FFFD} 第二章")
        #expect(JSRuntime.decode(one + [0xB5] + Data("<p>".utf8) + two, label: "gbk") == "第一章 雨\u{FFFD}<p> 第二章")
    }

    @Test func readsTextWithAByteOrderMark() async throws {
        let runtime = try JSRuntime(name: "test", fetcher: fixedFetcher(["https://a.test/api": (200, "application/json", "\u{FEFF}{\"a\":1}")]))
        #expect(try await runtime.invoke(Int.self, "async () => (await (await fetch('https://a.test/api')).json()).a") == 1)
        #expect(JSRuntime.decode(Data([0xFF, 0xFE, 0x41, 0x00]), label: "utf-16le") == "A")
        #expect(JSRuntime.decode(Data([0xFE, 0xFF, 0x00, 0x41]), label: "utf-16be") == "A")
    }

    @Test func stopsARequestThatTheScriptAborts() async throws {
        let ended = SeenRequests()
        let runtime = try JSRuntime(name: "test") { request in
            do { try await Task.sleep(for: .seconds(5)) } catch { ended.add(request); throw error }
            return try await fixedFetcher(["https://a.test/": (200, "text/plain", "late")])(request)
        }
        try runtime.evaluate("""
        globalThis.work = async () => {
          const c = new AbortController();
          setTimeout(() => c.abort(), 50);
          try { await fetch('https://a.test/', { signal: c.signal }); return 'answer'; } catch (e) { return e.name; }
        };
        """)
        #expect(try await runtime.invoke(String.self, "work") == "AbortError")
        for _ in 0..<100 where ended.all.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(ended.all.count == 1)
    }

    @Test func givesTheScriptAFaultOfTheNetworkThatHasNoText() async throws {
        struct Silent: Error, LocalizedError { var errorDescription: String? { "" } }
        let runtime = try JSRuntime(name: "test") { _ in throw Silent() }
        try runtime.evaluate("globalThis.work = async () => { try { return String((await fetch('https://a.test/')).status); } catch (e) { return 'fault'; } };")
        #expect(try await runtime.invoke(String.self, "work") == "fault")
    }
}
