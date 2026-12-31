import AsaCore
import Foundation

/// The fetcher of the JavaScript and WebAssembly sources: the session of the app.
let appFetcher: Fetcher = { request in
    var request = request
    if request.value(forHTTPHeaderField: "User-Agent") == nil { request.setValue(Network.userAgent, forHTTPHeaderField: "User-Agent") }
    let (data, response) = try await Network.session.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
    BrowserChecks.inspect(http, data: data)
    return (data, http)
}

/// Why a chapter of a novel cannot open.
enum ChapterFault: LocalizedError {
    case missing
    case sourceGone
    case notText
    case notPages

    var errorDescription: String? {
        switch self {
        case .missing: String(localized: "The file of the chapter is not on this device.")
        case .sourceGone: String(localized: "The source of this book is not installed. Add its list again in Settings, Sources.")
        case .notText: String(localized: "The source gave images for this chapter, not text.")
        case .notPages: String(localized: "The source gave text for this chapter, not pages.")
        }
    }
}

/// The sources that the app has loaded in this session, by the ID of their installation.
/// A source runs a JavaScript context or a WebAssembly instance, so the sources that the user did not
/// use for the longest time leave the memory when there are many.
@MainActor
final class LoadedSources {
    static let shared = LoadedSources()
    private var sources: [String: OnlineSource] = [:]
    /// The IDs from the last used to the most recently used.
    private var order: [String] = []
    /// The loads that run now, so that two screens that ask for one source get one runtime.
    var loading: [String: Task<OnlineSource, Error>] = [:]
    static let limit = 24

    func get(_ id: String) -> OnlineSource? {
        guard let source = sources[id] else { return nil }
        order.removeAll { $0 == id }
        order.append(id)
        return source
    }

    func set(_ id: String, _ source: OnlineSource) {
        sources[id] = source
        order.removeAll { $0 == id }
        order.append(id)
        while order.count > Self.limit { sources[order.removeFirst()] = nil }
    }

    func remove(_ id: String) {
        sources[id] = nil
        order.removeAll { $0 == id }
    }
}

extension AppModel {
    private var pluginsFolder: URL { Self.defaultRoot.appendingPathComponent("Sources", isDirectory: true) }

    private func codeFile(of installed: InstalledSource) -> URL {
        let safe = installed.info.id.replacingOccurrences(of: "/", with: "_")
        return pluginsFolder.appendingPathComponent(installed.list.uuidString).appendingPathComponent(safe + ".code")
    }

    /// The name of the entry of a source in the Keychain, for its secret values.
    nonisolated private static func secretName(of installed: InstalledSource) -> String { "source." + installed.id }

    private static func secrets(of installed: InstalledSource) -> SourceSecrets {
        let name = secretName(of: installed)
        return SourceSecrets(read: { Keychain.secret(name) }, write: { Keychain.setSecret($0, for: name) })
    }

    /// The fetcher of a server with an account: it adds the user name and the password of its line.
    nonisolated static func fetcher(for link: SourceLink) -> Fetcher {
        { request in
            var request = request
            let signed = AppModel.request(request.url!, source: link)
            if let value = signed.value(forHTTPHeaderField: "Authorization") { request.setValue(value, forHTTPHeaderField: "Authorization") }
            return try await appFetcher(request)
        }
    }

    /// The sources in a list of the source list.
    func sources(in link: SourceLink) async throws -> [SourceInfo] {
        switch link.kind {
        case .lnreader:
            return try LNReaderIndex.parse(try await Network.data(for: AppModel.request(link.url, source: link)))
        case .suwayomi:
            return try await SuwayomiServer(base: link.url, fetcher: Self.fetcher(for: link)).sources()
        case .aidoku:
            return try AidokuIndex.parse(try await Network.data(for: AppModel.request(link.url, source: link)), url: link.url)
        case .paperback:
            // The URL of a repository can be its folder or its versioning.json.
            let url = link.url.pathExtension == "json" ? link.url : link.url.appendingPathComponent("versioning.json")
            return try PaperbackIndex.parse(try await Network.data(for: AppModel.request(url, source: link)), url: url)
        default:
            return []
        }
    }

    private func link(of installed: InstalledSource) -> SourceLink? {
        library.sources.first { $0.id == installed.list }
    }

    func isInstalled(_ info: SourceInfo, from link: SourceLink) -> Bool {
        library.installed.contains { $0.list == link.id && $0.info.id == info.id }
    }

    /// Downloads the code of a source and keeps it on the device.
    func install(_ info: SourceInfo, from link: SourceLink) async throws {
        let installed = InstalledSource(list: link.id, info: info)
        // The user can remove the line while the code downloads. A source with no line cannot run.
        func lineIsHere() -> Bool { library.sources.contains { $0.id == link.id } }
        // A source of a server runs on the server, so it has no code on the device.
        if link.kind != .suwayomi {
            let code = try await Network.data(for: URLRequest(url: info.code))
            guard lineIsHere() else { return }
            let file = codeFile(of: installed)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try code.write(to: file, options: .atomic)
        }
        guard lineIsHere() else { return }
        LoadedSources.shared.remove(installed.id)
        changeLibrary { library in
            library.installed.removeAll { $0.id == installed.id }
            library.installed.append(installed)
        }
    }

    func uninstall(_ installed: InstalledSource) {
        try? FileManager.default.removeItem(at: codeFile(of: installed))
        try? FileManager.default.removeItem(at: codeFile(of: installed).deletingPathExtension().appendingPathExtension("settings.json"))
        Keychain.setSecret(nil, for: Self.secretName(of: installed))
        LoadedSources.shared.remove(installed.id)
        changeLibrary { $0.installed.removeAll { $0.id == installed.id } }
    }

    func kind(of installed: InstalledSource) -> SourceKind? {
        library.sources.first { $0.id == installed.list }?.kind
    }

    /// The source. The app keeps the last loaded sources in memory, so a source loads again only after many others.
    func load(_ installed: InstalledSource) async throws -> OnlineSource {
        let loaded = LoadedSources.shared
        if let source = loaded.get(installed.id) { return source }
        if let running = loaded.loading[installed.id] { return try await running.value }
        let task = Task { try await makeSource(installed) }
        loaded.loading[installed.id] = task
        defer { loaded.loading[installed.id] = nil }
        let source = try await task.value
        loaded.set(installed.id, source)
        return source
    }

    private func makeSource(_ installed: InstalledSource) async throws -> OnlineSource {
        let source: OnlineSource
        switch kind(of: installed) {
        case .lnreader:
            let file = codeFile(of: installed)
            let code = try Data(contentsOf: file)
            source = try await LNReaderPlugin(
                info: installed.info, code: String(decoding: code, as: UTF8.self),
                settings: file.deletingPathExtension().appendingPathExtension("settings.json"),
                secrets: Self.secrets(of: installed), fetcher: appFetcher
            )
        case .paperback:
            let file = codeFile(of: installed)
            let code = String(decoding: try Data(contentsOf: file), as: UTF8.self)
            source = try await PaperbackExtension(
                info: installed.info, code: code, stateFile: file.deletingPathExtension().appendingPathExtension("settings.json"),
                secrets: Self.secrets(of: installed),
                userAgent: Network.userAgent, fetcher: appFetcher
            )
        case .aidoku:
            let file = codeFile(of: installed)
            let settings = file.deletingPathExtension().appendingPathExtension("settings.json")
            let secrets = Self.secrets(of: installed)
            source = try await Task.detached {
                try AidokuSource(info: installed.info, package: file, settings: settings, secrets: secrets, fetcher: appFetcher)
            }.value
        case .suwayomi:
            guard let link = link(of: installed) else { throw SuwayomiServer.Failure.graphQL(String(localized: "The server is not in the source list.")) }
            source = SuwayomiSource(info: installed.info, server: SuwayomiServer(base: link.url, fetcher: Self.fetcher(for: link))) { request in
                var request = request
                if let value = AppModel.request(request.url!, source: link).value(forHTTPHeaderField: "Authorization") {
                    request.setValue(value, forHTTPHeaderField: "Authorization")
                }
                return request
            }
        default:
            throw JSRuntimeError.script(String(localized: "Asabunko cannot run this kind of source."))
        }
        return source
    }

    /// The source of a book, when the book comes from an installed source.
    func installed(for book: Book) -> InstalledSource? {
        guard let origin = book.origin else { return nil }
        return library.installed.first { $0.list == origin.list && $0.info.id == origin.source }
    }

    // MARK: Online books

    /// Adds a series or a novel of a source to the library, with its chapters and its cover.
    /// With `listed` false, the book only keeps the place of the user. It is not in the read list.
    @discardableResult
    func add(_ details: OnlineDetails, from installed: InstalledSource, listed: Bool) async throws -> Book {
        let origin = BookOrigin(list: installed.list, source: installed.info.id, series: details.series.id)
        if let book = library.book(from: origin) {
            if listed && !book.listed { update(book.id) { $0.listed = true } }
            return self.book(book.id) ?? book
        }
        // A second tap while the first add runs gets the same book.
        if let running = adding[origin] {
            let book = try await running.value
            if listed && !book.listed { update(book.id) { $0.listed = true } }
            return self.book(book.id) ?? book
        }
        let task = Task { try await addNew(details, origin: origin, from: installed, listed: listed) }
        adding[origin] = task
        defer { adding[origin] = nil }
        return try await task.value
    }

    private func addNew(_ details: OnlineDetails, origin: BookOrigin, from installed: InstalledSource, listed: Bool) async throws -> Book {
        let source = try await load(installed)
        let id = UUID()
        let folder = folder(of: id)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("chapters"), withIntermediateDirectories: true)
        var novel = Novel(title: details.series.title, author: details.author, summary: details.summary, chapters: [])
        novel.merge(details.chapters)
        try novel.save(to: folder)
        if let cover = details.series.cover,
           let (data, _) = try? await Network.session.data(for: source.imageRequest(cover)) {
            let original = folder.appendingPathComponent("cover-original")
            try? data.write(to: original)
            try? Thumbnail.make(from: original, to: folder.appendingPathComponent("cover.jpg"))
            try? FileManager.default.removeItem(at: original)
        }
        let book = Book(
            id: id, title: details.series.title, author: details.author, summary: details.summary,
            format: (details.isNovel ?? installed.info.novels) ? .novel : .series, fileName: installed.info.name,
            pageCount: novel.chapters.count, origin: origin, listed: listed
        )
        changeLibrary { $0.books.append(book) }
        return book
    }

    /// Moves a book of the library to another source of the same title. The place of the user goes to the
    /// chapter with the same number in the new source. The chapters of the old source leave the device.
    func move(_ book: Book, to installed: InstalledSource, details: OnlineDetails) throws {
        // A move to a source with no chapters loses the place of the user.
        guard !details.chapters.isEmpty else { throw ChapterFault.missing }
        let folder = folder(of: book)
        let old = novel(of: book)
        downloads.cancel(book.id)
        var fresh = Novel(title: old?.title ?? book.title, author: details.author ?? old?.author, summary: details.summary ?? old?.summary, chapters: [])
        fresh.merge(details.chapters)
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("chapters"))
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("chapters"), withIntermediateDirectories: true)
        try fresh.save(to: folder)
        let places = ChapterGroups.places(from: (old?.chapters ?? []).map { $0.title ?? "" }, in: fresh.chapters.map { $0.title ?? "" })
        changeLibrary { $0.changeSource(of: book.id, to: places) }
        update(book.id) { moved in
            moved.origin = BookOrigin(list: installed.list, source: installed.info.id, series: details.series.id)
            moved.fileName = installed.info.name
            moved.pageCount = fresh.chapters.count
            moved.page = min(moved.page, fresh.chapters.count - 1)
            // A finished book stays finished when the new source has no chapter after the last one of the user.
            moved.finished = moved.finished && moved.page == fresh.chapters.count - 1
            if !moved.finished { moved.position = 0 }
        }
        downloads.touch()
    }

    /// Asks the source for new chapters of a book. It gives the number of new chapters.
    @discardableResult
    func refresh(_ book: Book) async throws -> Int {
        guard let installed = installed(for: book), let origin = book.origin else { return 0 }
        let source = try await load(installed)
        return try merge(try await source.details(of: OnlineSeries(id: origin.series, title: book.title)), into: book)
    }

    /// Adds the new chapters of an answer to a book, and gives their number. `book` is the book of the time of the question:
    /// when it moved to another source since then, the answer is not about it.
    @discardableResult
    func merge(_ details: OnlineDetails, into book: Book) throws -> Int {
        guard self.book(book.id)?.origin == book.origin else { return 0 }
        // The novel in memory saves a read of the file. The merge works on a copy.
        guard var novel = novel(of: book) else { throw ChapterFault.missing }
        let merged = novel.merge(details.chapters)
        if !merged.added.isEmpty {
            try novel.save(to: folder(of: book))
            // A new chapter can come between two old ones. Then the places in the chapters after it move.
            downloads.moveChapters(of: book.id, to: merged.places)
            changeLibrary { $0.moveChapters(of: book.id, to: merged.places) }
            update(book.id) { $0.pageCount = novel.chapters.count; $0.finished = false }
            // The new chapters go into the updates.
            let new = merged.added.map { (index: $0, title: novel.chapters[$0].title) }
            let waits: Bool? = self.book(book.id)?.autoDownload == true ? true : nil
            changeLibrary { $0.record(new, of: book.id, waits: waits) }
            downloadWaitingChapters()
        }
        return merged.added.count
    }

    /// The file of a chapter of an online novel. It downloads the chapter the first time.
    func chapterFile(of book: Book, index: Int) async throws -> URL {
        let folder = folder(of: book)
        // The novel in memory, so that the open of a chapter does not read the whole list of chapters again.
        guard let novel = novel(of: book), novel.chapters.indices.contains(index) else { throw ChapterFault.missing }
        let chapter = novel.chapters[index]
        let file = folder.appendingPathComponent(chapter.path)
        if FileManager.default.fileExists(atPath: file.path) { return file }
        guard let remote = chapter.remote, let origin = book.origin else { throw ChapterFault.missing }
        guard let installed = installed(for: book) else { throw ChapterFault.sourceGone }
        let source = try await load(installed)
        let content = try await source.content(
            of: OnlineChapter(id: remote, title: chapter.title ?? ""), in: OnlineSeries(id: origin.series, title: book.title)
        )
        guard case let .html(html) = content else { throw ChapterFault.notText }
        let heading = chapter.title.map { "<h2>\(XHTML.escape($0))</h2>\n" } ?? ""
        let page = "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><title>\(XHTML.escape(chapter.title ?? ""))</title></head><body>\n\(heading)\(html)\n</body></html>"
        // The user can remove the downloads or move the book to another source while the source answers. Then no file comes back.
        try Task.checkCancellation()
        guard self.book(book.id)?.origin == book.origin else { throw CancellationError() }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(page.utf8).write(to: file, options: .atomic)
        return file
    }
}

// MARK: Search in all sources

extension AppModel {
    /// Searches some sources at the same time. `found` gets the first results of each source when it answers, or nil when it failed.
    func search(_ query: String, in sources: [InstalledSource], limit: Int = 12, found: @MainActor (String, [OnlineSeries]?) -> Void) async {
        await withTaskGroup(of: (String, [OnlineSeries]?).self) { group in
            func ask(_ installed: InstalledSource) -> @MainActor @Sendable () async -> (String, [OnlineSeries]?) {
                {
                    guard let source = try? await self.load(installed),
                          let page = try? await source.search(query, page: 1)
                    else { return (installed.id, nil) }
                    return (installed.id, Array(page.items.prefix(limit)))
                }
            }
            for (index, installed) in sources.enumerated() {
                // Six sources answer at the same time.
                if index >= 6, let (id, items) = await group.next() {
                    if Task.isCancelled { group.cancelAll(); return }
                    found(id, items)
                }
                group.addTask(operation: ask(installed))
            }
            for await (id, items) in group {
                if Task.isCancelled { group.cancelAll(); return }
                found(id, items)
            }
        }
    }

    /// The results of each source, in one list for each source.
    func search(_ query: String, in sources: [InstalledSource], limit: Int) async -> [[SearchHit]] {
        var all: [[SearchHit]] = []
        await search(query, in: sources, limit: limit) { id, items in
            all.append((items ?? []).map { SearchHit(source: id, series: $0) })
        }
        return all
    }
}
