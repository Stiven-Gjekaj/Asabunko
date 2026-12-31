import Foundation
import Testing
@testable import AsaCore

@Suite struct NovelProgressTests {
    @Test func countsTheChaptersAndThePlaceInTheChapter() {
        var book = Book(title: "N", format: .novel, fileName: "n.epub", pageCount: 4)
        book.read(chapter: 1, position: 0.5)
        #expect(book.progress == 0.375)
        #expect(!book.finished)
        book.read(chapter: 3, position: 0.99)
        #expect(book.finished)
    }

    /// JSON has no such number, so one of them in the library stops each later save.
    @Test func savesALibraryAfterAPlaceThatIsNotANumber() throws {
        var book = Book(title: "N", format: .novel, fileName: "n.epub", pageCount: 4)
        book.read(chapter: 1, position: .nan)
        #expect(book.position == 0)
        let mark = BookMark(book: book.id, chapter: 1, position: .nan, text: "", kind: .bookmark)
        #expect(mark.position == 0)
        var library = Library(books: [book])
        library.marks = [mark]
        #expect(throws: Never.self) { try JSONEncoder().encode(library) }
    }

    @Test func readsABookOfVersion010WithNoPosition() throws {
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"A","format":"comic","fileName":"a","pageCount":2,"added":"2026-10-23T00:00:00Z","page":1,"finished":false}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let book = try decoder.decode(Book.self, from: Data(json.utf8))
        #expect(book.position == 0)
        #expect(book.page == 1)
    }
}

@Suite struct OnlineNovelTests {
    @Test func addsOnlyTheNewChaptersAndKeepsTheOldOnes() {
        var novel = Novel(title: "Dawn", chapters: [])
        #expect(novel.merge([OnlineChapter(id: "c/1", title: "One"), OnlineChapter(id: "c/2", title: "Two")]).added == [0, 1])
        #expect(novel.chapters.map(\.path) == ["chapters/00001.html", "chapters/00002.html"])
        // The source removed the first chapter and added a third.
        #expect(novel.merge([OnlineChapter(id: "c/2", title: "Two"), OnlineChapter(id: "c/3", title: "Three")]).added == [2])
        #expect(novel.chapters.map(\.remote) == ["c/1", "c/2", "c/3"])
        #expect(novel.chapters[2] == Novel.Chapter(title: "Three", path: "chapters/00003.html", remote: "c/3"))
    }

    private func online(_ ids: String...) -> [OnlineChapter] { ids.map { OnlineChapter(id: $0, title: $0) } }

    @Test func putsANewChapterAtItsPlaceInTheOrderOfTheSource() {
        var novel = Novel(title: "x", chapters: [])
        novel.merge(online("a", "b", "gone", "c"))
        let merged = novel.merge(online("first", "a", "a5", "b", "b5", "c", "d"))
        #expect(novel.chapters.compactMap(\.remote) == ["first", "a", "a5", "b", "gone", "b5", "c", "d"])
        #expect(merged == Novel.Merged(added: [0, 2, 5, 7], places: [1, 3, 4, 6]))
        #expect(Set(novel.chapters.map(\.path)).count == 8)
        #expect(novel.chapters[1].path == "chapters/00001.html", "A chapter keeps its file.")
    }

    /// An open reader has the copy of the novel from before the merge.
    @Test func findsTheChapterOfAnOlderCopy() {
        var novel = Novel(title: "x", chapters: [])
        novel.merge(online("a", "b"))
        let old = novel
        novel.merge(online("first", "a", "a5", "b"))
        #expect(old.chapters.indices.map { novel.place(of: $0, from: old) } == [1, 3])
        #expect(novel.place(of: 2, from: old) == nil)
        // Two chapters of a file can have one path.
        let file = Novel(title: "x", chapters: [.init(title: "One", path: "a.xhtml"), .init(title: "Two", path: "a.xhtml")])
        #expect(file.place(of: 1, from: file) == 1)
    }

    @Test func putsTheNewChaptersAtTheEndWhenTheSourceChangedItsOrder() {
        var novel = Novel(title: "x", chapters: [])
        novel.merge(online("c", "b", "a"))
        novel.merge(online("a", "b", "c", "d"))
        #expect(novel.chapters.compactMap(\.remote) == ["c", "b", "a", "d"])
    }

    @Test func putsANewChapterAtItsPlaceWhenTheSourceGivesAnotherChapterTwoTimes() {
        var novel = Novel(title: "x", chapters: [])
        novel.merge(online("c", "a", "b"))
        // Some sources also show the last chapter at the start of the list.
        novel.merge(online("c", "a", "a5", "b", "c"))
        #expect(novel.chapters.compactMap(\.remote) == ["c", "a", "a5", "b"])
    }

    @Test func addsAChapterThatTheSourceGivesTwoTimesOneTime() {
        var novel = Novel(title: "x", chapters: [])
        novel.merge(online("a", "b", "a", "c"))
        #expect(novel.chapters.compactMap(\.remote) == ["a", "b", "c"])
    }

    @Test func refusesAChapterWithAPathThatLeavesTheFolderOfTheBook() throws {
        func read(_ path: String) throws -> Novel {
            try JSONDecoder().decode(Novel.self, from: JSONEncoder().encode(Novel(title: "x", chapters: [.init(title: nil, path: path)])))
        }
        for path in ["../other.html", "chapters/../../other.html", "/etc/other.html", "", ".", "./.", "..\0/a.html"] {
            #expect(throws: DecodingError.self, "\(path)") { try read(path) }
        }
        for path in ["chapters/00001.html", "content/OEBPS/Text/ch 1.xhtml", "content/a..b.html", "./a.html"] {
            #expect(try read(path).chapters[0].path == path)
        }
    }

    @Test func findsTheBookOfASeries() {
        let origin = BookOrigin(list: UUID(), source: "quiet", series: "novel/dawn")
        let library = Library(books: [Book(title: "Dawn", format: .novel, fileName: "", pageCount: 2, origin: origin)])
        #expect(library.book(from: origin)?.title == "Dawn")
        #expect(library.book(from: BookOrigin(list: origin.list, source: "quiet", series: "other")) == nil)
    }

    @Test func thePlaceInTheSourceFollowsTheChapterWhenTheSourceRemovesOne() {
        var novel = Novel(title: "N", chapters: [])
        novel.merge(online("a", "b", "c", "d"))
        let now = online("b", "d")
        #expect(novel.index(of: 1, in: now) == 0)
        #expect(novel.index(of: 2, in: now) == 1, "The source removed c, so d is the next one.")
        #expect(novel.index(of: 3, in: online("a", "b")) == 1)
        #expect(novel.index(of: 4, in: now) == nil)
        #expect(novel.index(of: 0, in: []) == nil)
    }
}
