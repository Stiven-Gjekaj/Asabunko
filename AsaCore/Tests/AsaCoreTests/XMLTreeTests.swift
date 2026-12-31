import Foundation
import Testing
@testable import AsaCore

@Suite struct XMLTreeTests {
    /// The app imports in a detached task, which has a small stack.
    @Test func refusesADocumentThatIsTooDeep() async {
        let texts = await Task.detached {
            [100, 5_000].map { depth in
                let source = String(repeating: "<section>", count: depth) + "x" + String(repeating: "</section>", count: depth)
                return XMLElement.parse(Data(source.utf8))?.allText
            }
        }.value
        #expect(texts == ["x", nil])
    }

    @Test(arguments: [
        ("<p>him<emphasis>self</emphasis>.</p>", "himself."),
        ("<title><p>Part One</p><p>The Sea</p></title>", "Part One The Sea"),
        ("<a href='x'>The <i>Beagle</i> sails</a>", "The Beagle sails"),
        ("<a>One<br/>Two</a>", "One Two"),
        // This element is only a place for a line break.
        ("<a>Donau<wbr/>dampf<wbr/>schiff</a>", "Donaudampfschiff"),
        // The reading above a word is not in the text.
        ("<a><ruby>東<rt>とう</rt>京<rt>きょう</rt></ruby>の朝</a>", "東京の朝"),
        ("<a><ruby><rb>漢</rb><rp>(</rp><rt>かん</rt><rp>)</rp></ruby>字</a>", "漢字"),
    ])
    func givesTheTextOfALine(source: String, text: String) throws {
        #expect(try #require(XMLElement.parse(Data(source.utf8))).allText == text)
    }

    @Test func readsTheEncodingThatTheDocumentNames() throws {
        let source = "<?xml version=\"1.0\" encoding=\"windows-1251\"?><p>Глава&nbsp;первая</p>"
        let data = try #require(source.data(using: .windowsCP1251))
        let root = try #require(XMLElement.parse(data))
        #expect(root.text == "Глава\u{A0}первая")
    }

    @Test(arguments: ["", "<!DOCTYPE html PUBLIC \"-//W3C//DTD XHTML 1.1//EN\" \"http://www.w3.org/TR/xhtml11/DTD/xhtml11.dtd\">"])
    func readsTheEntitiesOfHTML(doctype: String) throws {
        let root = try #require(XMLElement.parse(Data("<?xml version=\"1.0\"?>\(doctype)<p title=\"&Eacute;t&eacute;\">Le caf&eacute;&nbsp;noir &beta;</p>".utf8)))
        #expect(root.text == "Le café\u{A0}noir β")
        #expect(root["title"] == "Été")
    }

    @Test func keepsTheEntitiesOfXML() throws {
        let root = try #require(XMLElement.parse(Data("<p t='it&apos;s'>a &lt;b&gt; &amp;eacute; &quot;c&quot;</p>".utf8)))
        #expect(root.text == "a <b> &eacute; \"c\"")
        #expect(root["t"] == "it's")
    }

    @Test(arguments: [
        ("<!DOCTYPE p [<!ENTITY name \"Gogol\">]><p>By &name; himself.</p>", "By Gogol himself."),
        ("<!DOCTYPE p [<!ENTITY copy '(c)'> <!ENTITY pub.a \"A &#38; B\">]><p>&copy; 2026 &pub.a;</p>", "(c) 2026 A & B"),
    ])
    func readsAnEntityThatTheDocumentDefines(source: String, text: String) throws {
        #expect(try #require(XMLElement.parse(Data(source.utf8))).text == text)
    }
}
