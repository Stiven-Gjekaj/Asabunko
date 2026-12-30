import Foundation
import Testing
@testable import AsaCore

@Suite struct XMLTreeTests {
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
}
