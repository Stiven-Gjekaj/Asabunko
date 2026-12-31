import Foundation
import Testing
@testable import AsaCore

@Suite struct SourceLanguagesTests {
    @Test func languagesMatchCodesNamesAndAll() {
        #expect(SourceLanguages.matches("en", preferred: ["en-US"]))
        #expect(SourceLanguages.matches("English", preferred: ["en-GB"]))
        #expect(SourceLanguages.matches("multi", preferred: ["ja"]))
        #expect(SourceLanguages.matches("", preferred: ["ja"]))
        #expect(!SourceLanguages.matches("fr", preferred: ["en-US"]))
        #expect(!SourceLanguages.matches("Français", preferred: ["en"]))
        #expect(SourceLanguages.matches("pt-BR", preferred: ["pt-PT"]))
    }

    @Test func pickLeavesOutAdultSourcesUntilAllowed() {
        let code = URL(string: "https://x.test/a.js")!
        let sources = [
            SourceInfo(id: "1", name: "One", language: "en", version: "1", icon: nil, code: code, novels: false),
            SourceInfo(id: "2", name: "Two", language: "en", version: "1", icon: nil, code: code, novels: false, adult: true),
            SourceInfo(id: "3", name: "Three", language: "de", version: "1", icon: nil, code: code, novels: false),
        ]
        #expect(SourceLanguages.pick(sources, preferred: ["en"], adult: false).map(\.id) == ["1"])
        #expect(SourceLanguages.pick(sources, preferred: ["en"], adult: true).map(\.id) == ["1", "2"])
    }

    private func info(_ id: String, _ language: String = "en", version: String = "1", adult: Bool = false) -> SourceInfo {
        SourceInfo(id: id, name: id, language: language, version: version, icon: nil, code: URL(string: "https://list.test/code")!, novels: false, adult: adult)
    }

    @Test func anEmptyListRemovesNoSource() {
        let plan = SourceLanguages.sync([], installed: [info("one"), info("two")], adult: false)
        #expect(plan.remove.isEmpty && plan.install.isEmpty && plan.update.isEmpty)
    }

    @Test func aSaveInstallsTheMissingEnglishSourcesAndRemovesTheSourcesThatLeftTheList() {
        let available = [info("kept"), info("new", "English"), info("all", "multi"), info("japanese", "ja"), info("adult", adult: true)]
        // "gone" left the list. "japanese-old" is still in the list of an older save, so it stays.
        let available2 = available + [info("japanese-old", "ja")]
        let plan = SourceLanguages.sync(available2, installed: [info("kept"), info("gone"), info("japanese-old", "ja")], adult: false)
        #expect(plan.install.map(\.id) == ["new", "all"], "Only the English sources and the sources of all languages go in, and not two times.")
        #expect(plan.remove == ["gone"])
        #expect(plan.update.isEmpty, "A source with the version of the list does not download again.")
        #expect(SourceLanguages.sync(available, installed: [], adult: true).install.map(\.id) == ["kept", "new", "all", "adult"])
        #expect(SourceLanguages.sync(available, installed: [info("kept"), info("new"), info("all")], adult: false).install.isEmpty, "A save with no change installs nothing.")
    }

    @Test func anInstalledSourceGetsTheVersionOfItsList() {
        let available = [info("a", version: "2.0.0"), info("same", version: "2"), info("back", version: "1.9"), info("japanese", "ja", version: "3"), info("new", version: "5")]
        let installed = [info("a", version: "1.0.0"), info("same", version: "2"), info("back", version: "2.0"), info("japanese", "ja", version: "2")]
        let plan = SourceLanguages.sync(available, installed: installed, adult: false)
        #expect(plan.update.map(\.id) == ["a", "back", "japanese"], "The list decides the version, also when it is lower.")
        #expect(plan.update.map(\.version) == ["2.0.0", "1.9", "3"])
        #expect(plan.install.map(\.id) == ["new"])
        #expect(plan.remove.isEmpty)
    }
}
