<div align="center">
  <a href="../README.md"><img src="../assets/brand/icon-512.png" alt="Asabunko" height="44"></a>
</div>

# Decisions

Each choice of the owner is written here, with its reason. A new choice that
replaces an old one names the old one.

## 2026-10-23: A universal reader for iOS

- Asabunko reads manga, comics, and light novels and web novels on iPhone
  and iPad. The lowest version is iOS 17.
- "Asa" is the morning and "bunko" is a small paperback library in Japanese.
- A visual novel here is a light novel or a web novel: text with images. The
  app does not play visual novel games, such as Ren'Py games.
- The app reads each format that is well known, in the files of the user and
  from the source ecosystems of the community.
- Reason: the owner asked for one app for all of these formats.

## 2026-10-23: Native Swift, with a core package

- The app is native Swift with SwiftUI.
- XcodeGen makes the Xcode project from `project.yml`. The generated project
  is not in the repository.
- The parts that do not need a screen are in the Swift package `AsaCore`.
  They build and test on a Mac with `swift test`, with no simulator.
- Reason: the same form as Polytechnium and ZettaStream for iOS. The tests
  run in seconds.

## 2026-10-23: An unsigned IPA for sideloading

- The app is not in the App Store.
- A tag such as `v0.1.0` builds an unsigned `Asabunko.ipa` and attaches it to
  a release on GitHub. The SideStore source of the owner shows each release.
- Reason: the same plan as Polytechnium. The App Store does not take an app
  that reads from community sources.

## 2026-10-23: The archives open with the libarchive of the system

- The SDK of iOS has libarchive, but not its headers. `AsaCore/Sources/CArchive/shim.h`
  declares the functions that the app uses.
- libarchive reads ZIP, RAR, RAR5, 7z, and TAR. So the app reads CBZ, CBR,
  CB7, and CBT with no library from another party.
- Reason: the app stays small and has no code under the GPL or the license of
  unrar. The App Store does not take an app that links a library with no
  public headers, but a sideloaded app can.

## 2026-10-23: The pages of a comic are copied at the import

- The import copies each image of the archive or the folder into a folder of
  the book, with the names 0001.jpg, 0002.png, and so on, in the natural
  order of their paths. The app does not keep the archive.
- A file of macOS, such as `__MACOSX/` or `._page.jpg`, is not a page. A path
  with a ".." part is not a page.
- The app never uses a name from an archive as a path.
- Reason: a page opens with no work on the archive, also for a solid RAR or
  7z, where one page needs the pages before it. A name in an archive can
  point out of the folder.

## 2026-10-23: ComicInfo.xml

- The import reads ComicInfo.xml, the format of ComicRack, when the archive
  or the folder has it. The title is "Series Number: Title".
- "Manga" with the value "YesAndRightToLeft" opens the book from the right to
  the left. The value "Yes" does not change the direction.
- Reason: this is the metadata that Komga, Kavita, Mihon, and ComicTagger
  write.

## 2026-10-23: The reading modes

- The modes are left to right, right to left, and vertical scroll.
- The library has one mode. A book can have its own mode, which the user
  chooses in the reader. The mode of the library is right to left at the
  start.
- A tap at the left or the right third of the screen turns the page. In a
  manga, the left edge goes forward. A tap in the middle shows or hides the
  bars.
- Reason: most of the content is manga. A western comic and a webtoon need
  the other two modes.

## 2026-10-23: The look

- The theme comes from ZettaStream: the layout, the Karla font, the cards,
  and few colours. It is more comforting than ZettaStream.
- The dark form is warm charcoal, not black. The light form is paper, a
  cream colour. The accent is apricot in the dark form and terracotta on
  paper.
- The corners have a radius of 14 points in place of 8. The covers have a
  soft shadow.
- The user chooses "Same as the device", "Warm dark", or "Paper" in Settings.
- Reason: the owner asked for the ZettaStream theme, more comforting and not
  so minimal, with a warm dark form and a paper form.

## 2026-10-23: One language

- The text of the app is in English.
- Reason: the readers of the sources are in many countries. A second language
  can come later with the form of Polytechnium.

## 2026-10-23: The data on the device

- The library is one JSON file in the Application Support folder. The pages
  are in a folder for each book next to it.
- The file has a form number. An app reads an older form, and does not read a
  newer form.
- The app has no account, no server, and no analytics.
- Reason: a file is easy to examine and to back up.

## 2026-10-23: The sources of the community

The research of 2026-10-23 found these facts:

- Aidoku sources are WebAssembly. Their list is
  `https://aidoku-community.github.io/sources/index.min.json`. The interface
  is published by aidoku-rs under the MIT License. AidokuRunner, the host of
  the Aidoku app, is not open source.
- Paperback 0.9 extensions are JavaScript bundles with a `versioning.json`.
  JavaScriptCore can run them.
- LNReader plugins are JavaScript for novels, under the MIT License, with a
  list of about 320 plugins. JavaScriptCore can run them.
- Mihon extensions are Android APK files. iOS cannot run them. A Suwayomi
  server runs them and gives a GraphQL API.
- Komga, Kavita, Calibre-web, and Suwayomi give OPDS 1.2. Komga also gives
  OPDS 2.0.

The choices:

- The app has its own host for each ecosystem. It does not copy code from the
  Aidoku app, Paperback, or AidokuRunner.
- The app does not have a source in it. The user adds the URL of a list.
- Reason: the owner asked for a universal app. Each of these ecosystems can
  run on iOS, except Mihon, which runs through Suwayomi.

## 2026-10-23: Version numbers

- The versions start at 0.1.0. Each release before 1.0.0 adds one large
  function:
  - 0.1.0 the library and the comic archives
  - 0.2.0 EPUB and text novels
  - 0.3.0 PDF
  - 0.4.0 OPDS servers
  - 0.5.0 LNReader plugins, for novels on the web
  - 0.6.0 Aidoku sources
  - 0.7.0 Paperback 0.9 extensions
  - 0.8.0 Suwayomi servers, for Mihon extensions
- 1.0.0 has all of these functions, with a backup of the library.
- From 1.0.0, a fix raises the patch number, a new function raises the minor
  number, and a change that an older version cannot read raises the major
  number.
- Reason: the same plan as Polytechnium. The files of the user come first,
  so the app is useful before it reads a source.

## 2026-10-23: The logo of the owner

- The owner gave the logo: a girl who reads a manga, with a red morning sun
  behind her and the word "asabunko" under her.
- The app icon is the mark with no word, on a dark ink background. The
  empty shelf shows the mark.
- The README shows the full logo as its banner.
- The accent of the app is the red of the logo, `#FF5866` in the dark form
  and `#C42F45` on paper. This replaces the apricot and the terracotta of
  "The look". The background, the paper, and the corners do not change.
- Reason: the owner asked for the logo in the app and on GitHub. One red in
  the icon and in the app makes one brand.

## 2026-10-23: The novels

- An EPUB, a TXT, an FB2, and an HTML file become a novel: a folder with the
  files of the chapters and `novel.json`, which lists the chapters with their
  titles. One reader shows each of them.
- An EPUB keeps all of its files in content/. Its chapters are the items of
  its spine, with the titles of its nav or its NCX.
- A TXT file gets a chapter at each line such as "Chapter 12", "Prologue",
  or "第十二章", when it has two such lines or more. Else a long text gets
  parts of about 60000 characters.
- After "chapter", "chap.", "part", "volume", or "book", a heading needs a
  number: digits, a Roman numeral, a number word, or "the First". Any text can
  follow digits. A number in letters needs the end of the line, a separator,
  or a space and no small letter after it.
- Reason: a TXT file with hard line breaks has lines of prose such as "part of
  the crew" and "part one of the plan". Such a line is not a chapter.
- A TXT file that is not UTF-8 is read as Shift JIS when it gives kana, as
  GB18030 when many of its bytes are above 0x7F, or as Windows-1252.
- An EPUB with an encrypted chapter does not import. The app reads only books
  with no DRM.
- Reason: the web novels and the light novels of the owner come as EPUB and
  TXT. FB2 is common for Russian books. One form of chapter lets the novels of
  the web sources use the same reader later.

## 2026-10-23: The reader of novels

- A chapter shows in a web view, from the top to the bottom. The app keeps
  the chapter and the place in it, from 0 to 1.
- The scripts of the book do not run. The scripts of the app run in their own
  world. They apply the style, give a viewport, keep the place, and report a
  tap.
- The style of the app goes over the style of the book: the colours of the
  look, a serif font, a sans serif font, or Karla, the size, the line
  spacing, the margins, and justified text.
- A link to a chapter opens that chapter. A link to the web opens in Safari.
- Reason: a scroll is the same on a phone and a tablet, and a chapter of a
  web novel is one long page. A book can hold a script, which must not run
  with the files of the app.

## 2026-10-23: The form of the library before 1.0.0

- The library stays in form 1 up to 1.0.0. A new field gets its first value
  when an older file does not have it.
- Reason: there is no backup before 1.0.0, so an older version of the app
  never reads a newer file. 1.0.0 writes the form that the backup uses.

## 2026-10-23: The PDF

- The import copies the PDF into the folder of the book as `book.pdf`. The
  cover is its first page, drawn on white.
- A PDF opens in the reader of pages, with PDFKit. The three modes are the
  modes of the comics. The mode of a PDF is left to right at the start.
- A PDF that needs a password does not import.
- Reason: a PDF keeps its own pages, so the app does not change them. Most
  PDFs are western documents and scans.

## 2026-10-23: The square logo and a softer red

- The app icon is the square logo of the owner, with no word. Its red is
  softer: each red pixel loses 18 percent of its saturation and 10 percent
  of its brightness. `assets/brand/render.swift` makes this change.
- The accent of the app is the new red, `#E34659` in the dark form and
  `#B8303F` on paper. This replaces the reds of "The logo of the owner".
- Reason: the owner gave a square logo for the icon and asked for a softer
  red.

## 2026-10-23: The source list is a paste box

- The source list is text, one URL on each line, as in ZettaStream. Save
  replaces the full list. The Paste button of the system reads the
  clipboard with no prompt.
- Asabunko finds the kind of each line from its URL: "/opds" is a catalog,
  "plugins.min.json" is LNReader, "index.min.json" is Aidoku,
  "versioning.json" is Paperback, and the port 4567 is Suwayomi. When the URL
  does not tell, the app reads the URL and finds the kind from its content.
- "https://user:password@host/..." gives a user name and a password. The
  password goes to the Keychain of the device. The list shows the user name
  and no password. A line with the same URL and user name keeps its
  password.
- The app sends the password only to the host of its source.
- Reason: the owner asked for the paste box of ZettaStream. The form with a
  password field also made iOS ask to save the password.

## 2026-10-23: The OPDS catalogs

- The app reads OPDS 1.2, in Atom, and OPDS 2.0, in JSON. It follows the
  navigation links, the groups, the next pages, and the search of OpenSearch
  or of a URL template.
- A book can stream with the Page Streaming Extension, page by page, or
  download into the library. The download takes the first file that the app
  can import.
- A page from the network stays in the caches folder of the app.
- The app can open http:// servers, because a server at home often has no
  certificate. The user chooses each server.
- Reason: Komga, Kavita, Calibre-web, and Suwayomi give OPDS. It is the most
  common way to read a library of your own.

## 2026-10-23: The JavaScript sources

- LNReader plugins and Paperback extensions are JavaScript. They run in
  JavaScriptCore, one context for each source, on its own queue.
- The app gives the functions of a browser that the sources use: fetch,
  Headers, Response, FormData, timers, TextDecoder in each encoding of iOS,
  atob and btoa, URL, and URLSearchParams. URLSession makes the requests.
- `js/libraries.js` bundles cheerio, htmlparser2, dayjs, the AES of
  @noble/ciphers, and the URL functions of core-js. `scripts/build-js.sh`
  makes the bundle with esbuild. The bundle is in the repository, so a build
  of the app does not need Node.
- A call into a source has a limit of 60 seconds.
- Reason: JavaScriptCore is in iOS, and these libraries are what the plugins
  ask for with require().

## 2026-10-23: The LNReader plugins

- A line with "plugins.min.json" is a list of LNReader plugins. The user
  installs the plugins that they want. The app keeps the code of each one in
  the folder of the library.
- The app gives the modules of the LNReader app to a plugin: cheerio,
  htmlparser2, dayjs, urlencode, and the @libs modules. fetchProto is not
  there, so the few plugins that need protobuf do not work.
- The storage of a plugin stays only while the app runs.
- Reason: the plugins are under the MIT License and need only these
  modules. The protobuf library is large, and only a few plugins use it.

## 2026-10-23: An online book in the library

- A novel or a series of a source goes into the library as a book with its
  origin: the line of the source list, the source, and the series.
- Its folder has `novel.json`, with each chapter of the source in order. A
  chapter of a novel downloads into its file the first time it opens. The
  reader then downloads the next chapter too.
- The page of the series adds the new chapters. A chapter that the source
  removes stays in the book.
- To read a chapter adds the series to the library, so that the place stays.
- Reason: one form of book lets the novels of the web use the reader of
  novels, with no network after the download.

## 2026-10-23: iOS 18

- The lowest version is iOS 18. This replaces iOS 17 of "A universal reader
  for iOS".
- Reason: WasmKit, the WebAssembly runtime of the Aidoku sources, needs iOS
  18 from version 0.3.0. iOS 18 runs on the same iPhones and iPads as iOS 17,
  from the iPhone XS, so no device is lost.

## 2026-10-23: The order of the releases of the sources

- 0.6.0 is Suwayomi, 0.7.0 is Aidoku, and 0.8.0 is Paperback. This replaces
  the order of "Version numbers", which had Aidoku, Paperback, and then
  Suwayomi.
- Reason: the client of Suwayomi was ready first. Each release still adds one
  large function.

## 2026-10-23: The Suwayomi servers

- A line with "suwayomi", "tachidesk", or the port 4567 is a Suwayomi server.
  The app sends GraphQL to /api/graphql.
- The sources of the server are the sources of its extensions. The local
  source of the server is not there. The user shows the sources that they
  want, with no download, because they run on the server.
- The password of the line goes to the server for each request and for each
  page of the server, and not to another host.
- The chapters come from the oldest to the newest, in the reverse of the
  order of the source.
- Reason: Mihon extensions are Android code, which iOS cannot run. A Suwayomi
  server runs them and gives them to the app.

## 2026-10-23: The sources for adults

- A list can mark a source for adults. The app hides these sources until the
  user turns on "Show sources for adults" in Settings.
- Reason: a calm default. The user decides.

## 2026-10-23: The Aidoku sources

- A line with "index.min.json" or "aidoku" is a list of Aidoku sources. Each
  source is an .aix package: a ZIP with Payload/main.wasm and
  Payload/source.json. The app keeps the package of each source that the user
  installs.
- The sources run in WasmKit, a WebAssembly interpreter in Swift, one
  instance for each source, on its own queue. The imports of the network
  wait for the answer on that queue.
- The host follows the new interface of aidoku-rs, under the MIT License:
  the env, std, net, html, and defaults imports, the postcard data, and the
  result buffers of the exports. The html imports use SwiftSoup, which has
  the behaviour of jsoup that the sources expect.
- The app reads the imports of each module. An import that the host does not
  have, such as js or canvas, gets a stub of the same type that gives an
  error. So a source that needs a web view or that draws its pages again
  fails with a message, and the other sources load.
- The app does not use AidokuRunner, the host of the Aidoku app, because it
  is not open source.
- The popular list is a listing with a name such as "popular" or "hot". The
  latest list is a listing with a name such as "latest" or "update". With no
  such listing, the popular list is a search with no words.
- A source with "novel" in its name is a source of novels. Its text, in
  Markdown, becomes the HTML of a chapter.
- Reason: Aidoku Community has about 140 sources for iOS, and the interface
  of aidoku-rs is published under the MIT License.

## 2026-10-23: The Paperback extensions

- A line with "versioning.json", "paperback", or "inkdex" is a repository of
  Paperback 0.9 extensions. The URL can be the folder or its
  versioning.json. Each extension is <Id>/index.js. An extension with no
  chapters or no search, such as a tracker, is not in the list.
- Each extension runs in its own JavaScript context. The prelude
  `paperback.js` gives the Application global of the types of the Paperback
  toolchain, under the MIT License: selectors, interceptors,
  scheduleRequest, state, and the functions for text, Base64, and MD5.
- Each interceptor gets the request that the one before it gave. The
  answers go back through the interceptors in the reverse order.
- The state is JSON with a tag for each Date, because the cookie store of the
  extensions keeps dates. It stays in a file next to the code.
- crypto.subtle has the digests, AES-CBC, and AES-GCM, with CryptoKit and
  CommonCrypto in Swift.
- The pages and the covers get the headers of the request interceptors. The
  response interceptors do not run on the images.
- executeInWebView and the Cloudflare challenge are not there yet.
- Reason: the Paperback app is not open source, but the types and the
  toolchain are. Inkdex has 68 extensions for version 0.9.

## 2026-10-23: The contrast of the accent

- The accent in the dark form is `#EE6271`, a lighter form of the red of the
  logo. This replaces `#E34659` of "The square logo and a softer red" for the
  accent. The icon keeps `#E34659`.
- The contrast of each text colour on each background, by WCAG 2:
  - paper: the text 12.5 or more, the grey text 5.2 or more, the accent 4.8
    or more, and the text on the accent 5.6.
  - warm dark: the text 12.7 or more, the grey text 5.6 or more, the accent
    4.8 or more, and the text on the accent 6.0.
- The accessibility audit of the UI tests counts a contrast finding and a
  clipped text as notes, as in ZettaStream. Each other finding fails the test.
- Reason: `#E34659` had a contrast of 3.8 on the cards of the dark form, which
  is less than the 4.5 of WCAG AA.

## 2026-10-23: The backup

- The backup is one JSON file: the library with the places, the source list
  with no passwords, the installed sources, and the chapters of each online
  book. It does not hold the files of the books.
- A restore puts the backup in the place of the library. An online book
  comes back with its chapters, which download again. A book from a file
  comes back only when its files are on the device. The app names the other
  books, so that the user imports them again.
- The code of each installed source downloads again after a restore.
- A backup has a form number. A backup of a newer form does not restore.
- Reason: the data stays on the device, so the user needs a way to move it
  to a new phone. The files of the books can be large, and the user has them.

## 2026-10-23: What 1.0.0 has

- 1.0.0 has the functions of 0.1.0 to 0.8.0, with the backup and the check
  for new chapters.
- The checks of 1.0.0: 95 unit tests of the core package, in a debug and a
  release build, and the UI tests of the simulator. The UI tests import and
  read a manga, an EPUB, and a PDF, change the look, run the accessibility
  audit, and use each kind of source with the test server of the scripts.
  Three live unit tests read five real LNReader, Aidoku, and Paperback sources from
  the web with `ASABUNKO_LIVE=1`.
- The checks that need a real iPhone are in the roadmap.
- Reason: the owner asked for the full app up to 1.0.0.

## 2026-10-23: The icon from the banner

- The app icon is the mark of the banner, `logo-full.png`, with no word. This
  replaces the square logo of "The square logo and a softer red".
- The mark is taller than it is wide. It fills the width of the icon, and
  about 3 percent of its height goes out at the top and at the bottom. So no
  black bar shows at the sides.
- The red of the icon is the red of the banner, `#FF5866`. The accent of the
  app does not change.
- Reason: the owner asked for the mark of the banner as the icon, with no
  bars at the sides.

## 2026-10-23: Chapters on the device

- A download writes the pages of a chapter to a `.part` folder. The folder
  gets its final name and a `.complete` mark only when all pages are there.
  So a stopped download never looks complete.
- Each page has three attempts. One queue downloads one chapter at a time.
- The reader opens the files of a downloaded chapter before it asks the
  source.
- The roadmap has no check with a real OPDS or Suwayomi server. The owner
  does not use a server.
- Reason: the owner asked for the roadmap tasks that need no work from the
  owner.

## 2026-10-23: Search, Discover, and the read list

- The app finds titles as ZettaStream does. Search asks all installed
  sources, and Discover shows their popular titles. The Browse tab of the
  sources is gone. The sources are in Settings, Sources.
- Search joins the titles of many sources by a key: the letters and the
  digits of the title in lowercase, with no accents. The same title comes
  first, then the title that more sources have.
- The page of a title asks each source of the title at the same time. The
  source with the most different chapter numbers wins. A source that lists a
  chapter once for each group gives a high count of chapters, but not more
  chapters.
- The source of a book in the library always wins, so that the place of the
  user stays.
- Save installs all sources of a list in the languages of the device, and
  the sources for all languages. Adult sources stay out until the user turns
  them on. Four sources install at the same time.
- A book has a `listed` mark. The read list holds the listed books. A title
  that the user only opens is in the library to keep the place, but not in
  the read list. A book of an older version is listed.
- The volume of a chapter comes from its title, such as "Vol. 2 Ch. 10".
  Aidoku and Paperback put the volume number in the title.
- Discover asks at most 10 sources, so that it opens fast.
- Reason: the owner asked for search, Discover, and the read list as in
  ZettaStream, with no install button, and with volumes and ranges.

## 2026-10-23: Kindle books

- The importer reads the PalmDB records itself. No library on iOS reads
  MOBI, and the format is small: PalmDOC compression, the trailing entries
  of each text record, and the EXTH facts.
- A KF8 book keeps its text as skeletons and fragments. The importer reads
  the SKEL and FRAG indexes and puts each fragment into its skeleton, as
  calibre does. Each skeleton is one chapter.
- A joint file has a MOBI 6 part and a KF8 part. The importer reads the KF8
  part, because it keeps the styles.
- Links to a place in the full text, such as `filepos` and `kindle:pos`, go.
  The chapter list does the same work.
- The HUFF/CDIC compression and DRM stop the import with a message. Only
  books of the Kindle store use them.
- The checks: unit tests that build MOBI bytes, a UI test that imports a
  MOBI, and a live test with the AZW3 and MOBI files of Project Gutenberg.

## 2026-10-23: Filters and settings of the sources

- One model holds the filters and the settings of all kinds of source: a
  text, a switch, one choice, many choices with an optional exclude, and a
  sort with an optional ascending order.
- Aidoku: the filters come from `filters.json` of the package, and the
  settings from `settings.json`. A search sends the values as postcard
  `FilterValue` items. A setting goes into the defaults of the source in the
  form that aidoku-rs reads. The dynamic filters of `get_filters` do not show
  yet. The sources of Aidoku Community use the static file.
- LNReader: the filters come from `plugin.filters`, and the list gets the
  values in `popularNovels`. The settings come from `pluginSettings`. The
  values go into the storage of the plugin and into a file next to its code.
  A search of LNReader has no filters.
- Paperback: the filters come from `getSearchFilters`, and the search gets
  them in its query. The settings of Paperback are forms with their own
  layout. See "The settings forms of Paperback".
- Suwayomi gives no filters or settings yet.

## 2026-10-23: Canvas, js, and the browser check

- The canvas module of Aidoku draws in a CoreGraphics bitmap with its
  origin at the top left, as in aidoku-rs. An image keeps the bytes of its
  download, because a source such as MANGA Plus reads the bytes, decrypts
  them, and makes a new image of them.
- A source with `process_page_image` gets each page before the reader. The
  host downloads the pages at the same time, the source draws them one at a
  time, and the reader gets PNG files. A download of the chapter copies
  these files.
- The js module runs `context_*` in JavaScriptCore. `webview_*` runs in a
  web view with no window. The queue of the source waits while the main
  thread works.
- A browser check, such as the challenge of Cloudflare, shows a banner, not
  a sheet, so that the app does not open a page that the user did not ask
  for. After the check, the cookies of the site go to the cookie store of
  the session, and the screens with a fault load again.
- The checks on a real iPhone are now tests on the simulator: the RAR files
  of the tests of libarchive, a CBZ of 600 pages, and, in 2.0.0, a backup
  through the Files picker. The owner has no server, so the real server check left the list
  before.

## 2026-10-23: The review for 2.0.0

- A second agent read the full app for faults, speed, and comforts, with no
  knowledge of the choices of the first. It gave 30 findings. The owner asked
  for the fixes and a test of each one before 2.0.0.
- A library file that does not load locks the saves. Reason: one bad value
  made the next save write an empty library over the books of the user.
- The library saves 0.4 seconds after the last change, and at once when the
  app goes to the background. The file has no spaces now.
- A downloaded chapter needs pages that ImageIO can read.
- A move to another source maps the place by the number of the chapter in
  its title, and else by the same part of the list. The chapters of the old
  source leave the device.
- At most 24 sources stay loaded. A source that leaves the memory loads
  again when a screen asks for it.
- The search does not stop the calls of a source that are in progress. A
  source runs on one queue, and a call in WebAssembly or JavaScript cannot
  stop half way. This stays as it is.
- protobufjs 7.4.0 is in the bundle of the JavaScript libraries, for the
  gRPC calls of LNReader plugins.
- A second agent tested the source lists again with the new code. The list
  for the owner is in `private/`, which git does not keep.

## 2026-10-23: The dynamic filters of Aidoku

- A source that exports `get_filters` gives its filters as postcard
  `Vec<Filter>`. The host decodes each filter into the same dictionary as an
  item of `filters.json`, so one function makes the options of both kinds.
- The filters of `filters.json` come first, and the filters of `get_filters`
  after them. A filter with an ID that is already in the list does not come
  two times.
- The value of a check filter goes to the source only when the user changed
  it. The ABI does not tell what 0 means. A range filter does not show yet.
- The search of Toonkotsu gives no titles, with filters and with none. Its
  lists work. This is a fault of that source or its site, not of the filters.
- 10 of the 140 sources of Aidoku Community export `get_filters`. The live
  test reads the filters of Kagane and searches with one of them.

## 2026-10-23: The settings forms of Paperback

- The settings of a Paperback extension are a form from `getSettingsForm`.
  A form has sections of rows, and a row can open a child form.
- `paperback.js` keeps each open form under an ID. It sends the host the
  sections and the rows as JSON, with no hidden rows and no functions.
- An action of the user calls the selector of the row. Then the form goes to
  the host again, because the extension can change the rows after each action.
  So `reloadForm` needs no work of its own.
- A form with `requiresExplicitSubmission` shows a Save button. Save calls
  `formDidSubmit`, and the screen closes.
- The root form is made again each time that the user opens the settings.
  The screen of a form loads the form again when a child form closes.
- A sign-in row with OAuth shows, but it does nothing. It needs a web view
  and a redirect, and no extension of the lists needs it to read.
- The live test opens the 7 child forms of MangaDex, with 59 rows.

## 2026-10-23: The gaps of the sources

- An Aidoku range filter goes to the source as `FilterValue::Range` with the
  tag 5. A bound that the user leaves empty is None. A range with no bound
  does not go.
- The settings of an Aidoku source are a form, as the settings of a
  Paperback extension are. A group is a section. A page, a list of choices,
  and an editable list are child forms. The settings of `get_settings` come
  after the settings of settings.json.
- A sign-in of Aidoku keeps the keys that the Aidoku app writes: the key of
  the setting holds "logged_in" or the token, and the user name, the
  password, and the cookies go in the keys with ".username", ".password",
  ".keys", and ".values". A sign-in with PKCE keeps its verifier in
  ".codeVerifier" until the sign-in ends.
- A Paperback OAuth row gets a page with a state and, for PKCE, a challenge.
  The token request goes to the token endpoint of the extension, and the
  extension gets the refresh token and the access token.
- `executeInWebView` of Paperback loads the page in a hidden web view with a
  store of its own. The script runs as the body of an async function. An
  empty result asks again for 15 seconds, because a page can set its value
  after the load. 2 of the 68 Inkdex extensions call it: MangaFire and
  AllManga.
- Suwayomi gets each mutation with one input object, because the names of
  the types of its parts come from a rule of graphql-kotlin and the app did
  not test them on a real server. The filters and the preferences use the
  position of each item, as the server does.
- `searchNovels` of LNReader has no filters. A plugin with a text filter
  named "search", "keyword", "keywords", or "query" gets the words in that
  filter, and its list does the search.
- The automatic install of a source list takes only English sources and
  the sources of all languages. A save brings each list up to date: it
  installs what is missing and removes what left the list. A source that the
  user removed by hand comes back at the next save.
- The vertical reader reads the size of each strip from the head of its file,
  and loads three strips ahead. In the UI test of 20 fast swipes, the jumps
  of the column went from 3 to 0. The late frames of the simulator change
  with the load of the Mac, so that test does not check them.

## 2026-10-23: New chapters

- A check in the background is a BGAppRefreshTask. iOS chooses the time.
  The app asks for one hour after the last check at the earliest. The check
  is off until the user turns it on, and the switch asks for notifications.
- A check in the background asks only the books of the read list. The
  manual check asks all online books, as before.
- The new chapters of each check go into the library file, at most 300,
  the newest first. A chapter that is in the list already does not come two
  times.
- The simulator has no background tasks. So the UI test starts the app with
  ASABUNKO_CHECK_NOW=1, which runs the same function as the task of iOS.
- "Download only on Wi-Fi" uses the path of NWPathMonitor. A network that
  is expensive is not Wi-Fi.

## 2026-10-23: The library tools

- A book can be in many categories, or in none. "All" shows the full read
  list. A removed category leaves each book, and the books stay in the read
  list.
- The search of the library looks at the title and the author. The filters
  join with "and".
- The history keeps one entry for each place of a book on each day: the
  chapter of a novel or a series, or the comic as one entry. It keeps at
  most 500 entries, the newest first.
- A change of the time of the last read is a read. So the history has no
  calls of its own in the readers. A comic now notes a read when it opens,
  so a book goes into Continue reading on the first open.
- Private reading keeps the old time of the last read. So the book does not
  move in Continue reading, and the history does not change.
- The move of many books uses the same match as the page of a title: a
  title of the new source must start with the title of the book. The user
  sees the matches and can turn off each one before the move.

## 2026-10-23: The reader

- Two pages show side by side when the screen is wider than it is tall. The
  first page stays alone, because it is the cover. A page that is wider than
  it is tall stays alone, because it is a spread already. "Move the pairs by
  one page" puts the first page into a pair too.
- A turn goes by one spread. The page of a spread that the app keeps is its
  first page, so a book opens at the same spread in each orientation.
- The crop finds the rows and the columns at each edge that are near the
  colour of the corner, in a small copy of the page. It keeps a margin of
  one pixel of the copy. A crop that keeps more than 97% of the page is no
  crop, so a page with no plain border stays as it is.
- The settings of the page layout are the same for all books, because they
  belong to the screen and to the hand of the user, not to one book.
- Reading aloud uses AVSpeechSynthesizer with the first language of the device. The
  chapter goes in sentences, so the reader can show and follow the sentence.
- The search of a novel reads the text of each chapter file on the device.
  A chapter of a web novel that is not downloaded is not in the search, and
  the result says how many chapters it did not read.
- A bookmark keeps the chapter and the place in it. A highlight also keeps
  its words. Both go into the library file and into a backup.

## 2026-10-24: Tracking

- AniList and MyAnimeList need a registered client for each app. Asabunko
  is open source and has no server, so it cannot keep a client secret. The
  user registers a client and pastes its ID. The redirect URI is
  asabunko://anilist or asabunko://myanimelist.
- AniList uses the implicit grant, which gives the token in the fragment of
  the redirect. MyAnimeList uses PKCE with the plain method, the only method
  that it takes. The sign-in runs in ASWebAuthenticationSession.
- The tokens are in the Keychain of the device and are not in a backup. The
  client IDs are settings.
- The number for a tracker is the number of the chapters before the open
  one, or all chapters of a finished book. Only a number that goes up goes
  out, because a tracker counts the chapters read. A failed call tries again
  at the next change of the book.
- A stream of an OPDS server opens at pse:lastRead. The app reads it as the
  number of the last page, from 0. If a server counts from 1, the book opens
  one page after the last page that the user saw, which loses nothing.
- Komga keeps the progress with a PATCH of /api/v1/books/{id}/read-progress,
  with the page from 1. The app finds the book in the path of the stream and
  keeps the base path of the server. The call goes one second after the last
  turn. Kavita saves the progress when it serves a page, so it needs no call.
- The test server acts as AniList, MyAnimeList, and Komga, so the UI tests
  run with no account on a real site.

## 2026-10-24: The platform

- The text of the app is in App/Resources/Localizable.xcstrings. The build
  writes the text of each Swift file, because SWIFT_EMIT_LOC_STRINGS is on.
  scripts/strings.py puts each new key into the catalog after a build, and
  marks the keys that the code does not use now. Japanese is the first
  language, and Simplified Chinese (zh-Hans) is the second. XcodeGen reads the
  languages from the catalog, so a new language needs no change in
  project.yml. A text that the code makes from parts, such as an error, stays
  in English.
- The widget and the app share the App Group
  group.io.github.stivengjekaj.asabunko. The app writes the first four books
  of Continue reading and a small cover of each, at most 300 points high,
  after each save of the library. The widget reloads only when this list
  changes. A widget link is asabunko://open/ID.
- The IPA is not signed, so the build gives the app and the widget an
  ad-hoc signature with their entitlements. A sideload tool reads the App
  Group from it when it signs the app. With no App Group, the widget shows a
  short note and no books.
- The app keeps the pages of a comic and the files of an EPUB, not the file
  that the user imported. So a share makes a new file: a CBZ of the pages, or
  an EPUB from the files of the book with its mimetype first, both with no
  compression. A PDF goes out as it is. A novel from TXT, FB2, HTML, MOBI, or
  AZW3 has no file to share.
- The UI test of Files sends a book through the share sheet into Files, then
  imports it again with the document picker. So the test makes its own file
  in Files.
- A light haptic marks the end of a chapter and a turn past the last page. A
  page turn has no haptic, because it comes many times in each chapter.
- On an iPad, each tab of the app uses the same layout as on a phone. The
  screenshots of LayoutTests on an iPad Pro 13-inch show each tab and the
  reader in landscape. The reader kept a spread at its old place after a
  turn of the device. Now a spread that fits the screen goes back to the
  middle after each new size.

## 2026-10-24: Quality

- Each release runs the full UI suite on its release commit with
  scripts/test-ui.sh before the tag. The CHANGELOG gives the number of tests
  that passed. v2.2.0 went out with only the Paperback UI tests, and this
  step stops that.
- scripts/test-ui.sh starts the test server on its own port and starts it
  again each time that it stops. Another program on the same Mac stopped the
  server during a run, and each test after that failed. The script tells
  when the server started again, so that the result is read with care.
- A UI test sets each setting that it needs, at its start. The simulator
  keeps the settings of an app between tests, and an older test left
  "Private reading", the checks in the background, and the tap zones changed.
  The tests of the reader give the page layout in their launch arguments.
- The accessibility audit of Xcode runs on the four tabs, on Storage,
  Trackers, and the move of books in Settings, and on the readers of a comic
  and of a novel. It finds no fault. Its notes are the dim colour of a button
  that is off, a long title that the bar of a reader shortens, a section
  title of the system, and the search field of the system.
- LargeTextTests reads each tab at the largest text size. A fault is text
  past the edge of the screen. The test found that the empty Library lost its
  margins: the glow of the empty art had a fixed width of 320 points, so the
  card was wider than an iPhone. The glow now can be narrower.
- The tidy-up of v3.0: the count of downloads reads each book one time, not
  once for each chapter, and a menu asks only if a download exists. The
  Storage page measures away from the main thread. A chapter opens with the
  list of chapters in memory. The widget compares its shelf in memory and
  makes its covers with ImageIO. Code that nothing called is gone.

## 2026-12-28: The file picker

- The Library and the restore of a backup use the document picker of UIKit
  with copies, and not fileImporter of SwiftUI. fileImporter opens a file in
  its place. For that, iOS makes a permission for the bundle identifier of the
  app. When the signature has a different application identifier, the
  permission fails. Then "Open" does nothing, and iOS does not call the app.
  A build with such a signature shows this in the Simulator with iOS 27.1.
- The app cannot show an error for that fault, because iOS does not tell the
  app about it. A copy needs no permission, so the fault does not occur.
- The picker makes a copy of each file or folder that a person picks. The app
  removes the copies after the import.

## 2026-12-28: The text that was still in English

- This adds to the text decision of "The platform". A full sentence of the app
  is in the catalog, also when it holds a name or a number. A text that joins
  the words of an error or of a source to other words stays in English, such
  as "The library was not saved:" with its reason. The errors of AsaCore also
  stay in English, because the package has no catalog.
- The widget uses the catalog of the app, so each text has one translation.
- A chapter of a novel and a chapter of an online comic are the same word in
  English, but not in Chinese. So "series.place" and "series.chapter" are the
  keys of the comic, and the English text is in the code.
- The names of the orders and of the source kinds are in the app, not in
  AsaCore, for the same reason as the errors.
- Each new translation has the state needs_review in the catalog, until a
  native speaker reads it. scripts/strings.py counts these texts.
- Reason: the user read the choices of Settings and the Library in English on
  a device in Chinese.

## 2026-12-29: One Chinese word for a chapter

- This replaces the choice of two words for a chapter in "The text that was
  still in English". In Simplified Chinese, a novel and an online comic now
  use the same word, 章. The keys "series.place" and "series.chapter" stay.
- Reason: a list of sources can hold novels and comics, so it showed two
  words for the same thing. A native speaker who uses the app prefers one
  word.

## 2026-12-31: The files that people have

- This replaces the choice of the encoding of a TXT file in "The novels". A
  byte order mark comes first. Then the app tries UTF-16 with no mark, UTF-8,
  and Shift JIS when the text gives kana. Else the system chooses from
  GB18030, Big5, EUC-JP, EUC-KR, and Windows-1251, 1250, and 1252. The app
  finds KOI8-R itself, because the system does not. An HTML, an FB2, or
  another XML file can name its encoding, and that name comes before a guess.
- A wrong byte changes one character. The other text of the file stays.
- An XML file with more than 200 levels does not load. Reason: the app reads
  the levels one in the other, and a very deep file stopped the app.
- A CBZ that the user shares has a ComicInfo.xml with the title, the author,
  the summary, and the direction. Reason: the comic keeps them when the user
  imports the file again.

## 2026-12-31: The pages and the calls of the Aidoku sources

- A page in a ZIP and a page of text now show. The host gets each ZIP one
  time and takes the pages out of it. It draws the text of a page on an image,
  because the comic reader shows images only.
- A page that cannot show keeps its place and shows a fault, so the numbers of
  the other pages stay correct. A chapter in which no page can show is a
  fault. The app does not download a chapter with no pages.
- The pages that the host makes are files in the temporary folder, in one
  folder for each chapter. The four newest chapters of a source stay, and each
  chapter of the last hour. The first source of a run removes the files of the
  last run. Reason: one chapter can use many megabytes, and a reader can show
  a chapter while the downloads get others.
- The settings file of a source keeps the values that the user changed, and
  not the initial values of the package. So an update can give a new initial
  value, such as a new address of the site.
- When the user leaves a call, its network request and its sleep end, and the
  queue takes the next call. The load of a web view does not end early. It has
  a limit of one minute.

## 2026-12-31: The limits and the state of the JavaScript sources

- A script that runs longer than the limit of a call stops, and the source
  can take the next call. JavaScriptCore exports the function
  `JSContextGroupSetExecutionTimeLimit` for this, but its headers do not have
  it. The app looks for the function when it runs. Without the function, the
  user gets the fault and the script goes on.
- This replaces a part of "The review for 2.0.0": a call in JavaScript can now
  stop half way. A call in WebAssembly cannot.
- The secure state of a Paperback extension is in the Keychain, in one entry
  for each extension. The app moves the values of an older version out of the
  file when the Keychain has them. The other state stays in the file.
- A Paperback page with no address keeps its place and shows a fault. The
  chapter does not download, because it is not complete.
- A chapter of an LNReader plugin with no text and no image is a fault. The
  app does not keep it.
- Reason: a source that hangs, or that gives an empty answer, must not stay
  in that state until the user removes the book or starts the app again.

## 2026-12-31: The library, the restore, and the trackers

- The app reads the entry of a tracker before it sends a number. It sends
  only a number that is higher than the number of the site, and it never
  takes the progress down. The status is "completed" only when the user read
  each chapter that the site counts. A title that is completed, or that the
  user reads again, keeps its status. If the app cannot read the entry, it
  sends nothing and tries again at the next change of the book.
- Reason: the user can read in other apps too. A new link of a book sent
  the place of this device, and it took the place of a higher number.
- A new chapter goes to its place in the order of the source. The place of
  the user, the marks, the history, and the updates move with their
  chapters. If the source changed its order, the new chapters go to the end.
- A restore still puts the backup in the place of the library. The question
  before it now names the books that are not in the backup. These books
  leave the device with their files.
- A restored online book has the chapters of the backup. A downloaded
  chapter stays only when it is the same chapter of the same source.

## 2026-12-31: The place in the readers

- This adds to "A turn goes by one spread" of "The reader". The last spread
  keeps its last page, not its first page. All other spreads keep the first
  page.
- Reason: a comic whose last two pages show side by side never ended, because
  the app never kept the last page. The book still opens at the same spread in
  each orientation.
- A highlight also keeps the number of the letters before it in the chapter.
  A highlight of an older version does not have this number, and it shows on
  the first copy of its words, as before.
- Reason: a chapter can hold the same words more than one time.
- The app does not import a file while the library file does not load. It
  shows a message.
- Reason: the app does not save the library in this state, so the book would
  be lost at the next start.

## 2026-12-31: The sources, the search, and the downloads

- A list that comes in pages keeps the pages that loaded when a later page
  fails. "Try again" loads only the page that failed. A change of the tab is
  not an error.
- The app keeps the queue of the downloads in a file. The downloads go on
  after the app starts again. A chapter that the user removes while it
  downloads does not stay on the device.
- The app does not remove the sources of a list that comes with no sources.
- Reason: an empty list is most likely a fault of its server, and a source
  that goes takes its settings with it.
- The search and Discover say when sources did not answer. Discover keeps its
  titles when no source answers a refresh.
- A book that comes from a catalog keeps the ID of its entry. The page of the
  entry then shows "In the library", also after the app starts again. A book
  that an older version downloaded does not have this ID, so its page still
  offers the download.

## 2026-12-31: The sign-ins of the sources, and an open reader

- This adds to "The limits and the state of the JavaScript sources". An Aidoku
  source also keeps its sign-in in the Keychain, in one entry for each source.
  The app moves the values of an older version out of the file when the
  Keychain has them. The entry goes when the user removes the source.
- The settings file of an Aidoku source has only the settings with an initial
  value in the package. Each other value goes into the Keychain.
- Reason: a source can keep a token under a key that only the source knows, so
  a list of the keys of a sign-in is not complete.
- An open reader stays at its chapter when a check for new chapters puts a
  chapter before it. The page does not load again.
- A comic file and a PDF send no number to a tracker, and their menu has no
  "Track". A file that has a link already keeps the row, so that the user can
  remove the link.
- Reason: the place in such a file is a page, and a tracker counts chapters.
  The app sent page 57 as chapter 57.

## 2026-12-31: The vector logo

- `assets/brand/logo-full.svg` is the source of the logo. It is a clean remake
  of the old image in vector shapes, with one line of style for the color of
  each part.
- `assets/brand/render.swift` makes each other image from it: the banners, the
  app icon, the icon of the SideStore source, and the mark of the empty shelf.
  A change of a color is a change of one file.
- The READMEs show the vector files as the banner.
- On a light page the logo has a black word and a transparent background, with
  no card behind it. A thin black line closes the pale edges of the mark,
  because cream does not show on white.
- The app icon keeps the crop of "The icon from the banner". The red and the
  cream now go to the corners of the square, and the image has no alpha
  channel. The old icon had black corners, and a part of them showed next to
  the round corners of iOS.
- The red of the logo is `#F93E52`, and the cream is `#F8EFE7`. They are the
  colors of the pixels of the old image. This replaces `#FF5866` of "The icon
  from the banner". The accent of the app does not change.
- Reason: a program made the old image, so its lines were not clean. The owner
  asked for a professional remake with the same style, and for the new logo in
  the app.

## 2026-12-31: An installed source gets its new version

- A save of the source list gives each installed source the version of its
  list. The app also looks one time a day, when it opens. That look installs no
  other source and removes none, so a source that the user removed stays away.
  A list that does not answer shows no fault then.
- With "Download only on Wi-Fi", the look of each day waits for Wi-Fi.
- The list of the sources shows the installed version, and a button "Update"
  when the list has a different one.
- The app compares the versions, and does not order them. The list decides.
  Reason: a version can be a text with no numbers, and a list can take back a
  version that does not work.
- The app loads the new code before it takes the place of the old one, with a
  copy of the settings and of the sign-in. Only a version that loads takes the
  place of the old one. If it does not load, the old version stays in use.
- The settings, the cookies, and the sign-in of a source stay.
- This replaces, for a new version only, the rule that a save does not download
  the installed sources again.
- Reason: a site changes often, and an old version of its source stops working.
- Moekoma does the same.
