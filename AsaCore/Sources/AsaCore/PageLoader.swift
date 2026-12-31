import Observation

/// Loads a list that comes in pages, such as the titles of a source or a catalog.
///
/// Each load runs in its own task, so it goes on when its screen leaves for a moment. A new load stops
/// the load before it, and a load that stopped writes nothing. When a page fails, the pages before it stay.
@MainActor
@Observable
public final class PageLoader<Content: Sendable, Place: Sendable> {
    /// One answer: its content, and the place of the page after it.
    public struct Page: Sendable {
        public var content: Content
        public var next: Place?

        public init(_ content: Content, next: Place?) {
            self.content = content
            self.next = next
        }
    }

    /// The content of the pages that loaded, or nil before the first one.
    public private(set) var content: Content?
    /// The place of the next page, or nil after the last one.
    public private(set) var next: Place?
    /// The error of the last load, or nil when it did not fail.
    public private(set) var fault: (any Error)?
    /// True when the error is from a load of the first page again, and the old pages are still here.
    public private(set) var refreshFailed = false
    public private(set) var loading = false

    /// Adds a page to the content. It gives false when the page has nothing new, which ends the list.
    @ObservationIgnored private let merge: (inout Content, Content) -> Bool
    @ObservationIgnored private var task: Task<Page, any Error>?
    @ObservationIgnored private var generation = 0
    /// The load that failed.
    @ObservationIgnored private var failed: (@MainActor () async -> Void)?

    public init(merge: @escaping (inout Content, Content) -> Bool) {
        self.merge = merge
    }

    /// Loads the first page. With `keep`, the old pages stay until the new page is here.
    public func load(keep: Bool = false, _ first: @escaping @MainActor () async throws -> Page) async {
        if !keep {
            content = nil
            next = nil
        }
        await run(first, refresh: keep, again: { await self.load(keep: keep, first) }) { page in
            self.content = page.content
            self.next = page.next
        }
    }

    /// Loads the page after the last one.
    public func loadMore(_ more: @escaping @MainActor (Place) async throws -> Page) async {
        guard !loading, let place = next, var pages = content else { return }
        await run({ try await more(place) }, again: { await self.loadMore(more) }) { page in
            self.next = self.merge(&pages, page.content) ? page.next : nil
            self.content = pages
        }
    }

    /// Does the load that failed again.
    public func tryAgain() async {
        await failed?()
    }

    /// Stops the load that runs, and takes the pages away.
    public func clear() {
        task?.cancel()
        generation += 1
        content = nil
        next = nil
        fault = nil
        refreshFailed = false
        failed = nil
        loading = false
    }

    private func run(_ work: @escaping @MainActor () async throws -> Page, refresh: Bool = false,
                     again: @escaping @MainActor () async -> Void, store: (Page) -> Void) async {
        task?.cancel()
        generation += 1
        let mine = generation
        loading = true
        fault = nil
        refreshFailed = false
        failed = nil
        let task = Task { try await work() }
        self.task = task
        let result = await task.result
        guard mine == generation else { return }
        loading = false
        switch result {
        case let .success(page):
            store(page)
        case let .failure(error):
            fault = error
            refreshFailed = refresh && content != nil
            failed = again
        }
    }
}
