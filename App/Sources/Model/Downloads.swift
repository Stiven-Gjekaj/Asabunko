import AsaCore
import Foundation
import Observation

/// The downloads of the chapters of online series, one chapter at a time.
@MainActor
@Observable
final class Downloads {
    typealias Job = DownloadQueue.Job

    /// The chapters that wait, and the one that downloads now.
    private var queue = DownloadQueue() {
        didSet { if let file, queue.jobs != oldValue.jobs { try? queue.save(to: file) } }
    }
    /// The file that keeps the queue when the app stops.
    @ObservationIgnored private var file: URL?
    /// The pages of the chapter that downloads now.
    private(set) var progress: (done: Int, total: Int)?
    /// A number that changes when a chapter finishes, so that the screens read the files again.
    private(set) var changes = 0
    /// The chapters that did not download, with the reason.
    private(set) var failed: [Job: String] = [:]
    private var running = false
    /// The download of the active job, so that a cancel can stop it.
    private var current: Task<Void, Error>?

    func isWaiting(_ book: Book.ID, _ chapter: Int) -> Bool { queue.contains(Job(book: book, chapter: chapter)) }
    func isActive(_ book: Book.ID, _ chapter: Int) -> Bool { queue.active == Job(book: book, chapter: chapter) }
    func fault(_ book: Book.ID, _ chapter: Int) -> String? { failed[Job(book: book, chapter: chapter)] }
    func failedCount(_ book: Book.ID) -> Int { failed.keys.filter { $0.book == book }.count }

    func enqueue(_ jobs: [Job], app: AppModel) {
        var next = queue
        for job in jobs where !next.contains(job) {
            failed[job] = nil
            next.add(job)
        }
        queue = next
        start(app)
    }

    /// Reads the chapters that waited when the app stopped, and downloads them.
    func resume(from file: URL, app: AppModel) {
        // A second window asks again.
        guard self.file == nil else { return }
        queue = DownloadQueue(file: file)
        self.file = file
        start(app)
    }

    private func start(_ app: AppModel) {
        guard !running, !queue.jobs.isEmpty else { return }
        running = true
        Task { await run(app) }
    }

    /// Tells the screens to read the files again.
    func touch() { changes += 1 }

    /// Stops the downloads of a book: the chapters that wait, and the chapter that downloads now.
    func cancel(_ book: Book.ID) {
        if queue.cancel(book) { current?.cancel() }
        failed = failed.filter { $0.key.book != book }
    }

    /// Moves the chapters that wait or that failed to their new places in the book.
    func moveChapters(of book: Book.ID, to places: [Int]) {
        queue.moveChapters(of: book, to: places)
        failed = Dictionary(failed.map { ($0.key.moved(in: book, to: places), $0.value) }, uniquingKeysWith: { first, _ in first })
    }

    /// Downloads the chapters of a book that did not download, again.
    func retry(_ book: Book.ID, app: AppModel) {
        enqueue(failed.keys.filter { $0.book == book }.sorted { $0.chapter < $1.chapter }, app: app)
    }

    private func run(_ app: AppModel) async {
        while let job = queue.start() {
            progress = (0, 0)
            let task = Task {
                try await app.downloadChapter(job.book, index: job.chapter) { done, total in
                    Task { @MainActor in self.progress = (done, total) }
                }
            }
            current = task
            var fault: String?
            do {
                try await task.value
            } catch is CancellationError {
            } catch let error as URLError where error.code == .cancelled {
            } catch {
                fault = error.localizedDescription
            }
            current = nil
            // A book that the user deleted while its chapter downloaded leaves no folder.
            if app.book(job.book) == nil { app.removeFolder(of: job.book) }
            // The chapter can have a new place since the download started. A chapter that the user stopped has none.
            if let place = queue.finish(), let fault { failed[place] = fault }
            progress = nil
            changes += 1
        }
        running = false
    }
}

extension AppModel {
    private func chapterAndFolder(_ id: Book.ID, _ index: Int) -> (Book, Novel.Chapter, URL)? {
        guard let book = book(id), let novel = novel(of: book), novel.chapters.indices.contains(index) else { return nil }
        return (book, novel.chapters[index], folder(of: book))
    }

    /// The pages of a chapter on the device, or nil when it did not download.
    func downloadedPages(_ id: Book.ID, index: Int) -> [URL]? {
        guard let (_, chapter, folder) = chapterAndFolder(id, index) else { return nil }
        let pages = ChapterDownload.pages(of: chapter, in: folder)
        return pages.isEmpty ? nil : pages
    }

    func isDownloaded(_ id: Book.ID, index: Int) -> Bool {
        guard let (book, chapter, folder) = chapterAndFolder(id, index) else { return false }
        return Self.isDownloaded(chapter, of: book, in: folder)
    }

    /// One check of the disk for one chapter: the file of a chapter of a novel, or the pages of a comic chapter.
    nonisolated static func isDownloaded(_ chapter: Novel.Chapter, of book: Book, in folder: URL) -> Bool {
        if book.format == .novel { return FileManager.default.fileExists(atPath: folder.appendingPathComponent(chapter.path).path) }
        return ChapterDownload.isDownloaded(chapter, in: folder)
    }

    /// Asks the source for the pages of a chapter, and keeps them on the device.
    func downloadChapter(_ id: Book.ID, index: Int, progress: @escaping @Sendable (Int, Int) -> Void) async throws {
        guard let (book, chapter, folder) = chapterAndFolder(id, index), let remote = chapter.remote, let origin = book.origin else { return }
        guard let installed = installed(for: book) else { throw ChapterFault.sourceGone }
        // A chapter of a novel is one file, which the reader of novels downloads too.
        if book.format == .novel {
            _ = try await chapterFile(of: book, index: index)
            progress(1, 1)
            return
        }
        guard !ChapterDownload.isDownloaded(chapter, in: folder) else { return }
        let source = try await load(installed)
        let content = try await source.content(of: OnlineChapter(id: remote, title: chapter.title ?? ""), in: OnlineSeries(id: origin.series, title: book.title))
        guard case let .pages(requests) = content else { throw ChapterFault.notPages }
        try await ChapterDownload.download(requests, chapter: chapter, in: folder, fetcher: appFetcher, progress: progress)
        // The user can stop the download when its last page is here already. Then the pages leave the device too.
        if Task.isCancelled { ChapterDownload.remove(chapter, in: folder) }
    }

    /// Removes the downloaded pages of each chapter of a book.
    func removeDownloads(_ id: Book.ID) {
        removeDownloads(id, before: .max)
    }

    /// Removes the downloads of the chapters before `end`, which are the chapters that the user read.
    func removeDownloads(_ id: Book.ID, before end: Int) {
        guard let book = book(id), let novel = novel(of: book) else { return }
        let folder = folder(of: book)
        for (index, chapter) in novel.chapters.enumerated() where index < end {
            if book.format == .novel {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(chapter.path))
            } else {
                ChapterDownload.remove(chapter, in: folder)
            }
        }
        downloads.touch()
    }

    /// The number of chapters of a book that downloaded. The book and its folder come one time, not once for each chapter.
    func downloadedCount(_ id: Book.ID) -> Int {
        guard let book = book(id), let novel = novel(of: book) else { return 0 }
        let folder = folder(of: book)
        return novel.chapters.count { Self.isDownloaded($0, of: book, in: folder) }
    }

    /// True when a chapter of the book is on the device. It stops at the first one, so a menu can ask it in each redraw.
    func hasDownloads(_ id: Book.ID) -> Bool {
        guard let book = book(id), book.origin != nil, let novel = novel(of: book) else { return false }
        let folder = folder(of: book)
        return novel.chapters.contains { Self.isDownloaded($0, of: book, in: folder) }
    }

    /// Downloads each chapter of a book from `start` that is not on the device. With `only`, the other chapters do not download.
    func downloadChapters(_ id: Book.ID, from start: Int = 0, only: Set<Int>? = nil) {
        guard let novel = book(id).flatMap(novel(of:)) else { return }
        guard let book = book(id) else { return }
        let folder = folder(of: book)
        let jobs = novel.chapters.indices.filter { $0 >= start && only?.contains($0) != false && !Self.isDownloaded(novel.chapters[$0], of: book, in: folder) }
            .map { Downloads.Job(book: id, chapter: $0) }
        downloads.enqueue(jobs, app: self)
    }
}
