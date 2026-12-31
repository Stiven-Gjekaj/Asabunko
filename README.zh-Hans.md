<div align="center">

<picture>
  <source media="(prefers-color-scheme: light)" srcset="assets/brand/logo-full-light.svg">
  <img src="assets/brand/logo-full.svg" alt="Asabunko" width="320">
</picture>

### 一款安静的漫画与轻小说阅读器

_你的文件与社区来源，汇于一款温暖的应用_

<p align="center">
  <a href="https://github.com/Stiven-Gjekaj/Asabunko/releases"><img src="https://img.shields.io/github/downloads/Stiven-Gjekaj/Asabunko/total?style=for-the-badge&label=downloads&labelColor=17130F&color=E34659&logo=github&logoColor=white" alt="Downloads"/></a>
  <img src="https://img.shields.io/badge/iOS-18%2B-17130F?style=for-the-badge&logo=apple&logoColor=white" alt="iOS 18 或更新版本"/>
  <img src="https://img.shields.io/badge/Swift-SwiftUI-17130F?style=for-the-badge&logo=swift&logoColor=white" alt="Swift 与 SwiftUI"/>
</p>

<p align="center">
  <a href="https://github.com/Stiven-Gjekaj/Asabunko/releases/latest"><img src="https://img.shields.io/github/v/release/Stiven-Gjekaj/Asabunko?style=for-the-badge&color=E34659&labelColor=17130F&label=Download" alt="下载最新版"/></a>
  <a href="https://ko-fi.com/stivengjekaj"><img src="https://img.shields.io/badge/Ko--fi-Support_this_project-17130F?style=for-the-badge&logo=ko-fi&logoColor=white" alt="在 Ko-fi 上支持本项目"/></a>
</p>

<p align="center">
  <a href="https://github.com/Stiven-Gjekaj/Asabunko/actions/workflows/ci.yml"><img src="https://github.com/Stiven-Gjekaj/Asabunko/actions/workflows/ci.yml/badge.svg" alt="CI"/></a>
  <img src="https://img.shields.io/badge/license-GPL--3.0-17130F?style=flat-square" alt="GPL-3.0 许可证"/>
</p>

[English](README.md) · 简体中文

</div>

---

## 概览

**Asabunko** 是一款 iPhone 与 iPad 应用，可阅读漫画、轻小说与网络小说。
“Asa”在日语中是清晨，“bunko”是小型文库本。应用有温暖的深色外观与纸张外观。

它既能读取设备上的文件，也能接入社区来源：OPDS 目录、LNReader 插件、
Suwayomi 服务器、Aidoku 来源与 Paperback 扩展。把来源 URL 一行一个粘贴进去即可，
与 ZettaStream 相同。

Asabunko 本身不内置任何来源。你的书籍只留在你的设备上。

## 功能

- 漫画：CBZ、CBR、CB7、CBT 文件，ZIP、RAR、7z、TAR 压缩包，以及图片文件夹。
  标题、作者与翻页方向来自 ComicInfo.xml
- 小说：EPUB、MOBI、AZW3、TXT、FB2 与 HTML 文件。章节及其标题来自书籍本身，
  或 TXT 文件的标题行
- PDF，可逐页阅读或单栏滚动
- 分页阅读器支持从右到左、从左到右或单栏纵向滚动，带缩放、宽屏双页、
  页面适配、边框裁切与可自定义的点按区域
- 小说阅读器支持自定义字体、字号、行距与边距，带章节列表、搜索、书签、
  高亮与朗读
- 书库分为两部分：继续阅读（显示页码与进度），以及你收藏的阅读列表
- 分类、搜索与阅读列表筛选，以及阅读历史，带私密模式
- 发现：横幅与各来源的热门、最新作品行
- 搜索：一次搜索全部来源。多个来源都有的作品只显示一次
- 作品页会比较各来源并显示章节最多的来源，你也可以改选其他来源
- 章节按卷分组，长篇则按每 50 话一组
- 每个来源的筛选与设置，以及来源登录
- 支持自绘或解密页面的 Aidoku 来源，如 MANGA Plus
- 在网页视图中完成站点的浏览器验证，如 Cloudflare
- 来源：一行粘贴一个 URL。应用会识别每个来源的类型并安装列表中的来源
- OPDS 目录，如 Komga、Kavita、Calibre-web：浏览、搜索、从服务器逐页读漫画
  并停在你上次的页码，或下载整本书
- 在 AniList 与 MyAnimeList 上同步阅读进度
- 通过 LNReader 插件阅读网络小说，边读边下载每一章
- Suwayomi 服务器，可运行 Mihon 的扩展
- Aidoku 来源，以 WebAssembly 在设备上运行
- Paperback 0.9 扩展，含其拦截器、状态与设置
- 检查全部在线书籍的新章节，也可在后台检查并通知，自动下载新章节
- 将书库备份与恢复为单个文件
- 主屏幕小组件，显示你正在读的书
- 分享书籍文件：CBZ、PDF 或 EPUB
- 界面语言：英文、日文与简体中文
- 保持屏幕常亮、阅读列表排序、标记章节已读、将一本或多本书迁移到其他来源
- 查看下载占用空间，删除已读章节
- 温暖深色、纸张或跟随设备的外观
- 有新版本时应用会提示

后续功能见 [TODO.md](TODO.md)。

## 添加来源

1. 打开“设置 → 来源”，点“添加来源”。
2. 粘贴 URL，一行一个，然后点“保存”。例如：

```
https://komga.example.com/opds/v1.2/catalog
https://raw.githubusercontent.com/LNReader/lnreader-plugins/plugins/v3.0.0/.dist/plugins.min.json
https://aidoku-community.github.io/sources/index.min.json
https://inkdex.github.io/extensions/0.9/stable
http://192.168.1.20:4567
```

3. 需要账号的服务器写成 `https://user:password@host/...`。密码存入钥匙串，
   列表中只显示用户名。
4. Asabunko 会安装每个列表中的英语来源，以及适用于所有语言的来源。成人来源
   默认不安装，需手动开启。左滑可移除来源，或打开列表添加其他语言的来源。

来源由你选择，你需对所选来源及所读内容负责。

## 安装

Asabunko 未上架 App Store。

**使用 SideStore 或 AltStore：** 添加一次以下来源，之后应用会从中获取每次更新。

```
https://stiven-gjekaj.github.io/sidestore-source/apps.json
```

**手动安装：** 每个发行版都附有未签名的 `Asabunko.ipa`。用以下工具签名安装：

- [AltStore](https://altstore.io) 或 [SideStore](https://sidestore.io)
- [Sideloadly](https://sideloadly.io)
- [TrollStore](https://github.com/opa334/TrollStore)（需 iOS 版本受其支持）

最新 IPA 始终可从以下地址获取：

```
https://github.com/Stiven-Gjekaj/Asabunko/releases/latest/download/Asabunko.ipa
```

## 项目结构

```
App/Sources/
  Model/        应用模型，管理书库与文件导入
  Screens/      书库、阅读器与设置
  Components/   封面、页面加载器与两种阅读器
  Theme/        温暖的配色与字体，源自 ZettaStream
AsaCore/        不依赖界面的部分及其测试
  Sources/CArchive/   系统 libarchive 的声明
  Sources/AsaCore/    压缩包、导入、ComicInfo.xml、书库、
                      OPDS 与在线来源的宿主
js/             来源的 JavaScript 库，由 scripts/build-js.sh 打包
UITests/        模拟器中的检查
assets/brand/   图标
docs/           每项选择背后的理由
scripts/        IPA 的构建
project.yml     XcodeGen 工程
```

## 构建

需要 XcodeGen，以及带有 Swift 6.3 或更新版本的 Xcode。

```
brew install xcodegen
git clone https://github.com/Stiven-Gjekaj/Asabunko
cd Asabunko
./scripts/build-ipa.sh
```

IPA 位于 `build/`。如需在 Xcode 中开发，运行 `xcodegen` 后打开
`Asabunko.xcodeproj`。

推送如 `v0.1.0` 的标签会触发工作流构建 IPA 并附加到发行版。

## 测试

```
swift test --package-path AsaCore
xcodegen
xcodebuild -project Asabunko.xcodeproj -scheme Asabunko -destination 'platform=iOS Simulator,name=iPhone 17' test
```

许多 UI 测试需要 scripts 中的小型测试服务器。它模拟来源、OPDS 目录、
AniList、MyAnimeList 与 Komga。以下脚本会启动服务器、运行 UI 测试，
并将结果写入 build/ui-tests.log：

```
scripts/test-ui.sh
scripts/test-ui.sh ReaderTests LibraryToolsTests
```

`DEVICE` 选择模拟器，`PORT` 选择服务器端口。每次打标签前在发行提交上
运行完整测试套件。没有服务器时，需要它的测试会被跳过。有一个单元测试会从
网络读取真实的 LNReader 插件，用
`ASABUNKO_LIVE=1 swift test --package-path AsaCore` 运行。

单元测试用 libarchive 自行制作 ZIP、7z 与 TAR 压缩包，覆盖压缩包阅读器、
页面自然排序、ComicInfo.xml、导入、封面与书库文件。UI 测试制作一个 CBZ，
导入空书库，从右到左阅读，并切换外观。

## 文档

- [docs/decisions.md](docs/decisions.md)：每项选择及其理由
- [CHANGELOG.md](CHANGELOG.md)：变更内容与时间
- [TODO.md](TODO.md)：后续发行计划
- [AGENTS.md](AGENTS.md)：在此工作的智能体需遵循的规则

## 许可证

GPL-3.0-or-later。每个副本与复刻都必须保留本许可证并公开其源码。
见 [LICENSE](LICENSE)。Karla 采用 SIL 开源字体许可证，见
[licenses/](licenses/Karla-OFL.txt)。应用链接系统 libarchive，采用 BSD 许可证。
Aidoku 来源运行于 WasmKit，采用 Apache License 2.0，另有 SwiftSoup，
采用 MIT 许可证。JavaScript 包包含 cheerio、htmlparser2、dayjs、
@noble/ciphers 与 core-js，采用 MIT 许可证。其许可证文本位于
`AsaCore/Sources/AsaCore/Resources/libraries.js` 末尾。
