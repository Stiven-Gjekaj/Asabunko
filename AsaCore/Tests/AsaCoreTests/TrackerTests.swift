import Foundation
import Testing
@testable import AsaCore

/// Keeps the requests that a tracker sends, and gives each one an answer.
private final class FakeSite: @unchecked Sendable {
    private let lock = NSLock()
    private var sent: [URLRequest] = []
    let answer: @Sendable (URLRequest) -> (Int, Any)

    init(answer: @escaping @Sendable (URLRequest) -> (Int, Any)) { self.answer = answer }

    var requests: [URLRequest] { lock.withLock { sent } }

    var fetcher: Fetcher {
        { [self] request in
            lock.withLock { sent.append(request) }
            let (status, body) = answer(request)
            let data = try JSONSerialization.data(withJSONObject: body)
            return (data, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }
}

/// A site that keeps one entry of the user, as AniList and MyAnimeList do.
private final class FakeList: @unchecked Sendable {
    private let lock = NSLock()
    private var value: (read: Int, status: String)?
    private let total: Int?

    init(read: Int, status: String, total: Int? = nil) { value = (read, status); self.total = total }
    /// A list that does not have the title.
    init(total: Int? = nil) { self.total = total }

    var entry: String { lock.withLock { value.map { "\($0.read) \($0.status)" } ?? "none" } }

    var fetcher: Fetcher {
        { [self] request in
            let answer: [String: Any] = lock.withLock {
                if request.url!.host == "graphql.anilist.co" {
                    let sent = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: Any]
                    let variables = sent?["variables"] as? [String: Any] ?? [:]
                    if let read = variables["progress"] as? Int, let status = variables["status"] as? String {
                        value = (read, status)
                        return ["data": ["SaveMediaListEntry": ["id": 1, "progress": read]]]
                    }
                    let item: Any = value.map { ["progress": $0.read, "status": $0.status] as [String: Any] } ?? NSNull()
                    return ["data": ["Media": ["chapters": total ?? NSNull(), "mediaListEntry": item] as [String: Any]]]
                }
                if request.httpMethod == "PATCH" {
                    let sent = Dictionary(uniqueKeysWithValues: (URLComponents(string: "x://x?" + body(request))?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
                    value = (Int(sent["num_chapters_read"] ?? "") ?? -1, sent["status"] ?? "")
                    return ["status": sent["status"] ?? ""]
                }
                var title: [String: Any] = ["id": 7, "title": "Sunrise", "num_chapters": total ?? 0]
                if let value { title["my_list_status"] = ["num_chapters_read": value.read, "status": value.status] as [String: Any] }
                return title
            }
            return (try JSONSerialization.data(withJSONObject: answer), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
    }

    /// Sends a number of chapters, and gives the entry of the site after it.
    func send(_ chapters: Int, to kind: TrackerKind) async throws -> String {
        let link = TrackLink(kind: kind, id: 7, title: "Sunrise")
        let answer = try await Tracker(kind: kind, clientID: "1", token: "t", fetcher: fetcher).setProgress(of: link, chapters: chapters)
        #expect(entry.hasPrefix("\(answer) "), "The app gets the number that the site has.")
        return entry
    }
}

private func body(_ request: URLRequest) -> String { String(decoding: request.httpBody ?? Data(), as: UTF8.self) }

@Suite struct TrackerTests {
    @Test func findsATitleOnAniListWithNoToken() async throws {
        let site = FakeSite { _ in
            (200, ["data": ["Page": ["media": [["id": 7, "chapters": 40, "title": ["userPreferred": "Sunrise"]], ["id": 8, "title": ["userPreferred": "Dusk"]]]]]])
        }
        let tracker = Tracker(kind: .anilist, clientID: "1", token: nil, fetcher: site.fetcher)
        let hits = try await tracker.search("sunrise")
        #expect(hits == [TrackerHit(id: 7, title: "Sunrise", chapters: 40), TrackerHit(id: 8, title: "Dusk", chapters: nil)])
        let request = try #require(site.requests.first)
        #expect(request.url?.absoluteString == "https://graphql.anilist.co")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(body(request).contains("\"search\":\"sunrise\""))
    }

    @Test func sendsTheProgressToAniListWithTheToken() async throws {
        let site = FakeSite { request in
            body(request).contains("SaveMediaListEntry") ? (200, ["data": ["SaveMediaListEntry": ["id": 1, "progress": 3]]])
                : (200, ["data": ["Media": ["chapters": NSNull(), "mediaListEntry": NSNull()]]])
        }
        let tracker = Tracker(kind: .anilist, clientID: "1", token: "abc", fetcher: site.fetcher)
        try await tracker.setProgress(of: TrackLink(kind: .anilist, id: 7, title: "Sunrise"), chapters: 3)
        #expect(site.requests.count == 2, "The app reads the entry, and then changes it.")
        let request = try #require(site.requests.last)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer abc")
        let sent = try #require(try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any])
        let variables = try #require(sent["variables"] as? [String: Any])
        #expect(variables["id"] as? Int == 7)
        #expect(variables["progress"] as? Int == 3)
        #expect(variables["status"] as? String == "CURRENT")
    }

    @Test func refusesAChangeWithNoToken() async {
        let site = FakeSite { _ in (200, [:]) }
        let tracker = Tracker(kind: .anilist, clientID: "1", token: nil, fetcher: site.fetcher)
        await #expect(throws: TrackerError.notSignedIn) {
            try await tracker.setProgress(of: TrackLink(kind: .anilist, id: 7, title: "S"), chapters: 1)
        }
        #expect(site.requests.isEmpty, "No request goes out with no token.")
    }

    @Test func givesTheMessageOfAnAniListError() async {
        let site = FakeSite { _ in (200, ["errors": [["message": "Invalid token"]]]) }
        let tracker = Tracker(kind: .anilist, clientID: "1", token: "bad", fetcher: site.fetcher)
        await #expect(throws: TrackerError.refused("Invalid token")) { _ = try await tracker.search("x") }
    }

    @Test func readsTheTokenOfAniListFromTheFragment() async throws {
        let tracker = Tracker(kind: .anilist, clientID: "1", token: nil, fetcher: FakeSite { _ in (200, [:]) }.fetcher)
        let token = try await tracker.token(from: URL(string: "asabunko://anilist#access_token=xyz&token_type=Bearer&expires_in=3600")!, verifier: "", state: "mine")
        #expect(token == "xyz")
        let page = tracker.signInURL(verifier: "", state: "")
        #expect(page.absoluteString == "https://anilist.co/api/v2/oauth/authorize?client_id=1&response_type=token")
    }

    @Test func changesTheCodeOfMyAnimeListIntoAToken() async throws {
        let site = FakeSite { _ in (200, ["access_token": "mal-token", "token_type": "Bearer"]) }
        let tracker = Tracker(kind: .myanimelist, clientID: "cid", token: nil, fetcher: site.fetcher)
        let verifier = String(repeating: "v", count: 50)
        let page = URLComponents(url: tracker.signInURL(verifier: verifier, state: "s1"), resolvingAgainstBaseURL: false)!
        let items = Dictionary(uniqueKeysWithValues: (page.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(items["code_challenge"] == verifier, "MyAnimeList takes the plain method, so the challenge is the verifier.")
        #expect(items["code_challenge_method"] == "plain")
        #expect(items["redirect_uri"] == "asabunko://myanimelist")
        let token = try await tracker.token(from: URL(string: "asabunko://myanimelist?code=c0de&state=s1")!, verifier: verifier, state: "s1")
        #expect(token == "mal-token")
        let request = try #require(site.requests.first)
        #expect(request.url?.absoluteString == "https://myanimelist.net/v1/oauth2/token")
        #expect(body(request) == "client_id=cid&code=c0de&code_verifier=\(verifier)&grant_type=authorization_code&redirect_uri=asabunko%3A%2F%2Fmyanimelist")
    }

    @Test func searchesAndPatchesMyAnimeListAtATestServer() async throws {
        let site = FakeSite { request in
            if request.httpMethod == "PATCH" { return (200, ["status": "reading", "num_chapters_read": 4]) }
            if request.url?.lastPathComponent == "21" { return (200, ["id": 21, "title": "Sunrise", "num_chapters": 4]) }
            return (200, ["data": [["node": ["id": 21, "title": "Sunrise", "num_chapters": 0]]]])
        }
        let base = URL(string: "http://127.0.0.1:9/trackers")!
        let tracker = Tracker(kind: .myanimelist, clientID: "cid", token: "t", fetcher: site.fetcher, base: base)
        #expect(try await tracker.search("Sunrise") == [TrackerHit(id: 21, title: "Sunrise", chapters: nil)], "Zero chapters means that the count is not known.")
        try await tracker.setProgress(of: TrackLink(kind: .myanimelist, id: 21, title: "Sunrise"), chapters: 4)
        let (search, read, patch) = (site.requests[0], site.requests[1], site.requests[2])
        #expect(search.url?.path == "/trackers/myanimelist/manga")
        #expect(search.value(forHTTPHeaderField: "Authorization") == "Bearer t")
        #expect(read.url?.path == "/trackers/myanimelist/manga/21")
        #expect(patch.url?.path == "/trackers/myanimelist/manga/21/my_list_status")
        #expect(body(patch) == "num_chapters_read=4&status=completed")
    }

    @Test func doesNotTakeTheProgressOfTheSiteDown() async throws {
        #expect(try await FakeList(read: 100, status: "COMPLETED", total: 100).send(5, to: .anilist) == "100 COMPLETED")
        #expect(try await FakeList(read: 100, status: "completed", total: 100).send(5, to: .myanimelist) == "100 completed")
        #expect(try await FakeList(read: 100, status: "CURRENT").send(100, to: .anilist) == "100 CURRENT")
    }

    @Test func sendsAHigherNumberThanTheSiteHas() async throws {
        #expect(try await FakeList(read: 4, status: "PAUSED").send(5, to: .anilist) == "5 CURRENT")
        #expect(try await FakeList(read: 4, status: "on_hold").send(5, to: .myanimelist) == "5 reading")
        #expect(try await FakeList().send(5, to: .anilist) == "5 CURRENT", "The title was not in the list.")
        #expect(try await FakeList().send(5, to: .myanimelist) == "5 reading")
    }

    @Test func keepsTheStatusOfATitleThatIsCompleteOrThatTheUserReadsAgain() async throws {
        #expect(try await FakeList(read: 4, status: "REPEATING", total: 9).send(5, to: .anilist) == "5 REPEATING")
        #expect(try await FakeList(read: 4, status: "COMPLETED").send(5, to: .anilist) == "5 COMPLETED")
        #expect(try await FakeList(read: 4, status: "completed").send(5, to: .myanimelist) == "5 completed")
    }

    @Test func completesATitleOnlyWhenTheSiteCountsNoMoreChapters() async throws {
        for (total, anilist, myanimelist) in [(nil, "CURRENT", "reading"), (12, "CURRENT", "reading"), (10, "COMPLETED", "completed")] as [(Int?, String, String)] {
            #expect(try await FakeList(read: 9, status: "CURRENT", total: total).send(10, to: .anilist) == "10 \(anilist)")
            #expect(try await FakeList(read: 9, status: "reading", total: total).send(10, to: .myanimelist) == "10 \(myanimelist)")
        }
    }

    @Test func changesNothingWhenItCannotReadTheEntry() async {
        for kind in TrackerKind.allCases {
            let site = FakeSite { _ in (200, ["data": ["x": 1]]) }
            let tracker = Tracker(kind: kind, clientID: "1", token: "t", fetcher: site.fetcher)
            await #expect(throws: TrackerError.refused("no entry")) {
                try await tracker.setProgress(of: TrackLink(kind: kind, id: 7, title: "S"), chapters: 5)
            }
            #expect(site.requests.count == 1)
        }
    }

    @Test func refusesASignInThatTheAppDidNotStart() async {
        let site = FakeSite { _ in (200, ["access_token": "of-another-person"]) }
        let myanimelist = Tracker(kind: .myanimelist, clientID: "1", token: nil, fetcher: site.fetcher)
        for callback in ["asabunko://myanimelist?code=c&state=other", "asabunko://myanimelist?code=c"] {
            await #expect(throws: TrackerError.refused("another sign-in")) {
                _ = try await myanimelist.token(from: URL(string: callback)!, verifier: "v", state: "mine")
            }
        }
        await #expect(throws: TrackerError.refused("another sign-in")) {
            _ = try await Tracker(kind: .anilist, clientID: "1", token: nil, fetcher: site.fetcher)
                .token(from: URL(string: "asabunko://anilist#access_token=x&state=other")!, verifier: "v", state: "mine")
        }
        #expect(site.requests.isEmpty)
    }

    @Test func givesTheMessageOfARefusalOfAniList() async {
        let site = FakeSite { _ in (429, ["data": NSNull(), "errors": [["message": "Too Many Requests.", "status": 429]]]) }
        let tracker = Tracker(kind: .anilist, clientID: "1", token: "t", fetcher: site.fetcher)
        await #expect(throws: TrackerError.refused("Too Many Requests.")) { _ = try await tracker.search("tea") }
    }

    @Test @MainActor func sendsTheNumbersOfOneEntryOneAfterTheOther() async {
        let queue = ProgressQueue()
        let link = TrackLink(kind: .anilist, id: 7, title: "S"), other = TrackLink(kind: .myanimelist, id: 7, title: "S")
        var sent: [String] = []
        // The call of 5 is slow. The other numbers come while it runs.
        await queue.add(5, to: link) { chapters in
            if chapters == 5 {
                for next in [6, 8, 7] { await queue.add(next, to: link) { _ in Issue.record("The first call sends the numbers that wait.") } }
                await queue.add(1, to: other) { sent.append("other \($0)") }
            }
            sent.append("\(chapters)")
        }
        #expect(sent == ["other 1", "5", "8"])
        await queue.add(9, to: link) { sent.append("\($0)") }
        #expect(sent.last == "9")
    }

    @Test func treatsAnExpiredTokenAsSignedOut() async {
        let site = FakeSite { _ in (401, ["error": "invalid_token"]) }
        let tracker = Tracker(kind: .myanimelist, clientID: "cid", token: "old", fetcher: site.fetcher)
        await #expect(throws: TrackerError.notSignedIn) { _ = try await tracker.search("x") }
    }

    @Test func sendsOnlyANumberThatGoesUp() {
        #expect(progress(page: 3, sent: 0) == 3, "The open chapter is not read yet.")
        #expect(progress(page: 3, sent: 3) == nil)
        #expect(progress(page: 1, sent: 3) == nil, "A step back does not go to the tracker.")
        #expect(progress(page: 9, finished: true, sent: 3) == 10)
    }

    @Test(arguments: [BookFormat.comic, .pdf])
    func sendsNoPageAsAChapter(format: BookFormat) {
        #expect(progress(format, page: 9, sent: 0) == nil)
        #expect(progress(format, page: 9, finished: true, sent: 0) == nil)
    }

    /// The number of a book with ten chapters or pages.
    private func progress(_ format: BookFormat = .series, page: Int, finished: Bool = false, sent: Int) -> Int? {
        var book = Book(title: "A", format: format, fileName: "a", pageCount: 10)
        book.page = page
        book.finished = finished
        return Tracker.progress(of: book, sent: sent)
    }

    @Test func keepsTheLinksOfABook() throws {
        var book = Book(title: "A", fileName: "a", pageCount: 3)
        book.tracking = [TrackLink(kind: .anilist, id: 7, title: "Sunrise", sent: 2)]
        let read = try JSONDecoder().decode(Book.self, from: JSONEncoder().encode(book))
        #expect(read.tracking == book.tracking)
        let old = try JSONDecoder().decode(Book.self, from: Data(#"{"id":"\#(UUID().uuidString)","title":"B","format":"comic","fileName":"b","pageCount":1,"added":0,"page":0,"position":0,"finished":false}"#.utf8))
        #expect(old.tracking.isEmpty, "A book of an older version has no links.")
    }
}
