import AsaCore
import SwiftUI

/// Reads a novel one chapter at a time. A tap shows or hides the bars.
struct NovelReaderScreen: View {
    let bookID: Book.ID
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(TextStyle.familyKey) private var family = TextStyle.Family.serif
    @AppStorage(TextStyle.sizeKey) private var size = 19.0
    @AppStorage(TextStyle.lineKey) private var lineHeight = 1.6
    @AppStorage(TextStyle.marginKey) private var margin = 22.0
    @AppStorage(TextStyle.justifyKey) private var justify = false
    @State private var novel: Novel?
    @State private var chapter = 0
    /// The number of the chapters that the user opened. A page or an answer of an older one must not count.
    @State private var opened = 0
    /// The place where the chapter opens, and then the place that the page reports.
    @State private var place = ChapterPlace.part(0)
    @State private var ends = 0
    @State private var bars = true
    @State private var showChapters = false
    @State private var chapterQuery = ""
    @State private var showStyle = false
    /// The file of the chapter that shows. A chapter of an online novel downloads first.
    @State private var file: URL?
    @State private var fault: String?
    /// True when the page of the chapter loaded and is at its place.
    @State private var pageReady = false
    @StateObject private var speaker = Speaker()
    @State private var control = ChapterControl()
    /// True while the speech goes on into the next chapter.
    @State private var speakNext = false
    @State private var showSearch = false
    @State private var showMarks = false
    @State private var searchWords = ""
    @State private var results: [NovelSearch.Match] = []
    /// The texts of the chapters, which stay in the memory while the search shows.
    @State private var novelSearch: NovelSearch?
    @State private var missing = 0

    private var book: Book? { app.book(bookID) }
    private var position: Double { place.part ?? 0 }
    private var folder: URL? { book.map(app.folder(of:)) }
    private var style: TextStyle { TextStyle(family: family, size: size, lineHeight: lineHeight, margin: margin, justify: justify) }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            if let fault {
                VStack(spacing: 14) {
                    ContentUnavailableView("The chapter did not load", systemImage: "wifi.exclamationmark", description: Text(fault))
                    Button("Try again") { Task { await loadChapter() } }.buttonStyle(PillButtonStyle())
                }
            } else if let novel, novel.chapters.isEmpty {
                ContentUnavailableView("No chapters yet", systemImage: "book.closed",
                                       description: Text("The source gave no chapters for this book. Check for new chapters in the library later."))
            } else if let novel, let folder, let file, novel.chapters.indices.contains(chapter) {
                ChapterView(
                    file: file,
                    folder: folder,
                    css: style.css(dark: colorScheme == .dark),
                    place: place,
                    onPosition: { [shown = opened] value in
                        // The page of the last chapter can report its place after the reader left it.
                        guard shown == opened else { return }
                        // The end of a chapter gives a light tap of the device, one time.
                        if value >= 0.995, position < 0.995 { ends += 1 }
                        place = .part(value)
                        app.update(bookID) { $0.read(chapter: chapter, position: value) }
                        if value >= 0.995, !bars { withAnimation { bars = true } }
                    },
                    onTap: { withAnimation(.easeOut(duration: 0.2)) { bars.toggle() } },
                    onLink: { url in open(url, in: novel, folder: folder) },
                    control: control,
                    onReady: { [shown = opened] in Task { await ready(shown) } }
                )
                .ignoresSafeArea()
                .sensoryFeedback(.impact(weight: .light), trigger: ends)
                .id(opened)
            } else {
                ProgressView()
            }
            if bars { chrome.transition(.opacity) }
        }
        .statusBarHidden(!bars)
        .readerAwake()
        .persistentSystemOverlays(bars ? .automatic : .hidden)
        .asaScreen()
        .task {
            guard let book else { return }
            novel = app.novel(of: book)
            chapter = min(book.page, max((novel?.chapters.count ?? 1) - 1, 0))
            place = .part(book.position)
            // To open a book is to read it, as in the reader of comics.
            if novel?.chapters.isEmpty == false { app.update(bookID) { $0.read(chapter: chapter, position: position) } }
            await loadChapter()
        }
        .onChange(of: book?.pageCount) { followChapter() }
        .onAppear {
            speaker.onSentence = { index in Task { await control.markSentence(index) } }
            speaker.onEnd = {
                guard let novel, chapter + 1 < novel.chapters.count else { return }
                speakNext = true
                go(to: chapter + 1)
            }
            control.onHighlight = { place in
                app.changeLibrary {
                    $0.marks.append(BookMark(book: bookID, chapter: chapter, position: place.part ?? 0, text: place.words ?? "", kind: .highlight, start: place.start))
                }
                Task { await showSavedMarks() }
            }
        }
        .onDisappear { speaker.stop() }
        .sheet(isPresented: $showSearch) { searchSheet }
        .sheet(isPresented: $showMarks) { marksSheet }
        .sheet(isPresented: $showChapters) { chapterList }
        .sheet(isPresented: $showStyle) { styleSheet.presentationDetents([.medium]) }
    }

    /// A check for new chapters can put one before the open chapter, which then has a new place. The page stays.
    private func followChapter() {
        guard let old = novel, let new = book.flatMap(app.novel(of:)), let place = new.place(of: chapter, from: old) else { return }
        novel = new
        chapter = place
        novelSearch = nil
        if showSearch { Task { await search() } }
    }

    /// Finds the file of the chapter, and downloads it when the novel comes from a source.
    /// It also downloads the next chapter, so that it opens with no wait.
    private func loadChapter() async {
        guard let book, let novel, novel.chapters.indices.contains(chapter) else { return }
        fault = nil
        file = nil
        pageReady = false
        let asked = opened
        do {
            let url = try await app.chapterFile(of: book, index: chapter)
            guard asked == opened else { return }
            file = url
            if let count = self.novel?.chapters.count, chapter + 1 < count { _ = try? await app.chapterFile(of: book, index: chapter + 1) }
        } catch {
            if asked == opened { fault = error.localizedDescription }
        }
    }

    /// The chapter shows at its place. Its marks show, and the speech goes on.
    private func ready(_ shown: Int) async {
        guard shown == opened else { return }
        pageReady = true
        await showSavedMarks()
        if speakNext {
            speakNext = false
            await startSpeech()
        }
    }

    private func showSavedMarks() async {
        let marks = app.library.marks(of: bookID).filter { $0.chapter == chapter && $0.kind == .highlight }
        await control.showMarks(marks.map { .words($0.text, start: $0.start) })
    }

    /// Before the page is ready, it has no sentences. Then the speech starts when the page is ready.
    private func startSpeech() async {
        guard pageReady else { speakNext = true; return }
        let asked = opened
        let sentences = await control.sentences()
        guard asked == opened else { return }
        speaker.start(sentences, language: Locale.preferredLanguages.first)
    }

    private func toggleSpeech() {
        if speaker.speaking {
            speaker.stop()
            Task { await control.clearSentence() }
        } else {
            Task { await startSpeech() }
        }
    }

    private func addBookmark() {
        Task {
            let words = await control.visibleText()
            app.changeLibrary { $0.marks.append(BookMark(book: bookID, chapter: chapter, position: position, text: words.isEmpty ? title(of: chapter) : words, kind: .bookmark)) }
        }
    }

    /// The one way to a place of the book. In the chapter that shows, the page moves and reports its new place,
    /// so that the saved place is always the place that shows. Another chapter opens at the place.
    private func go(to index: Int, at place: ChapterPlace = .part(0)) {
        guard let novel, novel.chapters.indices.contains(index) else { return }
        if index == chapter, pageReady {
            Task { await control.go(place) }
            return
        }
        // The speech goes on in the chapter that shows.
        if speaker.speaking {
            speaker.stop()
            speakNext = true
        }
        self.place = place
        chapter = index
        opened += 1
        app.update(bookID) { $0.read(chapter: index, position: position) }
        Task { await loadChapter() }
    }

    private func open(_ url: URL, in novel: Novel, folder: URL) {
        let path = url.standardizedFileURL.path
        // Two chapters can have the same file. Then a link stays in the open one.
        let places = novel.chapters.indices.filter { folder.appendingPathComponent(novel.chapters[$0].path).standardizedFileURL.path == path }
        guard let index = places.contains(chapter) ? chapter : places.first else { return }
        go(to: index, at: url.fragment(percentEncoded: false).map { .element($0) } ?? .part(0))
    }

    private func title(of index: Int) -> String {
        guard let novel, novel.chapters.indices.contains(index) else { return "" }
        return novel.chapters[index].title ?? book?.chapterName(index) ?? ""
    }

    private var chrome: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.down").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Close")
                VStack(alignment: .leading, spacing: 1) {
                    Text(book?.title ?? "").font(Karla.font(15, .bold)).lineLimit(1)
                    if novel != nil {
                        Text(title(of: chapter)).font(Karla.font(12)).foregroundStyle(Palette.textSecondary).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button { toggleSpeech() } label: {
                    Image(systemName: speaker.speaking ? "stop.circle" : "speaker.wave.2").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44)
                }
                .accessibilityLabel(speaker.speaking ? "Stop reading aloud" : "Read aloud")
                .accessibilityValue(speaker.speaking ? "Sentence \(speaker.index + 1) of \(speaker.count)" : "")
                Button { showSearch = true } label: {
                    Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Search the book")
                Button { showMarks = true } label: {
                    Image(systemName: "bookmark").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Marks")
                Button { showChapters = true } label: {
                    Image(systemName: "list.bullet").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Chapters")
                Button { showStyle = true } label: {
                    Image(systemName: "textformat.size").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Text settings")
            }
            .padding(.horizontal, 8)
            .background(.ultraThinMaterial)

            Spacer()

            HStack(spacing: 12) {
                Button { go(to: chapter - 1) } label: {
                    Label("Previous", systemImage: "chevron.left").labelStyle(.iconOnly).frame(width: 44, height: 44)
                }
                .disabled(chapter == 0)
                .accessibilityLabel("Previous chapter")
                VStack(spacing: 6) {
                    ProgressLine(value: book?.progress ?? 0)
                    Text("Chapter \(chapter + 1) of \(novel?.chapters.count ?? 0)")
                        .font(Karla.font(13, .medium))
                        .foregroundStyle(Palette.textSecondary)
                        .monospacedDigit()
                }
                Button { go(to: chapter + 1) } label: {
                    Label("Next", systemImage: "chevron.right").labelStyle(.iconOnly).frame(width: 44, height: 44)
                }
                .disabled(chapter + 1 >= (novel?.chapters.count ?? 0))
                .accessibilityLabel("Next chapter")
            }
            .font(.system(size: 17, weight: .semibold))
            .padding(.horizontal, gutter)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial)
        }
    }

    /// The chapters of the list, or the chapters whose title or number has the text of the search.
    private var shownChapters: [(offset: Int, element: Novel.Chapter)] {
        let all = Array((novel?.chapters ?? []).enumerated())
        let query = chapterQuery.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return all }
        return all.filter { index, item in
            String(index + 1) == query || (item.title ?? "").localizedCaseInsensitiveContains(query)
        }
    }

    private var chapterList: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List(shownChapters, id: \.offset) { index, _ in
                    Button {
                        go(to: index)
                        showChapters = false
                    } label: {
                        HStack {
                            Text(title(of: index)).font(Karla.font(16, index == chapter ? .bold : .regular))
                            Spacer()
                            if index == chapter { Image(systemName: "bookmark.fill").foregroundStyle(Palette.accent) }
                        }
                    }
                    .listRowBackground(Palette.surface)
                    .id(index)
                }
                .asaForm()
                .onAppear { proxy.scrollTo(chapter, anchor: .center) }
            }
            .navigationTitle("Chapters")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $chapterQuery, placement: .navigationBarDrawer(displayMode: .always), prompt: "Title or number")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { showChapters = false } }
            }
            .asaScreen()
        }
    }

    /// Searches the chapters that are on the device. It waits a short time, because each new letter cancels it.
    private func search() async {
        guard let novel, let folder else { return }
        let words = searchWords.trimmingCharacters(in: .whitespaces)
        guard words.count >= 2 else { results = []; return }
        try? await Task.sleep(for: .milliseconds(300))
        let search = novelSearch ?? NovelSearch(folder: folder, chapters: novel.chapters)
        novelSearch = search
        guard let found = try? await search.find(words), !Task.isCancelled, novelSearch === search else { return }
        results = found.matches
        missing = found.missing
    }

    private var searchSheet: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(results) { result in
                        Button {
                            showSearch = false
                            go(to: result.chapter, at: .words(result.words, start: result.start))
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(title(of: result.chapter)).font(Karla.font(15, .bold)).foregroundStyle(Palette.textPrimary)
                                Text(result.snippet).font(Karla.font(13)).foregroundStyle(Palette.textSecondary).lineLimit(2)
                            }
                        }
                    }
                } footer: {
                    if missing > 0 { Text("\(missing) chapters are not on the device, so the search does not read them.") }
                }
            }
            .asaForm()
            .searchable(text: $searchWords, placement: .navigationBarDrawer(displayMode: .always), prompt: "Words in the book")
            .task(id: searchWords) { await search() }
            .onDisappear { novelSearch = nil }
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showSearch = false } } }
            .asaScreen()
        }
    }

    private var marksSheet: some View {
        NavigationStack {
            List {
                Section {
                    Button { addBookmark() } label: { Label("Add a bookmark here", systemImage: "bookmark.fill") }
                } footer: {
                    Text("Select words in the chapter and choose Highlight to keep them.")
                }
                Section("In this book") {
                    ForEach(app.library.marks(of: bookID)) { mark in
                        Button {
                            showMarks = false
                            go(to: mark.chapter, at: mark.kind == .highlight ? .words(mark.text, start: mark.start, part: mark.position) : .part(mark.position))
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: mark.kind == .highlight ? "highlighter" : "bookmark.fill").foregroundStyle(Palette.accent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(mark.text).font(Karla.font(15)).foregroundStyle(Palette.textPrimary).lineLimit(3)
                                    Text(title(of: mark.chapter)).font(Karla.font(12)).foregroundStyle(Palette.textSecondary)
                                }
                            }
                        }
                        .accessibilityLabel(mark.kind == .highlight ? "Highlight: \(mark.text)" : "Bookmark: \(mark.text)")
                    }
                    .onDelete { offsets in
                        let ids = Set(offsets.map { app.library.marks(of: bookID)[$0].id })
                        app.changeLibrary { $0.marks.removeAll { ids.contains($0.id) } }
                        Task { await showSavedMarks() }
                    }
                }
            }
            .asaForm()
            .navigationTitle("Marks")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showMarks = false } } }
            .asaScreen()
        }
    }

    private var styleSheet: some View {
        NavigationStack {
            Form {
                Picker("Font", selection: $family) {
                    ForEach(TextStyle.Family.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledContent("Size") {
                    Stepper("\(Int(size))", value: $size, in: 12...34, step: 1)
                        .fixedSize()
                }
                LabeledContent("Line spacing") {
                    Stepper(String(format: "%.1f", lineHeight), value: $lineHeight, in: 1.2...2.2, step: 0.1)
                        .fixedSize()
                }
                LabeledContent("Margins") {
                    Stepper("\(Int(margin))", value: $margin, in: 8...56, step: 4)
                        .fixedSize()
                }
                Toggle("Justify the text", isOn: $justify)
            }
            .asaForm()
            .navigationTitle("Text")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { showStyle = false } }
            }
            .asaScreen()
        }
    }
}
