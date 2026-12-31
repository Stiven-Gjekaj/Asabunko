import Foundation
import Testing
@testable import AsaCore

@Suite struct BackupTests {
    private let origin = BookOrigin(list: UUID(), source: "quiet", series: "novel/dawn")

    /// A date in whole seconds, because a backup writes the dates in ISO 8601 with no fractions.
    private let day = Date(timeIntervalSince1970: 1_800_000_000)

    private func library() -> Library {
        var library = Library(books: [
            Book(title: "From a file", fileName: "a.cbz", pageCount: 10, added: day, page: 4),
            Book(title: "Lost file", fileName: "b.epub", pageCount: 3, added: day),
            Book(title: "Dawn Tea", format: .novel, fileName: "Quiet", pageCount: 2, added: day, page: 1, position: 0.5, origin: origin),
        ], defaultMode: .vertical, sources: [SourceLink(url: URL(string: "https://x.test/plugins.min.json")!, username: "asa", kind: .lnreader)])
        library.installed = [InstalledSource(list: origin.list, info: SourceInfo(id: "quiet", name: "Quiet", language: "English", version: "1", icon: nil, code: URL(string: "https://x.test/q.js")!, novels: true))]
        return library
    }

    @Test func writesAndReadsTheSameBackup() throws {
        let library = library()
        let novel = Novel(title: "Dawn Tea", chapters: [.init(title: "One", path: "chapters/00001.html", remote: "c/1")])
        let backup = Backup(library: library, chapters: [library.books[2].id: novel], app: "Asabunko", created: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(try Backup.decode(try backup.encoded()) == backup)
    }

    @Test func bringsBackTheOnlineBooksAndTheBooksWithTheirFiles() {
        let library = library()
        let novel = Novel(title: "Dawn Tea", chapters: [])
        let backup = Backup(library: library, chapters: [library.books[2].id: novel], app: "Asabunko")
        let plan = backup.plan { $0 == library.books[0].id }
        #expect(plan.library.books.map(\.title) == ["From a file", "Dawn Tea"])
        #expect(plan.library.books[1].position == 0.5)
        #expect(plan.chapters.keys.sorted { $0.uuidString < $1.uuidString } == [library.books[2].id])
        #expect(plan.skipped == ["Lost file"])
        #expect(plan.library.sources == library.sources)
        #expect(plan.library.installed == library.installed)
    }

    @Test func refusesABackupWithAPathThatLeavesTheFolderOfItsBook() throws {
        let library = library()
        let novel = Novel(title: "Dawn Tea", chapters: [.init(title: "One", path: "../OTHER-BOOK.html", remote: "c/1")])
        let file = try Backup(library: library, chapters: [library.books[2].id: novel], app: "Asabunko").encoded()
        #expect(throws: Backup.Failure.notABackup) { try Backup.decode(file) }
    }

    @Test func namesTheBooksOfTheDeviceThatTheRestoreRemoves() {
        let library = library()
        let new = Book(title: "New", fileName: "n.cbz", pageCount: 1)
        var current = library
        current.books.append(new)
        let plan = Backup(library: library, chapters: [:], app: "Asabunko").plan { _ in true }
        #expect(plan.removed(from: current) == [new])
        #expect(plan.removed(from: library).isEmpty)
    }

    /// Writes the novel and a page of each of its chapters into a folder.
    private func device(_ novel: Novel) throws -> URL {
        let folder = try temporaryFolder()
        for chapter in novel.chapters {
            let pages = ChapterDownload.folder(of: chapter, in: folder)
            try FileManager.default.createDirectory(at: pages, withIntermediateDirectories: true)
            try Data(chapter.remote!.utf8).write(to: pages.appendingPathComponent(".complete"))
        }
        try novel.save(to: folder)
        return folder
    }

    private func novel(_ remotes: String...) -> Novel {
        Novel(title: "Dawn", chapters: remotes.enumerated().map { .init(title: $1, path: "chapters/0000\($0 + 1).html", remote: $1) })
    }

    @Test func aRestoreGivesTheChaptersOfTheBackup() throws {
        let folder = try device(novel("b/1", "b/2", "b/3"))
        try novel("a/1", "a/2").replace(in: folder, sameSource: false)
        #expect(try Novel.load(from: folder) == novel("a/1", "a/2"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("chapters").path).isEmpty, "The files of the other source go.")
    }

    @Test func aRestoreKeepsTheFilesOfTheSameChapters() throws {
        let folder = try device(novel("a/1", "a/other", "a/3"))
        try novel("a/1", "a/2").replace(in: folder, sameSource: true)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("chapters").path) == ["00001"])
        let empty = try temporaryFolder().appendingPathComponent("new")
        try novel("a/1").replace(in: empty, sameSource: true)
        #expect(try Novel.load(from: empty) == novel("a/1"))
    }

    @Test func refusesAFileThatIsNotABackupAndABackupOfANewerApp() {
        #expect(throws: Backup.Failure.notABackup) { try Backup.decode(Data(#"{"form": 1, "books": []}"#.utf8)) }
        #expect(throws: Backup.Failure.newer(9)) { try Backup.decode(Data(#"{"form": 9, "app": "Asabunko"}"#.utf8)) }
    }
}
