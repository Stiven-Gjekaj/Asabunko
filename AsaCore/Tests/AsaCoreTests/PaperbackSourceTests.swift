import Foundation
import Testing
@testable import AsaCore

/// A small extension whose sections, chapters, pages, and other methods come from the test.
private func bundle(sections: String = "[]", chapters: String = "[]", pages: String = "['https://x.test/' + chapter.sourceManga.mangaId + '/' + chapter.chapterId + '.jpg']", extra: String = "") -> String {
    """
    var source = { X: {
      async initialise() {},
      async getDiscoverSections() { return \(sections); },
      async getDiscoverSectionItems(section) {
        if (section.type === 4) return { items: [{ type: 'genresCarouselItem', name: 'Calm', searchQuery: { title: '' } }] };
        return { items: [{ type: 'simpleCarouselItem', mangaId: section.id, title: section.title, imageUrl: 'https://x.test/c.jpg' }] };
      },
      async getSearchResults() { return { items: [] }; },
      async getMangaDetails(mangaId) { return { mangaId, mangaInfo: { primaryTitle: mangaId } }; },
      async getChapters(sourceManga) { return \(chapters); },
      async getChapterDetails(chapter) { return { id: chapter.chapterId, mangaId: chapter.sourceManga.mangaId, pages: \(pages) }; },
      \(extra)
    } };
    """
}

private func load(_ code: String, body: String = "", seen: SeenRequests? = nil) async throws -> PaperbackExtension {
    let info = SourceInfo(id: "X", name: "X", language: "en", version: "1", icon: nil, code: URL(string: "https://x.test/index.js")!, novels: false)
    return try await PaperbackExtension(info: info, code: code, stateFile: nil, userAgent: "Test") { request in
        seen?.add(request)
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

/// The place of a secret in memory. With `works` false, it refuses each secret.
private final class SecretBox: @unchecked Sendable {
    private let works: Bool
    private(set) var value: String?
    init(works: Bool = true) { self.works = works }
    var secrets: PaperbackSecrets { PaperbackSecrets(read: { self.value }, write: { if self.works { self.value = $0 } }) }
}

@Suite struct PaperbackSourceTests {
    @Test func keepsTheChaptersOfTwoSeriesApart() async throws {
        let source = try await load(bundle(chapters: "[{ chapterId: 'chapter-1', sourceManga, chapNum: 1 }]"))
        let rain = OnlineSeries(id: "rain", title: "Rain"), tea = OnlineSeries(id: "tea", title: "Tea")
        let chapter = try await source.details(of: rain).chapters[0]
        // The first open of a chapter of "tea" loads "tea", because "rain" has a chapter with the same ID.
        #expect(try await source.content(of: chapter, in: tea) == .pages([URLRequest(url: URL(string: "https://x.test/tea/chapter-1.jpg")!)]))
        #expect(try await source.content(of: chapter, in: rain) == .pages([URLRequest(url: URL(string: "https://x.test/rain/chapter-1.jpg")!)]))
    }

    @Test func showsAChapterWithAHugeNumber() async throws {
        let source = try await load(bundle(chapters: "[{ chapterId: 'a', sourceManga, chapNum: 1e20, volume: 2 }]"))
        #expect(try await source.details(of: OnlineSeries(id: "a", title: "A")).chapters.map(\.title) == ["Vol. 2 Ch. 1e+20"])
    }

    @Test func putsTheOldestFirstWhenNoChapterHasANumber() async throws {
        // The type Chapter of Paperback needs chapNum, so a source with no numbers gives 0.
        let series = OnlineSeries(id: "a", title: "A")
        let plain = try await load(bundle(chapters: "['new', 'middle', 'old'].map((chapterId) => ({ chapterId, sourceManga, chapNum: 0 }))"))
        #expect(try await plain.details(of: series).chapters.map(\.id) == ["old", "middle", "new"])
        // The index of the source decides when it is there. The newest chapter has the highest one.
        let indexed = try await load(bundle(chapters: "['old', 'middle', 'new'].map((chapterId, sortingIndex) => ({ chapterId, sourceManga, chapNum: 0, sortingIndex }))"))
        #expect(try await indexed.details(of: series).chapters.map(\.id) == ["old", "middle", "new"])
    }

    @Test func opensThePopularSeriesAndNotTheGenres() async throws {
        let source = try await load(bundle(sections: """
        [{ id: 'g', title: 'Popular genres', type: 4 }, { id: 't', title: 'Top rated', type: 1 }, { id: 'p', title: 'Popular', type: 1 },
         { id: 'n', title: 'New genres', type: 4 }, { id: 'u', title: 'Chapters', type: 3 }]
        """))
        #expect(try await source.popular(page: 1).items.map(\.id) == ["p"])
        #expect(try await source.latest(page: 1).items.map(\.id) == ["u"])
    }

    @Test func asksAgainForTheHeadersOfTheCovers() async throws {
        let source = try await load(bundle(sections: "[{ id: 'popular', title: 'Popular', type: 1 }]", extra: """
        async initialise() { Application.registerInterceptor('r', Application.Selector(this, 'out'), Application.Selector(this, 'back')); },
        async out(request) { this.asked = (this.asked || 0) + 1; if (this.asked === 1) throw new Error('No network'); return { ...request, headers: { referer: 'https://x.test/' } }; },
        async back(request, response, data) { return data; },
        """))
        let cover = URL(string: "https://x.test/c.jpg")!
        _ = try await source.popular(page: 1)
        #expect(source.imageRequest(cover).value(forHTTPHeaderField: "referer") == nil)
        _ = try await source.popular(page: 1)
        #expect(source.imageRequest(cover).value(forHTTPHeaderField: "referer") == "https://x.test/")
    }

    @Test func keepsThePlaceOfAPageWithNoAddress() async throws {
        let series = OnlineSeries(id: "a", title: "A"), chapter = OnlineChapter(id: "c", title: "C")
        let chapters = "[{ chapterId: 'c', sourceManga, chapNum: 1 }]"
        let source = try await load(bundle(chapters: chapters, pages: "['https://x.test/1.jpg', '', 'https://x.test/3.jpg']"))
        guard case let .pages(pages) = try await source.content(of: chapter, in: series) else { Issue.record("no pages"); return }
        #expect(pages.map { $0.url?.absoluteString } == ["https://x.test/1.jpg", "about:blank", "https://x.test/3.jpg"])
        for none in ["[]", "['', '']"] {
            let empty = try await load(bundle(chapters: chapters, pages: none))
            await #expect(throws: JSRuntimeError.self) { try await empty.content(of: chapter, in: series) }
        }
    }

    @Test(arguments: [("new Date(0)", #""1970-01-01T00:00:00.000Z""#), ("NaN", "null"), ("({ a: [1, Infinity, 'x', true], b: new Date(1500) })", #"{"a":[1,null,"x",true],"b":"1970-01-01T00:00:01.500Z"}"#)])
    func givesEachValueOfAWebViewAsJSON(script: String, json: String) async throws {
        let input = try JSONSerialization.data(withJSONObject: ["html": "<p>x</p>", "baseUrl": "https://x.test/", "inject": "return \(script)", "cookies": [String]()] as [String: Any])
        let answer = try await PaperbackWebView.run(String(decoding: input, as: UTF8.self))
        let result = try #require(try JSONSerialization.jsonObject(with: Data(answer.utf8)) as? [String: Any])["result"]
        let expected = try JSONSerialization.jsonObject(with: Data(json.utf8), options: .fragmentsAllowed)
        #expect((result as? NSObject) == (expected as? NSObject))
    }

    @Test(arguments: ["code", "token"])
    func takesOnlyTheCallbackOfTheSignInThatItStarted(type: String) async throws {
        let seen = SeenRequests()
        let source = try await load(bundle(extra: """
        async signedIn(refresh, access) { this.token = access; },
        async getSettingsForm() { const self = this; return { getSections() { return [{ type: 'listSection', id: 'a', items: [
          { type: 'labelRow', id: 'token', title: 'Token', value: self.token },
          { type: 'oauthButtonRow', id: 'login', title: 'In', authorizeEndpoint: 'https://a.test/auth', clientId: 'q', redirectUri: 'q://in', scopes: [],
            onSuccess: Application.Selector(self, 'signedIn'), responseType: { type: '\(type)', tokenEndpoint: 'https://a.test/token' } }] }]; } }; },
        """), body: #"{"access_token":"t"}"#, seen: seen)
        let root = try #require(try await source.settingsForm())
        let page = try #require(root.sections[0].rows[1].login?.url.flatMap { URLComponents(string: $0) })
        let state = try #require(page.queryItems?.first { $0.name == "state" }?.value)
        let start = type == "code" ? "q://in?code=c" : "q://in#access_token=t"
        for callback in [start, start + "&state=other"] {
            await #expect(throws: JSRuntimeError.self) { try await source.formAction(root.id, row: "login", input: .callback(URL(string: callback)!)) }
        }
        #expect(seen.all.isEmpty)
        let form = try await source.formAction(root.id, row: "login", input: .callback(URL(string: start + "&state=" + state)!))
        #expect(form.sections[0].rows[0].value == "t")
    }

    @Test func keepsTheSecureStateInTheSecretsOfTheDevice() throws {
        let file = try temporaryFolder().appendingPathComponent("state.json")
        let box = SecretBox()
        let state = PaperbackState(file: file, secrets: box.secrets)
        state.set("name", value: "\"Mina\"", secure: false)
        state.set("token", value: "\"my-secret\"", secure: true)
        let text = try String(contentsOf: file, encoding: .utf8)
        #expect(text.contains("Mina") && !text.contains("my-secret"))
        let next = PaperbackState(file: file, secrets: box.secrets)
        #expect(next.get("token", secure: true) == "\"my-secret\"")
        #expect(next.get("token", secure: false) == nil)
        next.set("token", value: nil, secure: true)
        #expect(box.value == nil, "An extension with no secure value keeps no entry.")
    }

    @Test func movesTheSecureStateOfAnOlderVersion() throws {
        let file = try temporaryFolder().appendingPathComponent("state.json")
        let old = Data(#"{"plain":{"name":"1"},"secure":{"token":"\"my-secret\"","other":"2"}}"#.utf8)
        try old.write(to: file)
        // The device refuses the secret, so the only copy stays in the file.
        let broken = SecretBox(works: false)
        let kept = PaperbackState(file: file, secrets: broken.secrets)
        #expect(kept.get("token", secure: true) == "\"my-secret\"")
        kept.set("other", value: nil, secure: true)
        kept.set("new", value: "3", secure: true)
        let text = try String(contentsOf: file, encoding: .utf8)
        #expect(text.contains("my-secret") && !text.contains("other") && !text.contains("new"))

        let box = SecretBox()
        let moved = PaperbackState(file: file, secrets: box.secrets)
        #expect(moved.get("token", secure: true) == "\"my-secret\"")
        #expect(moved.get("name", secure: false) == "1")
        #expect(try !String(contentsOf: file, encoding: .utf8).contains("my-secret"))
        #expect(PaperbackState(file: file, secrets: box.secrets).get("token", secure: true) == "\"my-secret\"")
    }
}
