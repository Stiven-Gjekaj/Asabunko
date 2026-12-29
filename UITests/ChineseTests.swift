import XCTest

/// The app in Simplified Chinese: the tabs, the Library, and Settings show the text of the catalog.
final class ChineseTests: XCTestCase {
    func testShowsEachTabInSimplifiedChinese() throws {
        continueAfterFailure = false
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("asabunko-ui-\(UUID().uuidString)")
        let app = XCUIApplication()
        app.launchEnvironment["ASABUNKO_ROOT"] = folder.path
        // A device in Chinese asks for zh-Hans-CN, so the test also checks that this finds the zh-Hans text.
        app.launchArguments += ["-AppleLanguages", "(zh-Hans-CN)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(app.staticTexts["书架是空的"].waitForExistence(timeout: 10), "The empty shelf is in Chinese.")
        for tab in ["书库", "发现", "搜索", "设置"] {
            XCTAssertTrue(app.tab(tab).exists, "The tab \(tab) is in Chinese.")
        }
        app.tab("设置").tap()
        let look = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '外观'")).firstMatch
        XCTAssertTrue(look.waitForExistence(timeout: 5), "Settings is in Chinese.")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Settings in Chinese"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private let words = LanguageWords(
        language: "zh-Hans-CN", locale: "zh_CN",
        library: "书库", discover: "发现", search: "搜索", settings: "设置",
        appearance: "外观", looks: ["跟随系统", "暖调深色", "纸张"],
        readingMode: "阅读模式", modes: ["从左到右", "从右到左", "垂直滚动"],
        close: "关闭", done: "完成", continueReading: "继续阅读", readList: "阅读列表", all: "全部", dateAdded: "添加日期",
        filter: "筛选阅读列表", filters: ["未读", "在设备上", "漫画", "小说"],
        pageLayout: "页面布局", fits: ["适配屏幕", "按宽度适配", "按高度适配"], taps: ["左右翻页", "两侧均翻页", "不翻页"],
        textSettings: "文本设置", fonts: ["衬线", "无衬线"],
        pagePlace: "第 1 页 / 共 3 页", novelPlace: "第 1 章 / 共 3 章", seriesPlace: "第 1 章 /", pageCount: "1 / 3",
        addSources: "添加来源", sources: "来源", sourceList: "来源列表", save: "保存", saved: "已保存 1 个来源。",
        examples: [
            "OPDS 目录：Komga、Kavita、Calibre-web", "LNReader 插件（用于网络小说）",
            "Aidoku 来源", "Paperback 0.9 扩展", "Suwayomi 服务器（用于 Mihon 扩展）",
        ],
        kind: "Aidoku 来源", comicSource: "· 漫画",
        popularNow: "当前热门", popularComics: "热门漫画", searchTitles: "搜索作品", kinds: ["全部", "漫画", "小说"],
        notImported: "部分文件未能导入。", noImages: "文件中没有图片。"
    )

    func testShowsTheChoicesOfSettings() throws { try checkChoicesOfSettings(words) }
    func testShowsTheLibraryAndTheReaders() throws { try checkLibraryAndReaders(words) }
    func testShowsTheSourcesAndAnOnlineComic() throws { try checkSources(words) }
    func testShowsTheFaultOfAnImport() throws { try checkImportFault(words) }
}
