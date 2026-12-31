import AsaCore
import Foundation
import Observation

/// The state of the app: the library and the files of each book.
@MainActor
@Observable
final class AppModel {
    private(set) var library = Library()
    /// The fault of the last load or import, for an alert.
    var fault: String?
    /// The files that wait for import, and the number that the app imported.
    private(set) var importing: (done: Int, total: Int)?
    /// The downloads of the chapters of online series.
    let downloads = Downloads()
    /// The popular and the latest titles of the installed sources.
    let discover = DiscoverFeed()
    /// The install of the sources of new lines: the sources that installed, of all of them.
    private(set) var sourceSetup: (done: Int, total: Int)?
    /// The update of the sources after the last save of the source list.
    @ObservationIgnored private var setUpTask: Task<Void, Never>?
    /// The look of this day for new versions of the sources.
    @ObservationIgnored private var updateTask: Task<Void, Never>?
    /// The key of the time of the last look for new versions, in seconds.
    private static let lookedKey = "sources.looked"
    /// A book that a screen must open, such as the book of a notification that the user tapped.
    var openRequest: Book.ID?

    private let root: URL
    private var libraryFile: URL { root.appendingPathComponent("library.json") }
    private var booksFolder: URL { root.appendingPathComponent("Books", isDirectory: true) }

    /// True when the library file did not load. Then no save writes over it, until the user
    /// restores a backup or starts a new library.
    private(set) var libraryLocked = false
    private var saveTask: Task<Void, Never>?
    /// The novels that the app read, with the date of their file.
    @ObservationIgnored private var novels: [Book.ID: (date: Date?, novel: Novel)] = [:]
    /// The last shelf that the widget got, so that a save does not read the file of the widget again.
    @ObservationIgnored var shelf: Shelf?
    /// The books of the catalogs that download now.
    private(set) var downloadingPublications: Set<BookOrigin> = []
    /// The adds of online books that run now, so that two taps add one book.
    var adding: [BookOrigin: Task<Book, Error>] = [:]

    init(root: URL = AppModel.defaultRoot) {
        self.root = root
        do {
            library = try LibraryStore.load(from: libraryFile)
        } catch LibraryError.newerForm {
            libraryLocked = true
            fault = String(localized: "A newer version of Asabunko wrote this library. Update the app to open it. Asabunko does not change the file.")
        } catch {
            libraryLocked = true
            let copy = try? LibraryStore.keepBroken(libraryFile)
            fault = if let copy {
                String(localized: "The library file cannot be read. Asabunko does not change it, and keeps a copy as \(copy.lastPathComponent). Restore a backup, or start a new library in Settings.")
            } else {
                String(localized: "The library file cannot be read. Asabunko does not change it. Restore a backup, or start a new library in Settings.")
            }
        }
    }

    /// Goes on with the downloads that waited when the app stopped. A library that did not load has no books for them.
    func resumeDownloads() {
        guard !libraryLocked else { return }
        downloads.resume(from: root.appendingPathComponent("downloads.json"), app: self)
    }

    func unlockLibrary() { libraryLocked = false }

    /// Starts an empty library in place of a file that did not load. The copy of the old file stays.
    func startNewLibrary() {
        libraryLocked = false
        library = Library()
        save()
    }

    /// The folder of the library. A UI test gives an empty folder in ASABUNKO_ROOT.
    static var defaultRoot: URL {
        if let path = ProcessInfo.processInfo.environment["ASABUNKO_ROOT"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return URL.applicationSupportDirectory.appendingPathComponent("Asabunko", isDirectory: true)
    }

    // MARK: Books

    func folder(of book: Book) -> URL { folder(of: book.id) }

    /// The folder of a book, also of a book that is not in the library now.
    func folder(of id: Book.ID) -> URL {
        booksFolder.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    func cover(of book: Book) -> URL {
        folder(of: book).appendingPathComponent("cover.jpg")
    }

    func pages(of book: Book) -> [URL] {
        ComicImporter.pages(in: folder(of: book))
    }

    /// The chapters of a novel or a series. The novel stays in memory until its file changes, because
    /// the library and the chapter lists ask for it in each redraw, and a long series has a large file.
    func novel(of book: Book) -> Novel? {
        let file = folder(of: book).appendingPathComponent(Novel.fileName)
        let date = (try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate]) as? Date
        if let cached = novels[book.id], cached.date == date { return cached.novel }
        guard let novel = try? Novel.load(from: folder(of: book)) else { return nil }
        novels[book.id] = (date, novel)
        return novel
    }

    func book(_ id: Book.ID) -> Book? {
        library.books.first { $0.id == id }
    }

    func mode(of book: Book) -> ReadingMode {
        library.mode(of: book)
    }

    /// The key of the private reading: while it is on, a read does not go into the history or into Continue reading.
    static let privateReadingKey = "reading.private"

    func update(_ id: Book.ID, _ change: (inout Book) -> Void) {
        guard let index = library.books.firstIndex(where: { $0.id == id }) else { return }
        let before = library.books[index].lastRead
        let place = (library.books[index].page, library.books[index].finished)
        change(&library.books[index])
        // A change of the time of the last read is a read. It goes into the history, one entry for each chapter.
        let book = library.books[index]
        if book.lastRead != before, book.lastRead != nil {
            if UserDefaults.standard.bool(forKey: Self.privateReadingKey) {
                library.books[index].lastRead = before
            } else {
                library.noteVisit(of: id, place: book.format == .novel || book.format == .series ? book.page : 0)
            }
        }
        // A new place goes to the trackers of the book, except in private reading.
        if (book.page, book.finished) != place, !UserDefaults.standard.bool(forKey: Self.privateReadingKey) { sendProgress(of: id) }
        save()
    }

    func setDefaultMode(_ mode: ReadingMode) {
        library.defaultMode = mode
        save()
    }

    func delete(_ book: Book) {
        downloads.cancel(book.id)
        library.books.removeAll { $0.id == book.id }
        try? FileManager.default.removeItem(at: folder(of: book))
        save()
    }

    /// Removes the folder of a book that is not in the library.
    func removeFolder(of id: Book.ID) {
        guard book(id) == nil else { return }
        try? FileManager.default.removeItem(at: folder(of: id))
    }

    // MARK: Import

    /// Imports each file or folder. A fault stops only its own file. `publication` is the entry of a catalog that gave the file.
    func importItems(_ urls: [URL], publication: BookOrigin? = nil) async {
        guard !urls.isEmpty else { return }
        // No save writes the library now, so the book would not be there after the next start.
        guard !libraryLocked else {
            // An alert that shows does not change its text, so this message waits for the one about the library.
            while fault != nil { try? await Task.sleep(for: .milliseconds(200)) }
            fault = String(localized: "Asabunko did not import the file, because it could not open the library. Restore a backup, or start a new library in Settings.")
            return
        }
        importing = (0, urls.count)
        var failed: [String] = []
        for (index, url) in urls.enumerated() {
            let id = UUID()
            let folder = booksFolder.appendingPathComponent(id.uuidString, isDirectory: true)
            let result = await Task.detached(priority: .userInitiated) { () -> Result<ImportedBook, Error> in
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                do {
                    return .success(try BookImporter.importBook(from: url, into: folder))
                } catch {
                    return .failure(error)
                }
            }.value
            switch result {
            case let .success(imported):
                library.books.append(Book(
                    id: id, title: imported.title, author: imported.author, summary: imported.summary,
                    format: imported.format, fileName: url.lastPathComponent, pageCount: imported.pageCount, mode: imported.mode, publication: publication
                ))
                save()
            case let .failure(error):
                failed.append("\(url.lastPathComponent): \(Self.describe(error))")
            }
            importing = (index + 1, urls.count)
        }
        importing = nil
        if !failed.isEmpty { fault = String(localized: "Some files were not imported.") + "\n\n" + failed.joined(separator: "\n") }
    }

    private static func describe(_ error: Error) -> String {
        switch error {
        case ImportError.noPages: String(localized: "The file has no images.")
        case let ImportError.unsupported(ext): String(localized: "Asabunko cannot read .\(ext) files yet.")
        case ArchiveError.cannotOpen, ArchiveError.cannotRead: String(localized: "The archive is damaged or locked with a password.")
        case EPUBImporter.Failure.encrypted: String(localized: "The book has DRM. Asabunko reads only books with no DRM.")
        case EPUBImporter.Failure.noPackage: String(localized: "The book is damaged. It has no package file.")
        case EPUBImporter.Failure.noChapters: String(localized: "The book has no chapters.")
        case MOBIImporter.Failure.encrypted: String(localized: "The Kindle book has DRM. Asabunko reads only books with no DRM.")
        case MOBIImporter.Failure.unsupportedCompression: String(localized: "The Kindle book uses the compression of the Kindle store, which Asabunko cannot read.")
        case MOBIImporter.Failure.notMOBI: String(localized: "The file is not a MOBI or AZW3 book.")
        case MOBIImporter.Failure.noText: String(localized: "The Kindle book has no text.")
        case PDFImporter.Failure.locked: String(localized: "The PDF needs a password. Remove the password, then import it again.")
        case PDFImporter.Failure.notPDF: String(localized: "The file is not a PDF.")
        case PDFImporter.Failure.noPages: String(localized: "The PDF has no pages.")
        default: error.localizedDescription
        }
    }

    // MARK: Sources

    /// Replaces the source list with the text of the paste box. A password goes to the Keychain.
    /// A line with a user name and no password keeps the password that the Keychain has.
    @discardableResult
    func saveSources(_ text: String) -> [SourceLink] {
        let lines = SourceList.parse(text, existing: library.sources)
        let kept = Set(lines.map(\.link.id))
        for old in library.sources where !kept.contains(old.id) { Keychain.setPassword(nil, for: old.id) }
        for line in lines where line.password != nil { Keychain.setPassword(line.password, for: line.link.id) }
        library.sources = lines.map(\.link)
        // The sources of a line that the user removed go too.
        for installed in library.installed where !kept.contains(installed.list) { uninstall(installed) }
        save()
        // Each save brings each list up to date. It stops the work of the save before it and waits for its end,
        // so a source does not install two times.
        let links = library.sources
        let previous = [setUpTask, updateTask]
        for task in previous { task?.cancel() }
        setUpTask = Task {
            for task in previous { await task?.value }
            await setUp(links)
        }
        return library.sources
    }

    /// Finds the kind of each line and brings the sources of each list up to date, with no question.
    /// The English sources that are not on the device go in, the installed sources get the version of the list,
    /// and the sources that left a list go out.
    /// The other sources stay as they are.
    func setUp(_ links: [SourceLink]) async {
        var failed: [String] = []
        for var link in links {
            if Task.isCancelled { return }
            if link.kind == nil {
                guard let kind = try? await detect(link) else {
                    failed.append(link.shortAddress)
                    continue
                }
                learn(link.id, kind: kind, name: nil)
                link.kind = kind
            }
            guard link.kind != .opds else { continue }
            let infos: [SourceInfo]
            do {
                infos = try await sources(in: link)
            } catch {
                failed.append(link.name ?? link.shortAddress)
                continue
            }
            if Task.isCancelled { return }
            let adult = UserDefaults.standard.bool(forKey: "browse.adult")
            let mine = library.installed.filter { $0.list == link.id }
            let plan = SourceLanguages.sync(infos, installed: mine.map(\.info), adult: adult)
            for installed in mine where plan.remove.contains(installed.info.id) { uninstall(installed) }
            await installAll(plan.install, updates: plan.update, from: link)
        }
        if Task.isCancelled { return }
        // A book of a line that the user removed and added again finds its source.
        changeLibrary { $0.relinkOrphans() }
        if !failed.isEmpty { fault = String(localized: "Asabunko could not read \(failed.joined(separator: ", ")).") }
    }

    /// Gives the installed sources the versions of their lists, one time a day. It installs no other source, and it
    /// removes none. The app does it by itself, so a list that does not answer shows no fault.
    func updateSourcesSoon() {
        let now = Date.now.timeIntervalSince1970
        let looked = UserDefaults.standard.double(forKey: Self.lookedKey)
        let lists = Set(library.installed.map(\.list))
        let links = library.sources.filter { lists.contains($0.id) && $0.kind != nil }
        guard !links.isEmpty, updateTask == nil, !(0..<24 * 3600).contains(now - looked) else { return }
        let setUp = setUpTask
        updateTask = Task {
            defer { updateTask = nil }
            await setUp?.value
            // The kind of the network is known some moments after the start.
            for _ in 0..<10 where !mayDownloadNow && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(500)) }
            guard mayDownloadNow else { return }
            for link in links where !Task.isCancelled {
                guard let infos = try? await sources(in: link) else { continue }
                let mine = library.installed.filter { $0.list == link.id }.map(\.info)
                await installAll([], updates: SourceLanguages.sync(infos, installed: mine, adult: false).update, from: link)
                // With no network, the next start asks again.
                UserDefaults.standard.set(now, forKey: Self.lookedKey)
            }
        }
    }

    /// Installs and updates some sources at the same time, and counts them. A source that does not install stays out,
    /// a source that does not update keeps its old version, and the others go on.
    private func installAll(_ new: [SourceInfo], updates: [SourceInfo], from link: SourceLink) async {
        let work = updates.map { (info: $0, isUpdate: true) } + new.map { (info: $0, isUpdate: false) }
        guard !work.isEmpty else { return }
        sourceSetup = (0, work.count)
        defer { sourceSetup = nil }
        let total = work.count
        // Four installs run at the same time.
        for start in stride(from: 0, to: total, by: 4) where !Task.isCancelled {
            let part = Array(work[start..<min(start + 4, total)])
            await withTaskGroup(of: Void.self) { group in
                for (info, isUpdate) in part {
                    group.addTask {
                        if isUpdate { try? await self.update(info, from: link) } else { try? await self.install(info, from: link) }
                    }
                }
            }
            sourceSetup = (min(start + 4, total), total)
        }
    }

    /// The kind of a line from its content. A Paperback repository can be a folder with a versioning.json in it.
    /// It throws the error of the address of the line when no address gives an answer that the app knows.
    func detect(_ link: SourceLink) async throws -> SourceKind? {
        let answer: Result<Data, Error>
        do { answer = .success(try await Network.data(for: AppModel.request(link.url, source: link))) } catch { answer = .failure(error) }
        if let data = try? answer.get(), let kind = SourceKind.detect(data) { return kind }
        guard link.url.pathExtension.isEmpty,
              let data = try? await Network.data(for: AppModel.request(link.url.appendingPathComponent("versioning.json"), source: link)),
              SourceKind.detect(data) == .paperback
        else {
            _ = try answer.get()
            return nil
        }
        return .paperback
    }

    /// Keeps the kind and the name that the app found when it read a source.
    func learn(_ id: SourceLink.ID, kind: SourceKind?, name: String?) {
        guard let index = library.sources.firstIndex(where: { $0.id == id }) else { return }
        if let kind { library.sources[index].kind = kind }
        if let name, !name.isEmpty { library.sources[index].name = name }
        save()
    }

    /// A request to a source, with its user name and its password when it has them.
    nonisolated static func request(_ url: URL, source: SourceLink?) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("application/atom+xml, application/opds+json, application/json;q=0.9, */*;q=0.8", forHTTPHeaderField: "Accept")
        // The password goes only to the server of the source. A link to another server gets no password.
        if let source, let user = source.username, !user.isEmpty, url.isOnServer(of: source.url) {
            let password = Keychain.password(for: source.id) ?? ""
            request.setValue("Basic " + Data("\(user):\(password)".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
        }
        return request
    }

    /// Downloads a book of a catalog and imports it into the library.
    func download(_ publication: BookOrigin, _ request: URLRequest, title: String, fileExtension: String) async {
        guard downloadingPublications.insert(publication).inserted else { return }
        defer { downloadingPublications.remove(publication) }
        do {
            let (temporary, response) = try await Network.session.download(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw Network.Failure.status(http.statusCode)
            }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let safe = title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            let file = folder.appendingPathComponent("\(safe.isEmpty ? "Book" : safe).\(fileExtension)")
            try FileManager.default.moveItem(at: temporary, to: file)
            await importItems([file], publication: publication)
        } catch {
            fault = String(localized: "The book was not downloaded: \(error.localizedDescription)")
        }
    }

    /// Changes the library and saves it.
    func changeLibrary(_ change: (inout Library) -> Void) {
        change(&library)
        save()
    }

    // MARK: Store

    /// Writes one library after the other, so that an older one does not take the place of a newer one.
    private static let libraryWrites = DispatchQueue(label: "library", qos: .userInitiated)

    /// Writes the library a short time after the last change, off the main thread. A page turn changes
    /// the library, so many changes become one write.
    private func save() {
        guard !libraryLocked else { return }
        saveTask?.cancel()
        let snapshot = library
        let file = libraryFile
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            let result = await withCheckedContinuation { done in
                Self.libraryWrites.async { done.resume(returning: Result { try LibraryStore.save(snapshot, to: file) }) }
            }
            if case let .failure(error) = result { self?.fault = String(localized: "The library was not saved: \(error.localizedDescription)") }
            self?.updateShelf()
        }
    }

    /// Writes the library now, such as when the app goes to the background.
    func flush() {
        guard !libraryLocked, let task = saveTask else { return }
        task.cancel()
        saveTask = nil
        do {
            try Self.libraryWrites.sync { try LibraryStore.save(library, to: libraryFile) }
        } catch {
            fault = String(localized: "The library was not saved: \(error.localizedDescription)")
        }
        updateShelf()
    }
}

enum AppInfo {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    static let repository = "https://github.com/Stiven-Gjekaj/Asabunko"
    static let kofi = "https://ko-fi.com/stivengjekaj"
}
