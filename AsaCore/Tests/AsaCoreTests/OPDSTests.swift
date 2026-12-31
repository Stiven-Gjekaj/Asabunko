import Foundation
import Testing
@testable import AsaCore

@Suite struct OPDSTests {
    let base = URL(string: "https://komga.local:25600/opds/v1.2/catalog")!

    @Test func readsTheNavigationAndTheSearchOfAnAtomFeed() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>Komga</title>
          <link rel="search" type="application/opensearchdescription+xml" href="/opds/v1.2/search"/>
          <link rel="next" href="catalog?page=1"/>
          <entry><title>Series</title><id>series</id><content>All series</content>
            <link rel="subsection" type="application/atom+xml;profile=opds-catalog;kind=navigation" href="/opds/v1.2/series"/></entry>
        </feed>
        """
        let feed = try OPDS.parse(Data(xml.utf8), base: base)
        #expect(feed.title == "Komga")
        #expect(feed.navigation == [OPDSLink(title: "Series", url: URL(string: "https://komga.local:25600/opds/v1.2/series")!, summary: "All series")])
        #expect(feed.next == URL(string: "https://komga.local:25600/opds/v1.2/catalog?page=1"))
        #expect(feed.search == .description(URL(string: "https://komga.local:25600/opds/v1.2/search")!))
    }

    @Test func readsAPublicationWithItsFilesItsCoverAndItsStream() throws {
        let xml = """
        <feed xmlns="http://www.w3.org/2005/Atom" xmlns:pse="http://vaemendis.net/opds-pse/ns">
          <title>Berserk</title>
          <entry><title>Volume 1</title><id>urn:uuid:1</id><author><name>Kentaro Miura</name></author>
            <summary>&lt;p&gt;Guts.&lt;/p&gt;</summary>
            <link rel="http://opds-spec.org/image/thumbnail" type="image/jpeg" href="/api/v1/books/1/thumbnail"/>
            <link rel="http://opds-spec.org/acquisition" type="application/zip" href="/api/v1/books/1/file"/>
            <link rel="http://opds-spec.org/acquisition/open-access" type="application/epub+zip" href="/b/1.epub"/>
            <link rel="http://vaemendis.net/opds-pse/stream" type="image/jpeg" pse:count="226"
                  href="/api/v1/books/1/pages/{pageNumber}?zero_based=true&amp;width={maxWidth}"/></entry>
        </feed>
        """
        let book = try #require(try OPDS.parse(Data(xml.utf8), base: base).publications.first)
        #expect(book.title == "Volume 1")
        #expect(book.author == "Kentaro Miura")
        #expect(book.summary == "Guts.")
        #expect(book.image == URL(string: "https://komga.local:25600/api/v1/books/1/thumbnail"))
        #expect(book.download?.fileExtension == "cbz")
        #expect(book.stream?.count == 226)
        #expect(book.stream?.url(page: 3, maxWidth: 800) == URL(string: "https://komga.local:25600/api/v1/books/1/pages/3?zero_based=true&width=800"))
    }

    @Test func opensAStreamAtTheLastPageThatTheServerKeeps() throws {
        let xml = """
        <feed xmlns="http://www.w3.org/2005/Atom" xmlns:pse="http://vaemendis.net/opds-pse/ns"><title>x</title>
          <entry><title>A</title><id>a</id>
            <link rel="http://vaemendis.net/opds-pse/stream" type="image/jpeg" pse:count="20" pse:lastRead="7"
                  href="/komga/opds/v1.2/books/0B1/pages/{pageNumber}?zero_based=true&amp;width={maxWidth}"/></entry>
          <entry><title>B</title><id>b</id>
            <link rel="http://vaemendis.net/opds-pse/stream" type="image/jpeg" pse:count="3" pse:lastRead="9"
                  href="/api/opds/key/series/1/volume/2/chapter/3/image?pageNumber={pageNumber}"/></entry>
        </feed>
        """
        let list = try OPDS.parse(Data(xml.utf8), base: base).publications
        let komga = try #require(list.first?.stream), kavita = try #require(list.last?.stream)
        #expect(komga.startPage == 7)
        #expect(kavita.startPage == 2, "A last page after the end opens the last page.")
        let request = try #require(komga.komgaProgress(page: 7))
        #expect(request.httpMethod == "PATCH")
        #expect(request.url == URL(string: "https://komga.local:25600/komga/api/v1/books/0B1/read-progress"), "The base path of the server stays.")
        #expect(String(decoding: request.httpBody ?? Data(), as: UTF8.self) == #"{"page":8,"completed":false}"#)
        #expect(String(decoding: komga.komgaProgress(page: 19)?.httpBody ?? Data(), as: UTF8.self) == #"{"page":20,"completed":true}"#)
        #expect(kavita.komgaProgress(page: 1) == nil, "Kavita keeps the progress by itself.")
    }

    @Test func skipsAFileThatTheAppCannotImport() throws {
        let xml = """
        <feed xmlns="http://www.w3.org/2005/Atom"><title>x</title><entry><title>A</title><id>a</id>
        <link rel="http://opds-spec.org/acquisition" type="application/x-ms-reader" href="a.lit"/>
        <link rel="http://opds-spec.org/acquisition" type="application/pdf" href="a.pdf"/></entry></feed>
        """
        let book = try #require(try OPDS.parse(Data(xml.utf8), base: base).publications.first)
        #expect(book.download?.fileExtension == "pdf")
        #expect(book.download?.url == URL(string: "https://komga.local:25600/opds/v1.2/a.pdf"))
    }

    @Test func knowsTheKindleTypesOfProjectGutenberg() {
        let link = URL(string: "https://www.gutenberg.org/ebooks/11.kf8.images")!
        #expect(OPDS.fileExtension(for: "application/x-mobipocket-ebook", url: link) == "mobi")
        #expect(OPDS.fileExtension(for: "application/vnd.amazon.mobi8-ebook", url: link) == "azw3")
        #expect(OPDS.fileExtension(for: "application/octet-stream", url: link) == nil)
    }

    @Test func readsAnOPDS2FeedWithGroups() throws {
        let json = """
        {"metadata": {"title": "Library"},
         "links": [{"rel": "search", "href": "/opds/v2/search{?query}", "templated": true}, {"rel": "next", "href": "?page=2"}],
         "navigation": [{"href": "/opds/v2/libraries", "title": "Libraries", "type": "application/opds+json"}],
         "groups": [{"metadata": {"title": "Keep reading"},
           "publications": [{"metadata": {"title": "Saga 1", "author": [{"name": "B. K. Vaughan"}], "identifier": "id-1"},
             "links": [{"rel": "http://opds-spec.org/acquisition", "href": "/b/1/file", "type": "application/vnd.comicbook+zip"}],
             "images": [{"href": "/b/1/thumb", "type": "image/jpeg"}]}]}]}
        """
        let feed = try OPDS.parse(Data(json.utf8), base: URL(string: "https://komga.local/opds/v2/catalog")!)
        #expect(feed.title == "Library")
        #expect(feed.navigation.map(\.title) == ["Libraries"])
        #expect(feed.groups.first?.title == "Keep reading")
        let book = try #require(feed.groups.first?.publications.first)
        #expect(book.author == "B. K. Vaughan")
        #expect(book.download?.fileExtension == "cbz")
        #expect(book.image == URL(string: "https://komga.local/b/1/thumb"))
        #expect(feed.search == .template("https://komga.local/opds/v2/search{?query}"))
        #expect(feed.next == URL(string: "https://komga.local/opds/v2/catalog?page=2"))
    }

    @Test func fillsTheTemplatesOfBothVersions() {
        #expect(OPDS.searchURL(template: "https://x.org/search?q={searchTerms}&start={startPage?}", query: "one piece & co")
            == URL(string: "https://x.org/search?q=one%20piece%20%26%20co&start="))
        #expect(OPDS.searchURL(template: "https://x.org/opds/v2/search{?query}", query: "saga")
            == URL(string: "https://x.org/opds/v2/search?query=saga"))
    }

    @Test func readsTheTemplateOfAnOpenSearchDescription() {
        let xml = """
        <OpenSearchDescription xmlns="http://a9.com/-/spec/opensearch/1.1/">
        <Url type="text/html" template="https://x.org/html?q={searchTerms}"/>
        <Url type="application/atom+xml;profile=opds-catalog" template="https://x.org/opds/search/{searchTerms}"/>
        </OpenSearchDescription>
        """
        #expect(OPDS.openSearchTemplate(Data(xml.utf8)) == "https://x.org/opds/search/{searchTerms}")
    }

    @Test func refusesAPageThatIsNotAFeed() {
        #expect(throws: OPDSError.notAFeed) { try OPDS.parse(Data("<html><body>Login</body></html>".utf8), base: base) }
    }

    @Test func resolvesTheTemplateOfASearch() {
        for (href, base, link) in [
            ("//cdn.test/s?q={searchTerms}", "https://x.test/opds/v2/catalog", "https://cdn.test/s?q={searchTerms}"),
            ("?q={searchTerms}", "https://x.test/opds/v2/catalog", "https://x.test/opds/v2/catalog?q={searchTerms}"),
            ("s{?query}", "http://[::1]:8080/opds/a", "http://[::1]:8080/opds/s{?query}"),
            ("s?q={searchTerms}&p={startPage?}", "https://x.test/my%20books/a", "https://x.test/my%20books/s?q={searchTerms}&p={startPage?}"),
            ("/p/{pageNumber}?w={maxWidth}", "https://x.test/opds/a", "https://x.test/p/{pageNumber}?w={maxWidth}"),
        ] { #expect(OPDS.absolute(href, base: URL(string: base)!) == link) }
    }

    @Test func putsTheWordsIntoATemplateWithMoreFields() {
        #expect(OPDS.searchURL(template: "https://x.test/search{?query,title,author}", query: "tea")?.absoluteString == "https://x.test/search?query=tea")
        #expect(OPDS.searchURL(template: "https://x.test/search?a=1{&page,query}", query: "tea")?.absoluteString == "https://x.test/search?a=1&query=tea")
        #expect(OPDS.searchURL(template: "https://x.test/search?q={searchTerms}{&page}", query: "tea")?.absoluteString == "https://x.test/search?q=tea")
    }

    @Test func readsAListOfRelationsAndATextInManyLanguages() throws {
        let json = #"{"metadata":{"title":{"en":"Shelf"}},"links":[{"rel":["next"],"href":"/p2"},{"rel":["search"],"href":"/s{?query}","templated":true}],"publications":[{"metadata":{"title":{"en":"Tea"},"author":{"name":{"en":"Asa"}}},"links":[]}]}"#
        let feed = try OPDS.parse(Data(json.utf8), base: URL(string: "https://x.test/")!)
        #expect(feed.title == "Shelf")
        #expect(feed.next?.absoluteString == "https://x.test/p2")
        #expect(feed.search == .template("https://x.test/s{?query}"))
        #expect(feed.publications.first?.title == "Tea")
        #expect(feed.publications.first?.author == "Asa")
    }

    @Test func downloadsTheBookAndNotItsSample() throws {
        func link(_ kind: String) -> String { #"<link rel="http://opds-spec.org/acquisition\#(kind)" type="application/epub+zip" href="/book\#(kind).epub"/>"# }
        func download(_ kinds: String...) throws -> String? {
            let feed = #"<feed xmlns="http://www.w3.org/2005/Atom"><title>A</title><entry><title>T</title><id>1</id>\#(kinds.map(link).joined())</entry></feed>"#
            return try #require(try OPDS.parse(Data(feed.utf8), base: URL(string: "https://x.test/")!).publications.first).download?.url.path
        }
        #expect(try download("/sample", "/buy", "/open-access") == "/book/open-access.epub")
        #expect(try download("/borrow", "") == "/book.epub")
        #expect(try download("/sample") == nil)
    }
}

@Suite struct OPDSEntityTests {
    @Test func readsAFeedWithAnEntityOfHTML() throws {
        let feed = Data("<feed xmlns=\"http://www.w3.org/2005/Atom\"><title>Caf&eacute;</title></feed>".utf8)
        let base = try #require(URL(string: "http://localhost/opds"))
        #expect(try OPDS.parseAtom(feed, base: base).title == "Café")
    }

    @Test func opensTheFeedOfAnEntryAndNotTheEntry() throws {
        let feed = try OPDS.parse(Data(#"""
        <feed xmlns="http://www.w3.org/2005/Atom"><title>T</title><entry><title>Series</title>
        <link rel="self" type="application/atom+xml" href="/entry/1"/><link rel="subsection" type="application/atom+xml" href="/list/1"/>
        </entry></feed>
        """#.utf8), base: URL(string: "https://x.test")!)
        #expect(feed.navigation.map(\.url.absoluteString) == ["https://x.test/list/1"])
    }
}
