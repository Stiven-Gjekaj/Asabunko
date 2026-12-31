import Foundation
import Testing
@testable import AsaCore

@Suite struct TextTests {
    @Test func splitsAtTheHeadingsOfTheChapters() throws {
        let work = try temporaryFolder()
        let file = work.appendingPathComponent("My_Web_Novel.txt")
        try Data("Chapter 1: Dawn\nThe sun came up.\n\nShe read.\nChapter 2 - Noon\nLunch & tea <now>.\n".utf8).write(to: file)
        let result = try BookImporter.importBook(from: file, into: work.appendingPathComponent("b"))
        #expect(result.title == "My Web Novel")
        #expect(result.pageCount == 2)
        let novel = try Novel.load(from: work.appendingPathComponent("b"))
        #expect(novel.chapters.map(\.title) == ["Chapter 1: Dawn", "Chapter 2 - Noon"])
        let second = try String(contentsOf: work.appendingPathComponent("b/" + novel.chapters[1].path), encoding: .utf8)
        #expect(second.contains("<p>Lunch &amp; tea &lt;now&gt;.</p>"))
        let first = try String(contentsOf: work.appendingPathComponent("b/" + novel.chapters[0].path), encoding: .utf8)
        #expect(first.contains("<p>The sun came up.</p>\n<p>She read.</p>"))
    }

    @Test func keepsEachLineAsAParagraphWhenBlankLinesEndTheChapter() throws {
        let (_, folder) = try importFile("novel.txt", Data("Chapter 1\n\nThe sun came up.\nShe read.\nHe slept.\n\n\nChapter 2\n\nNoon.\nLunch.\n".utf8))
        let page = try String(contentsOf: folder.appendingPathComponent("chapters/0001.xhtml"), encoding: .utf8)
        #expect(page.contains("<p>The sun came up.</p>\n<p>She read.</p>\n<p>He slept.</p>"))
    }

    @Test func aTableOfContentsDoesNotMakeEmptyChapters() {
        let parts = TextImporter.split("Contents\nCHAPTER 1\nChapter 2\nPart 2\n\nChapter 1\nText one.\nPart 2\nChapter 2\nText two.\n")
        // "Part 2" has no text of its own, and the last one stays as a heading.
        #expect(parts.map(\.title) == [nil, "Chapter 1", "Part 2", "Chapter 2"])
        #expect(parts[1].text == "Text one.")
    }

    @Test func findsChineseAndJapaneseHeadings() {
        let parts = TextImporter.split("序\n第一章 出发\n内容\n第二章 到达\n内容\n")
        #expect(parts.map(\.title) == [nil, "第一章 出发", "第二章 到达"])
    }

    @Test(arguments: [
        // These lines are from "Pride and Prejudice", which is in the public domain.
        "book; and perhaps the vulgar verdict (if indeed a fondness for Miss",
        "book, he was regardless of time; and on the present occasion he had a",
        "book! When I have a house of my own, I shall be miserable if I have not",
        "part.",
        "part of our youth was passed together: inmates of the same house,",
        "part us; if he were so, they could not succeed. By supposing such an",
        "part of London! My dear aunt, how could you think of it? Mr. Darcy may,",
        "part of the world where I had hoped to pass myself off with some degree",
        "part of each was when the post was expected. The arrival of letters was",
        "part of London they were. The particulars I reserve till we meet.",
        // The other lines are not from a book.
        "part of the crew, and he knew it.", "book a table for two.",
        // A number in letters is also a usual word.
        "part I had in it was small.", "part I\u{2019}d play again.", "part. I went home.",
        "part one of the plan went well.", "Part one, he said, was over.", "part one-half of it.",
        "part twenty-one of us knew.", "Part Twenty-One of the plan.", "part no one saw.",
        "book first, and pay later.", "book the first flight home.", "book the 9 o\u{2019}clock train.",
        "chapter in the life of the town.", "volume did not matter.",
    ])
    func keepsALineOfProse(line: String) {
        let parts = TextImporter.split("Chapter 1\nText.\n\(line)\nChapter 2\nText.\n")
        #expect(parts.map(\.title) == ["Chapter 1", "Chapter 2"])
        #expect(parts.first?.text == "Text.\n\(line)")
    }

    @Test(arguments: [
        "Part One", "PART II", "Part 3: The Sea", "Book 2", "Volume 1", "Chapter Twelve", "Prologue", "Part 1 - Dawn", "Book the First",
        // Digits permit any text after them.
        "Chapter 12 the storm", "chapter 12, the storm", "Chapter 12a", "Chapter #8", "Volume.3", "Chapter No. 5", "Chapter \u{2163}",
        "chap. 7", "Chapter the 2nd",
        "CHAPTER XLIV.", "CHAPTER XXIIII.", "Part IV The Return", "Part II: the return", "part i",
        "Chapter Twenty-One: Rain", "Chapter Twenty-One Rain", "Chapter One Hundred and Five", "Chapter Zero", "CHAPTER THE LAST.",
        "Book the Twenty-First", "Chapter One \u{201C}Home\u{201D}", "Chapter One 朝", "Chapter One\u{2014}home", "Chapter One - home",
        "Chapter One - One night", "Chapter One\u{2026}", "Chapter Twenty\u{2011}One", "CHAPTER I, IN WHICH WE START", "Chapter One, The Sea",
        "Epilogue of the story", "Side Story 2",
    ])
    func keepsARealHeading(heading: String) {
        #expect(TextImporter.split("\(heading)\nText.\nChapter 99\nText.\n").map(\.title) == [heading, "Chapter 99"])
    }

    /// A pattern that goes back over its words many times needs a very long time for such a line.
    @Test(.timeLimit(.minutes(1)), arguments: ["one ", "one-", "one and ", "mmmccc", "i", " ", "- ", "no. ", "the "])
    func readsADifficultLineFast(piece: String) {
        let line = String(("chapter " + String(repeating: piece, count: 90)).prefix(89)) + "~"
        let text = "Chapter 1\n" + String(repeating: line + "\n", count: 200) + "Chapter 2\nText.\n"
        #expect(TextImporter.split(text).count == 2)
    }

    @Test func givesPartsToALongTextWithNoHeadings() {
        let paragraph = String(repeating: "word ", count: 2_000)
        let parts = TextImporter.split(Array(repeating: paragraph, count: 20).joined(separator: "\n"))
        #expect(parts.count == 4)
        #expect(parts.first?.title == "Part 1")
    }

    /// A letter with an accent is one character, and an empty paragraph counts its line break.
    @Test(arguments: ["e\u{301}", "朝", "\u{1F468}\u{200D}\u{1F469}"])
    func endsAPartAtTheFirstParagraphThatFillsIt(letter: String) {
        let lines = (0..<600).map { $0 % 7 == 0 ? "" : String(repeating: letter, count: 300 + $0) }
        let parts = TextImporter.split(lines.joined(separator: "\n"))
        #expect(parts.count == 6)
        #expect(parts.map(\.text).joined() == lines.joined(separator: "\n") + "\n")
        for part in parts.dropLast() {
            let last = part.text.dropLast().split(separator: "\n", omittingEmptySubsequences: false).last?.count ?? 0
            #expect(part.text.count >= TextImporter.partLength && part.text.count - last - 1 < TextImporter.partLength)
        }
    }

    @Test(arguments: ["A sentence. ", "朝が来た。", "word ", "x"])
    func givesPartsToALongLine(sentence: String) {
        let text = String(repeating: sentence, count: 300_000 / sentence.count)
        let parts = TextImporter.split(text)
        #expect(parts.count == 5)
        #expect(parts.map(\.text).joined().filter { $0 != "\n" } == text)
        #expect(parts.dropLast().allSatisfy { $0.text.hasSuffix((sentence.last == " " ? String(sentence.dropLast()) : sentence) + "\n") || $0.text.hasSuffix(" \n") })
    }

    @Test(arguments: ["", " \n\t\r\n"])
    func refusesATextFileWithNoText(text: String) {
        #expect(throws: EPUBImporter.Failure.noChapters) { try importFile("e.txt", Data(text.utf8)) }
    }

    @Test(arguments: ["\u{0C}", "\u{00}", "\u{1B}", "\u{FFFE}"])
    func leavesOutACharacterThatXMLDoesNotPermit(character: String) throws {
        let (_, folder) = try importFile("n.txt", Data("Page one.\n\(character)Page two.\nPage three.\n".utf8))
        #expect(try XMLElement.parse(Data(contentsOf: folder.appendingPathComponent("chapters/0001.xhtml"))) != nil)
        #expect(try chapterText(folder).contains("<p>Page two.</p>\n<p>Page three.</p>"))
    }

    @Test func escapesASignWithACombiningMark() {
        #expect(XHTML.escape("a &\u{301} b <\u{301}") == "a &amp;\u{301} b &lt;\u{301}")
    }

    @Test func readsShiftJIS() throws {
        let data = try #require("こんにちは、世界".data(using: .shiftJIS))
        #expect(TextDecoding.decode(data) == "こんにちは、世界")
    }

    @Test func readsGB18030() throws {
        let gb = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        let data = try #require("第一章 少女在早晨读书。".data(using: gb))
        #expect(TextDecoding.decode(data) == "第一章 少女在早晨读书。")
    }

    @Test func readsUTF16WithAByteOrderMark() throws {
        let data = try #require("Hello".data(using: .utf16))
        #expect(TextDecoding.decode(data) == "Hello")
    }

    @Test func readsTheEntitiesOfTheTitleOfAnHTMLFile() throws {
        let html = Data("<html><head><title>Tom &amp; Jerry\n  &#233;t caf&eacute;</title></head><body>x</body></html>".utf8)
        #expect(try importFile("p.html", html).book.title == "Tom & Jerry ét café")
    }

    @Test func keepsAnHTMLFileAsOneChapter() throws {
        let work = try temporaryFolder()
        let file = work.appendingPathComponent("page.html")
        try Data("<html><head><title>A <b>Page</b></title></head><body><p>x</p></body></html>".utf8).write(to: file)
        let result = try BookImporter.importBook(from: file, into: work.appendingPathComponent("b"))
        #expect(result.title == "A Page")
        #expect(try Novel.load(from: work.appendingPathComponent("b")).chapters == [.init(title: nil, path: "chapter.html")])
    }
}

@Suite struct TextEncodingTests {
    private func data(_ words: String, _ name: String) throws -> Data {
        let encoding = try #require(TextDecoding.encoding(named: name))
        return try #require(words.data(using: encoding))
    }

    @Test(arguments: [
        ("windows-1251", "Глава первая. Мой дядя самых честных правил, когда не в шутку занемог."),
        ("koi8-r", "Глава первая. Мой дядя самых честных правил."),
        ("windows-1250", "Zażółć gęślą jaźń, źdźbło."),
        ("windows-1250", "Kapitola první. Byl jednou jeden král, který měl tři dcery."),
        ("euc-kr", "제일장 안녕하세요 세계 여러분, 오늘은 날씨가 좋습니다."),
        ("big5", "第一章 少女在早晨讀書，天氣很好。"),
        ("euc-jp", "第一章 こんにちは、世界。今日はとても良い天気です。"),
        ("shift_jis", "第一章 彼は学校へ行った。今日はとても良い天気です。"),
        ("gb18030", "第一章 出发。他走了很久，终于看到了一座城市。"),
        ("utf-16le", "Hello there"),
        ("utf-16be", "Белые ночи и тихое утро"),
        ("windows-1252", "El niño comió una manzana y la señora habló con él."),
        ("windows-1252", "Þetta er íslenskur texti með ð og þ."),
        ("windows-1252", "It\u{2019}s a \u{201C}quiet\u{201D} morning."),
        ("windows-1252", "The café was closed."),
    ])
    func findsTheEncodingOfAText(name: String, words: String) throws {
        #expect(TextDecoding.decode(try data(words, name)) == words)
        guard !name.hasPrefix("utf-16") else { return }
        // A long text in English comes first.
        let long = String(repeating: "The plain words go on and on.\n", count: 5_000) + String(repeating: words + "\n", count: 20)
        #expect(TextDecoding.decode(try data(long, name)) == long)
    }

    @Test(arguments: ["shift_jis", "gb18030", "euc-kr"])
    func oneWrongByteKeepsAnAsianText(name: String) throws {
        let words = String(repeating: name == "euc-kr" ? "안녕하세요 세계 여러분.\n" : "第一章 日本の本です。\n", count: 20)
        #expect(TextDecoding.decode(try data(words, name) + Data([0xFF])).hasPrefix(words))
    }

    @Test(arguments: ["<meta charset=\"windows-1251\">", "<meta http-equiv='Content-Type' content='text/html; charset=windows-1251'>"])
    func readsTheEncodingThatAnHTMLFileNames(meta: String) throws {
        // Two Russian words in an English text are too few to find the encoding with no help.
        let html = "<html><head>\(meta)<title>Белые ночи</title></head><body>A long text in English comes here.</body></html>"
        #expect(try importFile("p.html", data(html, "windows-1251")).book.title == "Белые ночи")
    }

    @Test func aWrongNameOfTheEncodingDoesNotChangeUTF16() throws {
        let html = Data([0xFF, 0xFE]) + (try data("<meta charset=\"windows-1251\"><title>Белые ночи</title>", "utf-16le"))
        #expect(TextDecoding.decodeMarkup(html).contains("Белые ночи"))
    }

    @Test func theMarkOfUnicodeComesBeforeTheNameOfTheEncoding() throws {
        let mark = Data([0xEF, 0xBB, 0xBF]), html = "<meta charset=\"windows-1251\"><title>Белые ночи</title>"
        #expect(TextDecoding.decodeMarkup(mark + Data(html.utf8)) == html)
    }
}

@Suite struct DamagedTextTests {
    @Test func oneWrongByteChangesOnlyOneCharacter() throws {
        // The end of a file that did not copy fully: the last character has two of its three bytes.
        let chinese = String(repeating: "第一章 少女在早晨读书。\n", count: 50)
        #expect(TextDecoding.decode(Data(chinese.utf8) + Data([0xE7, 0xAC])) == chinese + "\u{FFFD}")
        // 0x81 has no character in Windows-1252.
        let french = "Un café très élégant, voilà tout ce que je veux dire ici."
        let western = try #require(french.data(using: .windowsCP1252))
        #expect(TextDecoding.decode(western + Data([0x81])).hasPrefix(french))
    }

    @Test func anOddByteAtTheEndOfUTF16ChangesOnlyOneCharacter() throws {
        let data = Data([0xFF, 0xFE]) + (try #require("Белые ночи".data(using: .utf16LittleEndian))) + Data([0x41])
        #expect(TextDecoding.decode(data).hasPrefix("Белые ночи"))
    }
}

@Suite struct WesternTextTests {
    @Test func readsWindows1252() throws {
        let data = try #require("A café in the morning, with crème brûlée.".data(using: .windowsCP1252))
        #expect(TextDecoding.decode(data) == "A café in the morning, with crème brûlée.")
    }
}
