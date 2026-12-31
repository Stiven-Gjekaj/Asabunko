import Foundation
import Testing
@testable import AsaCore

@MainActor @Suite struct PageLoaderTests {
    private typealias Loader = PageLoader<[Int], Int>

    /// A list that adds the numbers that it does not have.
    private func loader() -> Loader {
        Loader { list, more in
            let new = more.filter { !list.contains($0) }
            list += new
            return !new.isEmpty
        }
    }

    @Test func addsThePagesUntilTheLastOne() async {
        let loader = loader()
        await loader.load { .init([1, 2], next: 2) }
        #expect(loader.content == [1, 2] && loader.next == 2 && !loader.loading)
        await loader.loadMore { page in .init([page * 10, 2], next: 3) }
        #expect(loader.content == [1, 2, 20] && loader.next == 3)
        await loader.loadMore { _ in .init([1, 2], next: 4) }
        #expect(loader.content == [1, 2, 20])
        #expect(loader.next == nil, "A page with nothing new ends the list.")
    }

    @Test func aPageThatFailsKeepsTheListAndLoadsAgain() async {
        let loader = loader()
        var works = false
        await loader.load { .init([1], next: 2) }
        let more: @MainActor (Int) async throws -> Loader.Page = { page in
            if !works { throw URLError(.badServerResponse) }
            return .init([page], next: nil)
        }
        await loader.loadMore(more)
        #expect(loader.content == [1])
        #expect((loader.fault as? URLError)?.code == .badServerResponse)
        works = true
        await loader.tryAgain()
        #expect(loader.content == [1, 2])
        #expect(loader.fault == nil)
    }

    @Test func aNewListThatFailsHasNoPageOfTheOldList() async {
        let loader = loader()
        await loader.load { .init([1], next: 2) }
        await loader.load { throw URLError(.timedOut) }
        #expect(loader.content == nil && loader.next == nil && loader.fault != nil)
    }

    @Test func aRefreshThatFailsKeepsTheOldPages() async {
        let loader = loader()
        await loader.load { .init([1], next: 2) }
        await loader.load(keep: true) { throw URLError(.timedOut) }
        #expect(loader.content == [1] && loader.next == 2 && loader.fault != nil)
        #expect(loader.refreshFailed)
        await loader.loadMore { _ in throw URLError(.timedOut) }
        #expect(!loader.refreshFailed, "The error is from the page after the last one.")
    }

    @Test func anOldAnswerDoesNotReplaceANewOne() async {
        let loader = loader()
        let gate = AsyncStream<Void>.makeStream()
        // The old load waits at the gate, also after the cancel, as a source that does not see a cancel.
        let old = Task { await loader.load { await Task.detached { for await _ in gate.stream { break } }.value; return .init([1], next: 2) } }
        while !loader.loading { await Task.yield() }
        await loader.load { .init([9], next: nil) }
        gate.continuation.yield()
        await old.value
        #expect(loader.content == [9] && loader.next == nil && loader.fault == nil && !loader.loading)
    }

    @Test func theLoadGoesOnWhenItsScreenLeaves() async {
        let loader = loader()
        let screen = Task {
            await loader.load {
                try await Task.sleep(for: .milliseconds(50))
                return .init([1], next: nil)
            }
        }
        while !loader.loading { await Task.yield() }
        screen.cancel()
        await screen.value
        #expect(loader.content == [1])
        #expect(loader.fault == nil, "A screen that leaves is not an error.")
    }

    @Test func aClearStopsTheLoad() async {
        let loader = loader()
        let search = Task {
            await loader.load {
                try await Task.sleep(for: .seconds(20))
                return .init([1], next: nil)
            }
        }
        while !loader.loading { await Task.yield() }
        loader.clear()
        await search.value
        #expect(loader.content == nil && loader.fault == nil && !loader.loading)
    }
}
