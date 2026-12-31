import Testing
@testable import AsaCore

@Suite struct ChapterTextTests {
    @Test func readsTheTextThatThePageShows() {
        let html = """
        <html><HEAD><title>Title</title><style>.a > b { margin-top: 3px }</style></HEAD>
        <body><!-- a <b>note</b> --><p title="a > b">Salt &amp; Pepper.</p><p>A <b>W</b>onder,<br/>the caf&eacute;&#160;shut. Hy\u{AD}phen &lt;p&gt;</p>
        <script src="a.js"/><p>End</p><script>let word = 1;</script></body></html>
        """
        #expect(ChapterText.plain(html) == "Salt & Pepper. A Wonder, the caf\u{E9} shut. Hyphen <p> End")
        #expect(ChapterText.plain("no tags &") == "no tags &")
        #expect(ChapterText.plain("") == "")
    }

    @Test func keepsASignThatStartsNoTag() {
        #expect(ChapterText.plain("<p>I <3 you, don't go.</p><p>It's late.</p>") == "I <3 you, don't go. It's late.")
        #expect(ChapterText.plain("<p>a < b</p><p>next <</p>") == "a < b next <")
        #expect(ChapterText.plain("<?xml version=\"1.0\"?><!DOCTYPE html><p>One</p>") == "One")
    }
}
