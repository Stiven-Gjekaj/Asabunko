import Foundation
import Testing
@testable import AsaCore

@Suite struct DownloadQueueTests {
    private let book = UUID(), other = UUID()

    private func job(_ chapter: Int, of id: UUID? = nil) -> DownloadQueue.Job { .init(book: id ?? book, chapter: chapter) }

    private func queue(_ jobs: [DownloadQueue.Job]) -> DownloadQueue {
        var queue = DownloadQueue()
        jobs.forEach { queue.add($0) }
        return queue
    }

    @Test func givesTheChaptersInOrder() {
        var queue = queue([job(0), job(1), job(0)])
        let value1 = queue.start()
        #expect(value1 == job(0))
        #expect(queue.jobs == [job(0), job(1)])
        let value2 = queue.finish()
        #expect(value2 == job(0))
        let value3 = queue.start()
        #expect(value3 == job(1))
        let value4 = queue.finish()
        #expect(value4 == job(1))
        let value5 = queue.start()
        #expect(value5 == nil)
    }

    @Test func aCancelTakesOutTheActiveChapterAndTheChaptersThatWait() {
        var queue = queue([job(0), job(1), job(0, of: other)])
        let value6 = queue.start()
        #expect(value6 == job(0))
        let stops = queue.cancel(book)
        #expect(stops, "The active chapter must stop.")
        #expect(queue.jobs == [job(0, of: other)])
        let value7 = queue.finish()
        #expect(value7 == nil, "A stopped chapter has no place for its fault.")
    }

    @Test func aCancelOfAnotherBookLeavesTheActiveChapter() {
        var queue = queue([job(0), job(0, of: other)])
        _ = queue.start()
        let stops = queue.cancel(other)
        #expect(!stops)
        #expect(queue.jobs == [job(0)])
    }

    @Test func aCancelCanKeepTheLaterChapters() {
        var queue = queue([job(0), job(1), job(2)])
        _ = queue.start()
        let stops = queue.cancel(book, before: 2)
        #expect(stops)
        #expect(queue.jobs == [job(2)])
    }

    @Test func aStoppedChapterCanComeInAgainAtOnce() {
        var queue = queue([job(0), job(1)])
        _ = queue.start()
        _ = queue.cancel(book)
        queue.add(job(0))
        queue.add(job(1))
        // The old download ends only now.
        let value8 = queue.finish()
        #expect(value8 == nil)
        let value9 = queue.start()
        #expect(value9 == job(0))
        #expect(queue.waiting == [job(1)])
    }

    @Test func aSavedQueueStartsAgainWithItsActiveChapter() throws {
        let file = try temporaryFolder().appendingPathComponent("downloads.json")
        #expect(DownloadQueue(file: file).jobs.isEmpty)
        var queue = queue([job(0), job(1)])
        _ = queue.start()
        try queue.save(to: file)
        var read = DownloadQueue(file: file)
        let first = read.start()
        #expect(first == job(0))
        #expect(read.waiting == [job(1)])
    }

    @Test func theChaptersMoveToTheirNewPlaces() {
        var queue = queue([job(0), job(1), job(1, of: other)])
        _ = queue.start()
        queue.moveChapters(of: book, to: [1, 2])
        #expect(queue.jobs == [job(1), job(2), job(1, of: other)])
        let value10 = queue.finish()
        #expect(value10 == job(1))
    }
}
