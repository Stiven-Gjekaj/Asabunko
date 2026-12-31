import CryptoKit
import Foundation

/// The list of Aidoku sources, such as index.min.json of Aidoku Community.
public enum AidokuIndex {
    private struct List: Decodable {
        let sources: [ReadableEntry<Item>]
    }

    private struct Item: Decodable {
        let id: String
        let name: String
        let version: Int
        let iconURL: String?
        let downloadURL: String?
        let languages: [String]?
        let contentRating: Int?
        // The form of the lists before Aidoku 0.7.
        let file: String?
        let icon: String?
        let lang: String?
        let nsfw: Int?
    }

    /// The links of the list are relative to the folder of `url`.
    public static func parse(_ data: Data, url: URL) throws -> [SourceInfo] {
        let decoder = JSONDecoder()
        let items: [Item]
        if let list = try? decoder.decode(List.self, from: data) {
            items = list.sources.compactMap(\.value)
        } else {
            items = try decoder.decode([ReadableEntry<Item>].self, from: data).compactMap(\.value)
        }
        let folder = url.deletingLastPathComponent()
        return items.compactMap { item in
            guard let download = item.downloadURL ?? item.file.map({ "sources/" + $0 }),
                  let code = URL(string: download, relativeTo: folder)?.absoluteURL else { return nil }
            let icon = (item.iconURL ?? item.icon.map { "icons/" + $0 }).flatMap { URL(string: $0, relativeTo: folder)?.absoluteURL }
            let languages = item.languages ?? item.lang.map { [$0] } ?? []
            let rating = item.contentRating ?? item.nsfw ?? 0
            // Aidoku has sources of novels too. Their names say it.
            let novels = (item.id + " " + item.name).lowercased().contains("novel")
            return SourceInfo(
                id: item.id, name: item.name, language: languages.count > 1 ? "Multi" : (languages.first ?? ""),
                version: String(item.version), icon: icon, code: code, novels: novels, adult: rating >= 2
            )
        }
    }
}

/// The files of an .aix package: a ZIP with Payload/main.wasm, Payload/source.json, and other files.
struct AidokuPackage {
    struct Manifest: Decodable {
        struct Info: Decodable {
            let id: String
            let name: String
            let url: String?
            let urls: [String]?
            let languages: [String]?
        }
        struct Listing: Decodable {
            let id: String
            let name: String?
            let kind: UInt64?
            init(from decoder: Decoder) throws {
                if let text = try? decoder.singleValueContainer().decode(String.self) {
                    id = text; name = nil; kind = nil
                } else {
                    let c = try decoder.container(keyedBy: CodingKeys.self)
                    id = try c.decode(String.self, forKey: .id)
                    name = try c.decodeIfPresent(String.self, forKey: .name)
                    kind = try c.decodeIfPresent(UInt64.self, forKey: .kind)
                }
            }
            private enum CodingKeys: String, CodingKey { case id, name, kind }
        }
        struct Config: Decodable {
            let languageSelectType: String?
            let allowsBaseUrlSelect: Bool?
        }
        let info: Info
        let listings: [Listing]?
        let config: Config?
    }

    let wasm: Data
    let manifest: Manifest
    let settings: Data?
    let filters: Data?

    init(_ file: URL) throws {
        var wasm: Data?, manifest: Data?, settings: Data?, filters: Data?
        try ArchiveReader.forEachFile(in: file) { entry, read in
            switch entry.path.hasPrefix("Payload/") ? String(entry.path.dropFirst(8)) : entry.path {
            case "main.wasm": wasm = try read()
            case "source.json": manifest = try read()
            case "settings.json": settings = try read()
            case "filters.json": filters = try read()
            default: break
            }
        }
        guard let wasm, let manifest else { throw AidokuHost.Failure.missing("main.wasm or source.json") }
        self.wasm = wasm
        self.manifest = try JSONDecoder().decode(Manifest.self, from: manifest)
        self.settings = settings
        self.filters = filters
    }

    /// The first values of the settings: the languages, the base URL, and the default of each setting of settings.json.
    var initialDefaults: [String: Data] {
        var values: [String: Data] = [:]
        func put(_ key: String, _ write: (inout PostcardWriter) -> Void) {
            var w = PostcardWriter()
            write(&w)
            values[key] = w.data
        }
        let languages = manifest.info.languages ?? []
        let single = manifest.config?.languageSelectType != "multi"
        put("languages") { w in w.list(single ? Array(languages.prefix(1)) : languages) { $0.string($1) } }
        if let url = manifest.info.urls?.first ?? manifest.info.url {
            put("url") { $0.string(url) }
        }
        guard let settings, let groups = try? JSONSerialization.jsonObject(with: settings) as? [[String: Any]] else { return values }
        func visit(_ setting: [String: Any]) {
            for child in setting["items"] as? [[String: Any]] ?? [] { visit(child) }
            guard let key = setting["key"] as? String, let value = setting["default"] else { return }
            switch (setting["type"] as? String, value) {
            case let ("switch", flag as Bool): put(key) { $0.bool(flag) }
            case let ("segment", number as Int): put(key) { $0.signed(number) }
            case let ("stepper", number as Double): put(key) { $0.f32(Float(number)) }
            case let (_, text as String): put(key) { $0.string(text) }
            case let (_, list as [String]): put(key) { w in w.list(list) { $0.string($1) } }
            default: break
            }
        }
        groups.forEach(visit)
        return values
    }
}

/// One Aidoku source in its own WebAssembly instance.
public final class AidokuSource: OnlineSource, @unchecked Sendable {
    public let info: SourceInfo
    private let host: AidokuHost
    private let listings: [Aidoku.Listing]
    private let baseURL: URL?
    private let filterList: [SourceOption]
    private let fetcher: Fetcher
    private let settingList: [SourceOption]
    private let settingsForm: AidokuSettings
    /// The full data of each series and chapter that the source gave, because a source can need more than the key.
    private var known: [String: Aidoku.Manga] = [:]
    private var chapters: [ChapterKey: Aidoku.Chapter] = [:]
    private let lock = NSLock()

    /// Two series can have chapters with the same key.
    private struct ChapterKey: Hashable {
        let series: String
        let chapter: String
    }

    /// `package` is the .aix file. `settings` is the file of the values of the settings.
    /// `secrets` keep the values of the sign-in.
    public init(info: SourceInfo, package file: URL, settings: URL?, secrets: SourceSecrets? = nil, fetcher: @escaping Fetcher) throws {
        _ = Self.removesOldPages
        let package = try AidokuPackage(file)
        self.info = info
        self.fetcher = fetcher
        let host = try AidokuHost(name: info.id, wasm: package.wasm, defaults: AidokuDefaults(file: settings, secrets: secrets, initial: package.initialDefaults), fetcher: fetcher)
        self.host = host
        var listings = (package.manifest.listings ?? []).map { Aidoku.Listing(id: $0.id, name: $0.name ?? $0.id, kind: $0.kind ?? 0) }
        if listings.isEmpty, host.exports.contains("get_listings"), let dynamic = try? host.queue.sync(execute: { try host.call("get_listings", []) }) {
            var r = PostcardReader(dynamic)
            listings = (try? r.list { try Aidoku.Listing.read(&$0) }) ?? []
        }
        self.listings = listings
        self.baseURL = (package.manifest.info.urls?.first ?? package.manifest.info.url).flatMap { URL(string: $0) }
        // The static filters of filters.json come first, and the filters of get_filters after them.
        var filters = AidokuOptions.filters(package.filters)
        if host.exports.contains("get_filters"), let dynamic = try? host.queue.sync(execute: { try host.call("get_filters", []) }) {
            let known = Set(filters.map(\.id))
            filters += AidokuOptions.filters(postcard: dynamic).filter { !known.contains($0.id) }
        }
        filterList = filters
        settingList = AidokuOptions.settings(package.settings)
        let dynamic = host.exports.contains("get_settings") ? try? host.queue.sync(execute: { try host.call("get_settings", []) }) : nil
        let languages = package.manifest.info.languages ?? []
        settingsForm = AidokuSettings(json: package.settings, dynamic: dynamic, defaults: host.defaults, languages: languages,
                                      multiLanguage: package.manifest.config?.languageSelectType == "multi")
    }

    public func filterOptions() async -> [SourceOption] { filterList }

    public func browse(page number: Int, query: String, filters: [String: OptionValue]) async throws -> OnlinePage {
        try await browse(query.isEmpty ? nil : query, page: number, filters: AidokuOptions.encode(filters, filters: filterList))
    }

    public func settingOptions() async -> [SourceOption] { settingList }

    public func settingValues() async -> [String: OptionValue] {
        var values: [String: OptionValue] = [:]
        for setting in settingList {
            values[setting.id] = host.defaults[setting.id].flatMap { AidokuOptions.decodeSetting($0, of: setting) } ?? setting.initial
        }
        return values
    }

    public func setSetting(_ id: String, _ value: OptionValue) async {
        guard let setting = settingList.first(where: { $0.id == id }) else { return }
        host.defaults[id] = AidokuOptions.encodeSetting(value, of: setting)
    }

    public func hasSettingsForm() async -> Bool { !settingsForm.isEmpty }

    public func settingsForm() async throws -> SourceForm? {
        settingsForm.isEmpty ? nil : try settingsForm.form("root")
    }

    public func form(_ id: String) async throws -> SourceForm { try settingsForm.form(id) }

    public func formAction(_ form: String, row: String, input: FormInput) async throws -> SourceForm {
        // An OAuth sign-in with PKCE changes its code into a token before the source gets it.
        var token: String?
        if case let .callback(url) = input, let request = settingsForm.tokenRequest(row: row, callback: url) {
            let (data, response) = try await fetcher(request)
            guard (200..<300).contains(response.statusCode) else { throw SourceFormError.refused }
            token = String(decoding: data, as: UTF8.self)
        }
        try await run { [settingsForm, host, token] in try settingsForm.act(form: form, row: row, input: input, token: token, host: host) }
        return try settingsForm.form(form)
    }

    public func submitForm(_ id: String) async throws {}

    /// The listing for popular series, and the listing for the latest ones, by their names.
    private func listing(_ words: [String]) -> Aidoku.Listing? {
        listings.first { listing in words.contains { (listing.id + " " + listing.name).lowercased().contains($0) } }
    }

    private var popularListing: Aidoku.Listing? { listing(["popular", "hot", "trend", "top", "rank"]) }
    private var latestListing: Aidoku.Listing? { listing(["latest", "update", "recent", "new"]) }

    public var canShowLatest: Bool { host.exports.contains("get_manga_list") && latestListing != nil }

    /// Runs the body on the queue of the source. When the user leaves the call, the queue is free for the next one.
    private func run<T: Sendable>(_ body: @escaping @Sendable () throws -> T) async throws -> T {
        let call = AidokuCall()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                host.queue.async { [host] in continuation.resume(with: Result { try host.perform(call, body) }) }
            }
        } onCancel: {
            call.cancel()
        }
    }

    private func page(_ data: Data) throws -> OnlinePage {
        var r = PostcardReader(data)
        let result = try Aidoku.MangaPageResult.read(&r)
        lock.withLock { for manga in result.entries { known[manga.key] = manga } }
        return OnlinePage(
            items: result.entries.map { OnlineSeries(id: $0.key, title: $0.title, cover: $0.cover.flatMap { URL(lenient: $0) }) },
            hasMore: result.hasNextPage
        )
    }

    private func list(_ listing: Aidoku.Listing, page number: Int) async throws -> OnlinePage {
        var w = PostcardWriter()
        listing.write(&w)
        let bytes = w.data
        return try page(try await run { [host] in try host.call("get_manga_list", [bytes, Int32(number)]) })
    }

    /// The search of the source. The query is raw UTF-8. With no filters, the list of filters is empty.
    private func browse(_ query: String?, page number: Int, filters: Data = Data([0x00])) async throws -> OnlinePage {
        let query = Data((query ?? "").utf8)
        return try page(try await run { [host] in try host.call("get_search_manga_list", [query, Int32(number), filters]) })
    }

    public func popular(page number: Int) async throws -> OnlinePage {
        if let popularListing, host.exports.contains("get_manga_list") { return try await list(popularListing, page: number) }
        return try await browse(nil, page: number)
    }

    public func latest(page number: Int) async throws -> OnlinePage {
        guard let latestListing else { return try await browse(nil, page: number) }
        return try await list(latestListing, page: number)
    }

    public func search(_ query: String, page number: Int) async throws -> OnlinePage {
        try await browse(query, page: number)
    }

    private func manga(_ series: OnlineSeries) -> Aidoku.Manga {
        lock.withLock { known[series.id] } ?? Aidoku.Manga(key: series.id, title: series.title, cover: series.cover?.absoluteString)
    }

    public func details(of series: OnlineSeries) async throws -> OnlineDetails {
        var w = PostcardWriter()
        manga(series).write(&w)
        let bytes = w.data
        let data = try await run { [host] in try host.call("get_manga_update", [bytes, true, true]) }
        var r = PostcardReader(data)
        let manga = try Aidoku.Manga.read(&r)
        var stored = manga
        stored.chapters = nil
        // A source gives the newest chapter first.
        let list = (manga.chapters ?? []).reversed()
        lock.withLock {
            known[manga.key] = stored
            // The source can give a series with another key than the app asked for.
            for key in Set([series.id, manga.key]) {
                for chapter in list { chapters[ChapterKey(series: key, chapter: chapter.key)] = chapter }
            }
        }
        let people = (manga.authors ?? []) + (manga.artists ?? []).filter { !(manga.authors ?? []).contains($0) }
        return OnlineDetails(
            series: OnlineSeries(id: manga.key, title: manga.title, cover: manga.cover.flatMap { URL(lenient: $0) } ?? series.cover),
            author: people.joined(separator: ", ").nonEmpty, summary: manga.description?.nonEmpty, status: manga.statusName,
            genres: manga.tags ?? [],
            // The digits of the number, because the value of 10.1 as a Double is 10.100000381469727.
            chapters: list.filter { !$0.locked }.map { chapter in
                OnlineChapter(
                    id: chapter.key, title: chapter.displayTitle, number: chapter.chapterNumber.flatMap { $0.isFinite ? Double(String($0)) : nil },
                    date: chapter.dateUploaded.map { Date(timeIntervalSince1970: TimeInterval($0)).formatted(.iso8601.year().month().day()) },
                    group: chapter.scanlators?.joined(separator: ", ")
                )
            }
        )
    }

    public func content(of chapter: OnlineChapter, in series: OnlineSeries) async throws -> ChapterContent {
        let key = ChapterKey(series: series.id, chapter: chapter.id)
        if lock.withLock({ chapters[key] }) == nil { _ = try await details(of: series) }
        var w = PostcardWriter()
        manga(series).write(&w)
        let mangaBytes = w.data
        var c = PostcardWriter()
        (lock.withLock { chapters[key] } ?? Aidoku.Chapter(key: chapter.id, title: chapter.title)).write(&c)
        let chapterBytes = c.data
        let host = host
        let hasImageRequest = host.exports.contains("get_image_request")
        let processes = host.exports.contains("process_page_image")
        let pages: [PreparedPage] = try await run { [self] in
            let data = try host.call("get_page_list", [mangaBytes, chapterBytes])
            var r = PostcardReader(data)
            let pages = try r.list { try Aidoku.Page.read(&$0) }
            guard !pages.isEmpty else { throw Self.noPages }
            let texts = pages.compactMap { page -> String? in if case let .text(text) = page.content { return text }; return nil }
            if !texts.isEmpty, texts.count == pages.count { return [.text(texts.joined(separator: "\n\n"))] }
            return pages.map { page in
                switch page.content {
                case let .url(url, context):
                    guard let target = URL(lenient: url) else { return .missing }
                    let request = hasImageRequest ? (try? imageRequest(url: url, context: context)) ?? plainRequest(target) : plainRequest(target)
                    return .request(request, context)
                case let .image(rid):
                    // The source drew the page itself. The host owns the image.
                    defer { host.destroy(rid) }
                    guard case let .image(picture)? = host.item(rid), let data = picture.fileData else { return .missing }
                    return .file(data)
                case let .zip(url, path):
                    return URL(lenient: url).map { .zip(plainRequest($0), path) } ?? .missing
                case let .text(text):
                    // The reader of a comic shows images only.
                    return AidokuImages.page(of: text).flatMap(AidokuImages.png).map { .file($0) } ?? .missing
                }
            }
        }
        if case let .text(text)? = pages.first { return .html(Self.html(fromMarkdown: text)) }
        let requests = pages.compactMap { if case let .request(request, _) = $0 { request } else { nil } }
        if !processes, requests.count == pages.count { return .pages(requests) }
        return .pages(try await processed(try await unzipped(pages), in: drawnFolder(series: series.id, chapter: chapter.id), process: processes))
    }

    /// Changes each page of a ZIP into its file. The pages of one ZIP need one download.
    private func unzipped(_ pages: [PreparedPage]) async throws -> [PreparedPage] {
        var paths: [URLRequest: Set<String>] = [:]
        for case let .zip(request, path) in pages { paths[request, default: []].insert(path) }
        var files: [URLRequest: [String: Data]] = [:]
        for (request, wanted) in paths {
            let (data, response) = try await fetcher(request)
            guard (200..<300).contains(response.statusCode) else { throw URLError(.badServerResponse) }
            let zip = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
            defer { try? FileManager.default.removeItem(at: zip) }
            try data.write(to: zip)
            try ArchiveReader.forEachFile(in: zip) { entry, read in
                if wanted.contains(entry.path) { files[request, default: [:]][entry.path] = try read() }
            }
        }
        return pages.map { page in
            guard case let .zip(request, path) = page else { return page }
            return files[request]?[path].map { .file($0) } ?? .missing
        }
    }

    private static let noPages = AidokuHost.Failure.message("The source gave no page that Asabunko can show.")

    /// A page of the list before the reader gets it.
    private enum PreparedPage: @unchecked Sendable {
        case text(String)
        case request(URLRequest, [String: String]?)
        case file(Data)
        /// The request of a ZIP, and the path of the page in it.
        case zip(URLRequest, String)
        /// A page that cannot show. It keeps its place, so that the numbers of the other pages are correct.
        case missing
    }

    /// The pages of the sources that are files and not requests.
    private static let allPages = FileManager.default.temporaryDirectory.appendingPathComponent("aidoku-pages", isDirectory: true)

    /// The first source of a run of the app removes the pages of the last run. No reader shows them then.
    private static let removesOldPages: Void = { try? FileManager.default.removeItem(at: allPages) }()

    /// The folder of the pages of one chapter that are files.
    private func drawnFolder(series: String, chapter: String) -> URL {
        Self.allPages.appendingPathComponent(info.id.replacingOccurrences(of: "/", with: "_"), isDirectory: true)
            .appendingPathComponent(Self.hash(Data("\(series)\n\(chapter)".utf8)), isDirectory: true)
    }

    private static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    /// Writes a page into the folder of its chapter. The same page gets the same name each time, and a page that
    /// changed gets a new name, because the reader keeps the images by their URL.
    private static func write(_ page: Data, index: Int, in folder: URL) throws -> URLRequest {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("\(index)-\(hash(page)).png")
        try page.write(to: file, options: .atomic)
        return URLRequest(url: file)
    }

    /// Removes the pages of the older chapters of the source. The last four chapters stay, and also each chapter of
    /// the last hour, because a reader can show a chapter while the downloads get many others.
    private static func removeOldChapters(besides folder: URL) {
        let manager = FileManager.default
        try? manager.setAttributes([.modificationDate: Date()], ofItemAtPath: folder.path)
        let chapters = (try? manager.contentsOfDirectory(at: folder.deletingLastPathComponent(), includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let dated = chapters.map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast) }
        for (chapter, date) in dated.sorted(by: { $0.1 > $1.1 }).dropFirst(4) where date.timeIntervalSinceNow < -60 * 60 {
            try? manager.removeItem(at: chapter)
        }
    }

    /// Downloads the images of a source that changes its pages, and gives each image to `process_page_image`,
    /// which can put the parts of a page in order again. The reader gets the result as files.
    private func processed(_ pages: [PreparedPage], in folder: URL, process: Bool) async throws -> [URLRequest] {
        let missing = pages.filter { page in
            switch page {
            case .text, .zip, .missing: true
            case .request, .file: false
            }
        }
        guard missing.count < pages.count else { throw Self.noPages }
        // A full chapter can be too large for the memory, so a small group of pages goes at a time.
        let size = 8
        var requests: [URLRequest] = []
        for start in stride(from: 0, to: pages.count, by: size) {
            requests += try await processed(Array(pages.enumerated())[start..<min(start + size, pages.count)], in: folder, process: process)
        }
        Self.removeOldChapters(besides: folder)
        return requests
    }

    /// One group of pages, each with its number in the chapter.
    private func processed(_ pages: ArraySlice<(offset: Int, element: PreparedPage)>, in folder: URL, process: Bool) async throws -> [URLRequest] {
        let fetcher = fetcher
        // The downloads run at the same time. The drawing runs on the queue of the source.
        let downloads = await withTaskGroup(of: (Int, Data?, HTTPURLResponse?).self) { group in
            for (index, page) in pages {
                guard case let .request(request, _) = page, process else { continue }
                group.addTask {
                    guard let (data, response) = try? await fetcher(request) else { return (index, nil, nil) }
                    return (index, data, response)
                }
            }
            var all: [Int: (Data, HTTPURLResponse)] = [:]
            for await (index, data, response) in group { if let data, let response { all[index] = (data, response) } }
            return all
        }
        let host = host
        return try await run {
            var requests: [URLRequest] = []
            for (index, page) in pages {
                switch page {
                case let .file(png):
                    requests.append(try Self.write(png, index: index, in: folder))
                case let .request(request, context):
                    guard let (data, response) = downloads[index] else {
                        requests.append(request)
                        continue
                    }
                    let rid = host.add(.image(AidokuPicture(data: data)))
                    var w = PostcardWriter()
                    w.unsigned(response.statusCode)
                    Aidoku.writeMap(response.allHeaderFields.reduce(into: [:]) { $0["\($1.key)"] = "\($1.value)" }, &w)
                    w.option(request.url?.absoluteString) { $0.string($1) }
                    Aidoku.writeMap(request.allHTTPHeaderFields ?? [:], &w)
                    w.signed(Int(rid))
                    let arguments: [Any] = [w.data, Self.argument(context)]
                    defer { host.destroy(rid) }
                    // A page that the source cannot process shows as the site gives it.
                    guard let answer = try? host.call("process_page_image", arguments) else {
                        requests.append(request)
                        continue
                    }
                    var r = PostcardReader(answer)
                    let drawn = Int32(truncatingIfNeeded: (try? r.signed()) ?? -1)
                    defer { if drawn != rid { host.destroy(drawn) } }
                    guard case let .image(result)? = host.item(drawn), let png = result.fileData, AidokuImages.decode(png) != nil else {
                        requests.append(request)
                        continue
                    }
                    requests.append(try Self.write(png, index: index, in: folder))
                case .text, .zip, .missing:
                    // This file does not exist. The reader shows a page that did not load, and a download fails.
                    requests.append(URLRequest(url: folder.appendingPathComponent("missing-\(index)")))
                }
            }
            return requests
        }
    }

    /// The context of a page as an argument of a call. A page with no context gives -1.
    private static func argument(_ context: [String: String]?) -> Any {
        guard let context else { return Int32(-1) }
        var w = PostcardWriter()
        Aidoku.writeMap(context, &w)
        return w.data
    }

    private func imageRequest(url: String, context: [String: String]?) throws -> URLRequest? {
        var w = PostcardWriter()
        w.string(url)
        let data = try host.call("get_image_request", [w.data, Self.argument(context)])
        var r = PostcardReader(data)
        let rid = Int32(truncatingIfNeeded: try r.signed())
        defer { host.destroy(rid) }
        guard case let .request(request)? = host.item(rid) else { return nil }
        return request.urlRequest
    }

    private func plainRequest(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        if let address = baseURL?.absoluteString { request.setValue(address.hasSuffix("/") ? address : address + "/", forHTTPHeaderField: "Referer") }
        return request
    }

    /// A cover with the referer of the site, which many sites ask for.
    public func imageRequest(_ url: URL) -> URLRequest { plainRequest(url) }

    /// The text of a novel source is Markdown. Paragraphs, headings, bold, and italic are enough for a chapter.
    static func html(fromMarkdown text: String) -> String {
        text.components(separatedBy: "\n\n").map { block -> String in
            var line = XHTML.escape(block.trimmingCharacters(in: .whitespacesAndNewlines))
            guard !line.isEmpty else { return "" }
            line = line.replacingOccurrences(of: "\\*\\*(.+?)\\*\\*", with: "<b>$1</b>", options: .regularExpression)
            line = line.replacingOccurrences(of: "\\*(.+?)\\*", with: "<i>$1</i>", options: .regularExpression)
            line = line.replacingOccurrences(of: "\n", with: "<br/>")
            if line.hasPrefix("### ") { return "<h4>\(line.dropFirst(4))</h4>" }
            if line.hasPrefix("## ") { return "<h3>\(line.dropFirst(3))</h3>" }
            if line.hasPrefix("# ") { return "<h2>\(line.dropFirst(2))</h2>" }
            return "<p>\(line)</p>"
        }.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}
