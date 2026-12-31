import Foundation

/// The chapters that wait for their download, and the one that downloads now.
public struct DownloadQueue: Sendable, Equatable {
    public struct Job: Hashable, Codable, Sendable {
        public let book: UUID
        /// The place of the chapter in the book.
        public let chapter: Int

        public init(book: UUID, chapter: Int) {
            self.book = book
            self.chapter = chapter
        }
    }

    /// The chapters that wait, in order.
    public private(set) var waiting: [Job] = []
    /// The chapter that downloads now. It is nil from the time when the user stops it.
    public private(set) var active: Job?

    public init() {}

    /// The queue of a file. A file that is not there or that is damaged gives an empty queue.
    public init(file: URL) {
        let jobs = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Job].self, from: $0) } ?? []
        jobs.forEach { add($0) }
    }

    /// Writes the chapters that did not finish, so that the downloads go on after the app starts again.
    public func save(to file: URL) throws {
        try JSONEncoder().encode(jobs).write(to: file, options: .atomic)
    }

    /// Each chapter that did not finish, in order.
    public var jobs: [Job] { (active.map { [$0] } ?? []) + waiting }

    public func contains(_ job: Job) -> Bool { active == job || waiting.contains(job) }

    /// Adds a chapter to the end. A chapter that is in the queue does not come in two times.
    public mutating func add(_ job: Job) {
        if !contains(job) { waiting.append(job) }
    }

    /// Takes the next chapter, which is then the active one.
    public mutating func start() -> Job? {
        guard !waiting.isEmpty else { return nil }
        active = waiting.removeFirst()
        return active
    }

    /// Ends the active chapter. It gives the place that the chapter has now, or nil when the user stopped it.
    @discardableResult
    public mutating func finish() -> Job? {
        defer { active = nil }
        return active
    }

    /// Takes the chapters of a book before `end` out of the queue. True when the active chapter is one of them.
    /// The same chapter can come into the queue again at once, also when its old download did not end yet.
    public mutating func cancel(_ book: UUID, before end: Int = .max) -> Bool {
        func leaves(_ job: Job) -> Bool { job.book == book && job.chapter < end }
        waiting.removeAll(where: leaves)
        guard let active, leaves(active) else { return false }
        self.active = nil
        return true
    }

    /// Moves the chapters of a book to their new places.
    public mutating func moveChapters(of book: UUID, to places: [Int]) {
        waiting = waiting.map { $0.moved(in: book, to: places) }
        active = active?.moved(in: book, to: places)
    }
}

extension DownloadQueue.Job {
    /// The same chapter after the chapters of a book moved to new places.
    public func moved(in book: UUID, to places: [Int]) -> Self {
        self.book == book && places.indices.contains(chapter) ? Self(book: book, chapter: places[chapter]) : self
    }
}
