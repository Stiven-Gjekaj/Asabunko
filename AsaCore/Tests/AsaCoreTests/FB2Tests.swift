import Foundation
import Testing
@testable import AsaCore

private func fb2(_ body: String, extra: String = "", encoding: String = "UTF-8") -> String {
    """
    <?xml version="1.0" encoding="\(encoding)"?>
    <FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0" xmlns:l="http://www.w3.org/1999/xlink">
    <description><title-info><book-title>Test</book-title></title-info></description>
    <body>\(body)</body>\(extra)</FictionBook>
    """
}

@Suite struct FB2Tests {
    @Test func keepsTheTextAndTheImagesOfEachElement() throws {
        let image = pngData().base64EncodedString()
        let (_, folder) = try importFile("a.fb2", Data(fb2("""
        <title><p>The Book</p></title><epigraph><p>First words.</p></epigraph>
        <section><title><p>One</p></title><epigraph><p>Motto.</p><text-author>Gogol</text-author></epigraph>
        <p>Before.</p><table><tr><th>Head</th><td>Cell text</td></tr></table><p>See <image l:href="#i"/> here.</p>
        <poem><title><p>A Song</p></title><stanza><v>A verse.</v></stanza><date>1840</date></poem></section>
        """, extra: "<binary id=\"i\" content-type=\"image/png\">\(image)</binary>").utf8))
        #expect(try Novel.load(from: folder).chapters.map(\.title) == ["The Book", "One"])
        let text = try chapterText(folder)
        for part in ["First words.", "<p>Gogol</p>", "<tr><th>Head</th><td>Cell text</td></tr>", "<img src=\"images/0.png\"", "A Song", "1840"] {
            #expect(text.contains(part), "\(part)")
        }
    }

    @Test func keepsTheOrderOfTheWordsOfAParagraph() throws {
        let (_, folder) = try importFile("a.fb2", Data(fb2(
            "<section><title><p>One</p></title><p>She <emphasis>never</emphasis> said <strong>that</strong> to him.</p></section>").utf8))
        #expect(try chapterText(folder).contains("<p>She never said that to him.</p>"))
    }

    @Test func aBodyWithOnlyATitleAndSectionsHasNoChapterOfItsOwn() throws {
        let (_, folder) = try importFile("a.fb2", Data(fb2("<title><p>The Book</p></title><section><title><p>One</p></title><p>x</p></section>").utf8))
        #expect(try Novel.load(from: folder).chapters.map(\.title) == ["One"])
    }

    @Test func readsTheSectionsTheAuthorAndTheImages() throws {
        let work = try temporaryFolder()
        let file = work.appendingPathComponent("book.fb2")
        let image = pngData(width: 200, height: 300).base64EncodedString()
        try Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0" xmlns:l="http://www.w3.org/1999/xlink">
        <description><title-info><author><first-name>Anna</first-name><last-name>Petrova</last-name></author>
        <book-title>Белые ночи</book-title><lang>ru</lang><coverpage><image l:href="#cover"/></coverpage></title-info></description>
        <body><section><title><p>Part One</p></title>
          <section><title><p>Night 1</p></title><p>First &amp; quiet.</p><image l:href="#cover"/></section>
          <section><title><p>Night 2</p></title><p>Second.</p></section>
        </section></body>
        <body name="notes"><section><p>A note.</p></section></body>
        <binary id="cover" content-type="image/png">\(image)</binary>
        </FictionBook>
        """.utf8).write(to: file)
        let folder = work.appendingPathComponent("b")
        let result = try BookImporter.importBook(from: file, into: folder)
        #expect(result.title == "Белые ночи")
        #expect(result.author == "Anna Petrova")
        let novel = try Novel.load(from: folder)
        #expect(novel.chapters.map(\.title) == ["Part One: Night 1", "Night 2"])
        let first = try String(contentsOf: folder.appendingPathComponent(novel.chapters[0].path), encoding: .utf8)
        #expect(first.contains("<p>First &amp; quiet.</p>"))
        #expect(first.contains("<img src=\"images/0.png\""))
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("cover.jpg").path))
    }
}
