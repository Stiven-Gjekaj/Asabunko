import AsaCore
import SwiftUI

/// The sources of one list, such as the LNReader plugins, with a button to install each one.
struct SourceListScreen: View {
    let link: SourceLink
    @Environment(AppModel.self) private var app
    /// The list has one page. The loader keeps its error and goes on when the screen leaves.
    @State private var list = PageLoader<[SourceInfo], Never> { _, _ in false }
    @State private var filter = ""
    @State private var working: Set<String> = []
    @AppStorage("browse.adult") private var adult = false

    private var shown: [SourceInfo] {
        (list.content ?? []).filter { (adult || !$0.adult) && (filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter) || $0.language.localizedCaseInsensitiveContains(filter)) }
    }

    private var languages: [String] {
        Array(Set(shown.map(\.language))).sorted { $0.localizedCompare($1) == .orderedAscending }
    }

    var body: some View {
        List {
            if list.fault != nil {
                PageFault(pages: list, title: "The list did not load")
            } else if list.content == nil {
                ProgressView().frame(maxWidth: .infinity)
            }
            ForEach(languages, id: \.self) { language in
                Section(language.isEmpty ? String(localized: "Other") : language) {
                    ForEach(shown.filter { $0.language == language }) { info in row(info) }
                }
            }
        }
        .asaForm()
        .asaScreen()
        .navigationTitle(link.name ?? link.kind?.name ?? String(localized: "Sources"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $filter, prompt: "Name or language")
        .task { await load() }
        .refreshable { await load() }
        .onChange(of: BrowserChecks.shared.passes) { Task { await load() } }
    }

    /// The list loads again at each visit, and the old one stays until then.
    private func load() async {
        await list.load(keep: true) { .init(try await app.sources(in: link), next: nil) }
    }

    private func row(_ info: SourceInfo) -> some View {
        HStack(spacing: 12) {
            SourceIcon(url: info.icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(info.name).font(Karla.font(16, .bold))
                Text([info.version.isEmpty ? nil : String(localized: "Version \(info.version)"), info.adult ? "18+" : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(Karla.font(12)).foregroundStyle(Palette.textSecondary)
            }
            Spacer()
            if working.contains(info.id) {
                ProgressView()
            } else if app.isInstalled(info, from: link) {
                Button(link.kind == .suwayomi ? "Hide" : "Remove") {
                    if let installed = app.library.installed.first(where: { $0.list == link.id && $0.info.id == info.id }) { app.uninstall(installed) }
                }
                .font(Karla.font(14, .bold))
                .foregroundStyle(Palette.danger)
                .buttonStyle(.borderless)
            } else {
                Button(link.kind == .suwayomi ? "Show" : "Install") {
                    working.insert(info.id)
                    Task {
                        do { try await app.install(info, from: link) } catch { app.fault = String(localized: "\(info.name) did not install: \(error.localizedDescription)") }
                        working.remove(info.id)
                    }
                }
                .font(Karla.font(14, .bold))
                .buttonStyle(.borderless)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The small icon of a source.
struct SourceIcon: View {
    let url: URL?
    @State private var image: UIImage?

    var body: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Palette.surfaceHigh)
            .frame(width: 36, height: 36)
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .task(id: url) {
                guard let url else { return }
                image = await PageImages.shared.image(.remote(URLRequest(url: url)), maxPixels: 108)
            }
            .accessibilityHidden(true)
    }
}

/// One installed source: its popular and latest lists, and its search.
struct OnlineSourceScreen: View {
    let installed: InstalledSource
    @Environment(AppModel.self) private var app
    @State private var source: OnlineSource?
    @State private var list = Listing.popular
    @State private var pages = PageLoader<[OnlineSeries], Int> { list, more in
        let known = Set(list.map(\.id))
        let new = more.filter { !known.contains($0.id) }
        list += new
        return !new.isEmpty
    }
    @State private var query = ""
    @State private var searching = ""
    @State private var filters: [SourceOption] = []
    /// The values of the filters that the user applied. Empty means the list of the source with no filters.
    @State private var applied: [String: OptionValue] = [:]
    @State private var showFilters = false
    @State private var optionsLoaded = false
    @State private var hasSettings = false
    @State private var settingsForm = false
    /// A change of a setting can change the list of the source, so the list loads again when the settings close.
    @State private var settingsChanged = false
    /// True while the screen shows, and not its settings or a title.
    @State private var shown = false

    enum Listing: CaseIterable {
        case popular, latest

        var name: LocalizedStringKey {
            switch self {
            case .popular: "Popular"
            case .latest: "Latest"
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if searching.isEmpty, applied.isEmpty, source?.canShowLatest == true {
                    Picker("List", selection: $list) {
                        ForEach(Listing.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                if pages.refreshFailed { PageFault(pages: pages) }
                let items = pages.content ?? []
                if pages.content?.isEmpty == true && !pages.loading && pages.fault == nil {
                    ContentUnavailableView("Nothing here", systemImage: "tray", description: Text(searching.isEmpty ? "The source gave no books." : "No results for \"\(searching)\"."))
                }
                if let source {
                    CoverGrid(
                        items: items, title: \.title, subtitle: { _ in nil },
                        cover: { $0.cover.map(source.imageRequest) },
                        destination: { OnlineSeriesScreen(hit: SearchHit(source: installed.id, series: $0)) }
                    )
                }
                PageEnd(pages: pages) { Task { await pages.loadMore { try await answer($0) } } }
            }
            .padding(.horizontal, gutter)
            .padding(.bottom, 32)
        }
        .asaScreen()
        .navigationTitle(installed.info.name)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always))
        .onSubmit(of: .search) { searching = query; Task { await load() } }
        .onChange(of: query) { _, text in if text.isEmpty && !searching.isEmpty { searching = ""; Task { await load() } } }
        .onChange(of: list) { Task { await load() } }
        .refreshable { await load(keep: true) }
        .onChange(of: BrowserChecks.shared.passes) { Task { await pages.tryAgain() } }
        .toolbar {
            if !filters.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showFilters = true } label: {
                        Image(systemName: applied.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    }
                    .accessibilityLabel("Filters")
                    .accessibilityValue(applied.isEmpty ? "Off" : "On")
                }
            }
            if hasSettings, let source {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        if settingsForm {
                            SourceFormScreen(source: source, title: installed.info.name) { settingsChanged = true }
                        } else {
                            SourceSettingsScreen(source: source, name: installed.info.name) { settingsChanged = true }
                        }
                    } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Source settings")
                }
            }
        }
        .sheet(isPresented: $showFilters) {
            FilterSheet(options: filters, applied: applied) { values in
                applied = values
                Task { await load() }
            }
        }
        .onAppear { shown = true; loadAfterSettings() }
        .onDisappear { shown = false }
        // The source can keep a new value only after the settings closed.
        .onChange(of: settingsChanged) { loadAfterSettings() }
        // The task runs at each return to the screen. The list loads again only when it did not load before.
        .task { if pages.content == nil && !pages.loading { await load() } }
    }

    private func loadAfterSettings() {
        guard shown, settingsChanged else { return }
        settingsChanged = false
        Task { await load() }
    }

    /// Loads the first page of the list that the user chose, then the filters and the settings of the source.
    private func load(keep: Bool = false) async {
        await pages.load(keep: keep) { try await answer(1) }
        guard let source, !optionsLoaded else { return }
        optionsLoaded = true
        // A task of its own, because the screen can leave before the answer.
        Task {
            filters = await source.filterOptions()
            settingsForm = await source.hasSettingsForm()
            let options = await source.settingOptions()
            hasSettings = settingsForm || !options.isEmpty
        }
    }

    /// One page of the list that the user chose. The source loads first when it did not load yet.
    private func answer(_ number: Int) async throws -> PageLoader<[OnlineSeries], Int>.Page {
        let source: OnlineSource
        if let ready = self.source { source = ready } else { source = try await app.load(installed) }
        self.source = source
        let result: OnlinePage
        if !applied.isEmpty {
            result = try await source.browse(page: number, query: searching, filters: applied)
        } else if !searching.isEmpty {
            result = try await source.search(searching, page: number)
        } else if list == .latest {
            result = try await source.latest(page: number)
        } else {
            result = try await source.popular(page: number)
        }
        return .init(result.items, next: result.hasMore && !result.items.isEmpty ? number + 1 : nil)
    }
}

/// The error of a list that comes in pages, with a button to try again.
struct PageFault<Content: Sendable, Place: Sendable>: View {
    let pages: PageLoader<Content, Place>
    var title: LocalizedStringKey = "The source did not answer"

    var body: some View {
        ContentUnavailableView(title, systemImage: "wifi.exclamationmark", description: Text(pages.fault?.localizedDescription ?? ""))
        Button("Try again") { Task { await pages.tryAgain() } }
            .buttonStyle(PillButtonStyle())
            .frame(maxWidth: .infinity)
    }
}

/// The end of a list that comes in pages: the progress, the error, or the button for more.
struct PageEnd<Content: Sendable, Place: Sendable>: View {
    let pages: PageLoader<Content, Place>
    var title: LocalizedStringKey = "The source did not answer"
    let more: () -> Void

    var body: some View {
        if pages.loading {
            ProgressView().frame(maxWidth: .infinity).padding()
        } else if pages.fault != nil, !pages.refreshFailed {
            PageFault(pages: pages, title: title)
        } else if pages.next != nil {
            Button("Load more", action: more)
                .buttonStyle(PillButtonStyle())
                .frame(maxWidth: .infinity)
        }
    }
}

/// A series or a novel: its facts, its chapters, and a button to add it to the read list.
/// The title can be in many sources. The page asks each one and shows the source with the most chapters.
/// The user can choose another source in the Source menu.
struct OnlineSeriesScreen: View {
    @Environment(AppModel.self) private var app
    @State private var hits: [SearchHit]
    /// True when the page looks for the same title in the other sources.
    private let findOthers: Bool
    @State private var chosen: SearchHit
    /// True after the user chooses a source. Then a late answer does not change the source.
    @State private var userChose = false
    @State private var answers: [String: OnlineDetails] = [:]
    @State private var faults: [String: String] = [:]
    @State private var comparing = false
    @State private var adding = false
    @State private var reading: Book?
    @State private var newestFirst = false
    @AppStorage("series.byVolume") private var byVolume = false
    /// The range of chapters that the list shows, such as 1-50, when the series has many chapters.
    @State private var range: Int?

    /// One series of one source. The page also looks for the title in the other sources.
    init(hit: SearchHit) {
        _hits = State(initialValue: [hit])
        _chosen = State(initialValue: hit)
        findOthers = true
    }

    /// The same title in some sources, from a search.
    init(hits: [SearchHit]) {
        _hits = State(initialValue: hits)
        _chosen = State(initialValue: hits[0])
        findOthers = false
    }

    private var installed: InstalledSource? { app.library.installed.first { $0.id == chosen.source } }
    private var series: OnlineSeries { chosen.series }
    private var details: OnlineDetails? { answers[chosen.source] }
    private var fault: String? { faults[chosen.source] }
    @State private var source: OnlineSource?

    private var book: Book? { book(of: chosen) }

    /// The book of this title in the library when it reads from another source than the chosen one.
    private var bookOfOtherSource: (book: Book, source: String)? {
        guard book == nil else { return nil }
        for hit in hits where hit != chosen {
            guard let other = app.library.installed.first(where: { $0.id == hit.source }),
                  let found = app.library.book(from: BookOrigin(list: other.list, source: other.info.id, series: hit.series.id))
            else { continue }
            return (found, other.info.name)
        }
        return nil
    }

    var body: some View {
        List {
            Section {
                HStack(alignment: .top, spacing: 16) {
                    RemoteCover(request: (details?.series.cover ?? series.cover).flatMap { url in source?.imageRequest(url) }, title: series.title)
                        .frame(width: 110)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(details?.series.title ?? series.title).font(Karla.font(20, .bold))
                        if let author = details?.author { Text(author).font(Karla.font(15)).foregroundStyle(Palette.textSecondary) }
                        if let status = details?.status { Text(status).font(Karla.font(13)).foregroundStyle(Palette.textSecondary) }
                        sourceMenu
                    }
                }
                .listRowBackground(Color.clear)
                if let details {
                    HStack(spacing: 10) {
                        Button(book?.lastRead == nil ? "Start reading" : "Continue") {
                            Task {
                                if let book { reading = book } else { await open(chapter: 0, details: details) }
                            }
                        }
                        .buttonStyle(PillButtonStyle())
                        .disabled(details.chapters.isEmpty)
                        Button {
                            Task { await toggleList(details) }
                        } label: {
                            Image(systemName: book?.listed == true ? "bookmark.fill" : "bookmark")
                                .font(.system(size: 22)).frame(width: 44, height: 44)
                        }
                        .disabled(adding)
                        .accessibilityLabel(book?.listed == true ? "Remove from the read list" : "Add to the read list")
                        if let book {
                            Menu {
                                Button { app.downloadChapters(book.id) } label: { Label("Download all chapters", systemImage: "arrow.down.circle") }
                                Button { app.downloadChapters(book.id, from: book.page) } label: { Label("Download from this chapter", systemImage: "arrow.down.to.line") }
                                Toggle(isOn: Binding(get: { app.book(book.id)?.autoDownload ?? false }, set: { on in app.update(book.id) { $0.autoDownload = on } })) {
                                    Label("Download new chapters", systemImage: "arrow.down.app")
                                }
                                if app.downloads.failedCount(book.id) > 0 {
                                    Button { app.downloads.retry(book.id, app: app) } label: {
                                        Label("Try the failed downloads again (\(app.downloads.failedCount(book.id)))", systemImage: "arrow.clockwise")
                                    }
                                }
                                Button(role: .destructive) { app.downloads.cancel(book.id); app.removeDownloads(book.id) } label: { Label("Remove downloads", systemImage: "trash") }
                            } label: {
                                Image(systemName: "arrow.down.circle").font(.system(size: 22)).frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("Downloads")
                        }
                    }
                    .buttonStyle(.borderless)
                    .listRowBackground(Color.clear)
                    if let other = bookOfOtherSource, let installed, !details.chapters.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Your book reads from \(other.source).").font(Karla.font(14)).foregroundStyle(Palette.textSecondary)
                            Button("Move my book to \(installed.info.name)") {
                                do {
                                    try app.move(other.book, to: installed, details: details)
                                } catch {
                                    app.fault = String(localized: "The book did not move: \(error.localizedDescription)")
                                }
                            }
                            .font(Karla.font(15, .bold))
                            .buttonStyle(.borderless)
                        }
                        .listRowBackground(Palette.surface)
                    }
                    if let summary = details.summary {
                        Text(summary).font(Karla.font(15)).listRowBackground(Color.clear)
                    }
                    if !details.genres.isEmpty {
                        Text(details.genres.joined(separator: " · ")).font(Karla.font(13)).foregroundStyle(Palette.textSecondary).listRowBackground(Color.clear)
                    }
                }
            }
            if let fault {
                ContentUnavailableView("The source did not answer", systemImage: "wifi.exclamationmark", description: Text(fault))
            } else if let details {
                chapterList(details)
            } else {
                VStack(spacing: 8) {
                    ProgressView()
                    if hits.count > 1 { Text("Comparing \(hits.count) sources").font(Karla.font(13)).foregroundStyle(Palette.textSecondary) }
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
        }
        .asaForm()
        .asaScreen()
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .onChange(of: BrowserChecks.shared.passes) { Task { await load() } }
        .task(id: chosen) { await prepare() }
        .fullScreenCover(item: $reading) { book in
            switch book.format {
            case .novel: NovelReaderScreen(bookID: book.id)
            default: SeriesReaderScreen(bookID: book.id)
            }
        }
    }

    /// The chapters, by volume or in ranges of 50, so that a long series needs little scrolling.
    @ViewBuilder
    private func chapterList(_ details: OnlineDetails) -> some View {
        let titles = details.chapters.map(\.title)
        let volumes = ChapterGroups.volumes(titles)
        let ranges = ChapterGroups.ranges(count: titles.count)
        let shownVolumes = byVolume ? volumes : nil
        Section {
            if volumes != nil {
                Picker("Show", selection: $byVolume) {
                    Text("Chapters").tag(false)
                    Text("Volumes").tag(true)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
            }
            if shownVolumes == nil && ranges.count > 1 {
                rangeChips(ranges, details)
            }
        } header: {
            HStack {
                Text(details.chapters.count == 1 ? "1 chapter" : "\(details.chapters.count) chapters")
                Spacer()
                Button(newestFirst ? "Oldest first" : "Newest first") { newestFirst.toggle() }.font(Karla.font(13, .bold))
            }
        }
        if let shownVolumes {
            ForEach(newestFirst ? shownVolumes.reversed() : shownVolumes) { volume in
                let name = volume.number.map { String(localized: "Volume \($0)") } ?? String(localized: "No volume")
                Section {
                    DisclosureGroup {
                        ForEach(newestFirst ? volume.chapters.reversed() : volume.chapters, id: \.self) { index in
                            chapterRow(index, details)
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(name).font(Karla.font(16, .bold))
                                Text(volume.chapters.count == 1 ? "1 chapter" : "\(volume.chapters.count) chapters")
                                    .font(Karla.font(12)).foregroundStyle(Palette.textSecondary)
                            }
                            Spacer()
                            Button("Read") { Task { await open(chapter: start(of: volume), details: details) } }
                                .font(Karla.font(14, .bold))
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Read \(name)")
                        }
                    }
                    .listRowBackground(Palette.surface)
                }
            }
        } else {
            let shown = ranges.isEmpty ? 0..<0 : ranges[min(range ?? defaultRange(ranges, details), ranges.count - 1)]
            Section {
                ForEach(newestFirst ? Array(shown.reversed()) : Array(shown), id: \.self) { index in
                    chapterRow(index, details).listRowBackground(Palette.surface)
                }
            }
        }
    }

    /// The chips of the ranges, such as 1-50 and 51-100.
    private func rangeChips(_ ranges: [Range<Int>], _ details: OnlineDetails) -> some View {
        let selected = min(range ?? defaultRange(ranges, details), ranges.count - 1)
        let order = newestFirst ? Array(ranges.indices.reversed()) : Array(ranges.indices)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(order, id: \.self) { index in
                    Button(ChapterGroups.name(of: ranges[index])) { range = index }
                        .font(Karla.font(14, .bold))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .foregroundStyle(index == selected ? Palette.onAccent : Palette.textPrimary)
                        .background(index == selected ? Palette.accent : Palette.surfaceHigh, in: Capsule())
                        .buttonStyle(.plain)
                        .accessibilityLabel("Chapters \(ChapterGroups.name(of: ranges[index]))")
                        .accessibilityAddTraits(index == selected ? .isSelected : [])
                }
            }
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
    }

    /// The range of the chapter that the user reads, or the first range.
    private func defaultRange(_ ranges: [Range<Int>], _ details: OnlineDetails) -> Int {
        guard let book, book.lastRead != nil else { return newestFirst ? ranges.count - 1 : 0 }
        guard let current = app.novel(of: book)?.index(of: book.page, in: details.chapters) else { return 0 }
        return ranges.firstIndex { $0.contains(current) } ?? 0
    }

    /// The first chapter of a volume that the user did not read, or its first chapter.
    private func start(of volume: ChapterGroups.Volume) -> Int {
        guard let book, book.lastRead != nil else { return volume.chapters[0] }
        return volume.chapters.first { (position(of: $0, in: book) ?? -1) >= book.page } ?? volume.chapters[0]
    }

    private func chapterRow(_ index: Int, _ details: OnlineDetails) -> some View {
        let chapter = details.chapters[index]
        let current = isCurrent(index)
        return Button { Task { await open(chapter: index, details: details) } } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(chapter.title).font(Karla.font(15, current ? .bold : .regular))
                    if let date = chapter.date { Text(date).font(Karla.font(12)).foregroundStyle(Palette.textSecondary) }
                    if let book, let place = position(of: index, in: book), let fault = app.downloads.fault(book.id, place) {
                        Text(fault).font(Karla.font(12)).foregroundStyle(Palette.danger)
                    }
                }
                Spacer()
                if current { Image(systemName: "bookmark.fill").foregroundStyle(Palette.accent) }
                downloadMark(index)
            }
            .opacity(isRead(index) ? 0.55 : 1)
        }
        .contextMenu {
            Button { Task { await markRead(upTo: index, details: details) } } label: {
                Label("Mark as read up to here", systemImage: "checkmark.circle")
            }
        }
    }

    /// True for a chapter before the place of the user.
    private func isRead(_ index: Int) -> Bool {
        guard let book, book.lastRead != nil, let position = position(of: index, in: book) else { return false }
        return book.finished || position < book.page
    }

    /// Puts the place of the user at the start of the next chapter, so that the chapters up to this one are read.
    private func markRead(upTo index: Int, details: OnlineDetails) async {
        guard let book = await add(details, listed: book?.listed ?? false) else { return }
        guard let position = place(of: index, details, in: book) else { return }
        app.update(book.id) { book in
            if position + 1 < book.pageCount { book.read(chapter: position + 1, position: 0) } else { book.read(chapter: position, position: 1) }
        }
    }

    /// The source of the page, and a list of each source that has the title, with its number of chapters.
    private var sourceMenu: some View {
        Menu {
            ForEach(hits, id: \.self) { hit in
                Button {
                    chosen = hit
                    userChose = true
                } label: {
                    if hit == chosen {
                        Label(line(hit), systemImage: "checkmark")
                    } else {
                        Text(line(hit))
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(installed?.info.name ?? String(localized: "Source")).font(Karla.font(13, .bold))
                if hits.count > 1 {
                    Text("· \(hits.count) sources").font(Karla.font(13))
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .bold))
                }
            }
            .foregroundStyle(Palette.accent)
            .frame(minHeight: 32)
        }
        .disabled(hits.count < 2)
        .accessibilityLabel("Source")
        .accessibilityValue(installed?.info.name ?? "")
    }

    /// "Name · 12 chapters", or why the source has no number.
    private func line(_ hit: SearchHit) -> String {
        let name = app.library.installed.first { $0.id == hit.source }?.info.name ?? String(localized: "Source")
        if let details = answers[hit.source] {
            let count = SourceChoice.distinctChapters(details.chapters)
            return count == 1 ? String(localized: "\(name) · 1 chapter") : String(localized: "\(name) · \(count) chapters")
        }
        if faults[hit.source] != nil { return String(localized: "\(name) · no answer") }
        return String(localized: "\(name) · loading")
    }

    /// The state of the download of a chapter: on the device, downloading, or waiting.
    @ViewBuilder
    private func downloadMark(_ index: Int) -> some View {
        let _ = app.downloads.changes
        if let book, let position = position(of: index, in: book) {
            if app.downloads.isActive(book.id, position) {
                if let progress = app.downloads.progress, progress.total > 0 {
                    ProgressView(value: Double(progress.done), total: Double(progress.total)).frame(width: 36).accessibilityLabel("Downloading")
                } else {
                    ProgressView().accessibilityLabel("Downloading")
                }
            } else if app.downloads.fault(book.id, position) != nil {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.danger).accessibilityLabel("Download failed")
            } else if app.downloads.isWaiting(book.id, position) {
                Image(systemName: "clock").foregroundStyle(Palette.textSecondary).accessibilityLabel("Waiting to download")
            } else if app.isDownloaded(book.id, index: position) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.accent).accessibilityLabel("Downloaded")
            }
        }
    }

    /// The place of a chapter of the source in the book.
    private func position(of index: Int, in book: Book) -> Int? {
        guard let details, details.chapters.indices.contains(index) else { return nil }
        return app.novel(of: book)?.chapters.firstIndex { $0.remote == details.chapters[index].id }
    }

    private func isCurrent(_ index: Int) -> Bool {
        guard let book, book.lastRead != nil else { return false }
        return book.page == position(of: index, in: book)
    }

    /// The source of the chosen hit, for its covers and its chapters.
    private func prepare() async {
        source = nil
        guard let installed else { return }
        source = try? await app.load(installed)
    }

    /// Asks each source for the title at the same time. The source of a book in the library wins,
    /// so that the place of the user stays. Else the source with the most chapters wins.
    private func load() async {
        answers = [:]
        faults = [:]
        if let kept = hits.first(where: { hasBook($0) }), !userChose { chosen = kept }
        comparing = true
        await ask(hits)
        comparing = false
        if !userChose && !hits.contains(where: hasBook), hits.count > 1,
           let best = SourceChoice.best(hits.map { ($0.source, answers[$0.source].map { SourceChoice.distinctChapters($0.chapters) }) }),
           let hit = hits.first(where: { $0.source == best }) {
            chosen = hit
        }
        if findOthers { await addOthers() }
    }

    private func ask(_ asked: [SearchHit]) async {
        await withTaskGroup(of: (String, Result<OnlineDetails, Error>).self) { group in
            for hit in asked {
                guard let installed = app.library.installed.first(where: { $0.id == hit.source }) else {
                    faults[hit.source] = ChapterFault.sourceGone.localizedDescription
                    continue
                }
                group.addTask { (hit.source, await Self.details(of: hit, in: installed, app: app)) }
            }
            for await (id, result) in group {
                // The screen went away. It asks again when it comes back.
                if Task.isCancelled { return }
                switch result {
                case let .success(details):
                    answers[id] = details
                    // The book of the title gets the new chapters of the same answer.
                    if let hit = asked.first(where: { $0.source == id }), let book = book(of: hit) { _ = try? app.merge(details, into: book) }
                case let .failure(error): faults[id] = error.localizedDescription
                }
            }
        }
    }

    private static func details(of hit: SearchHit, in installed: InstalledSource, app: AppModel) async -> Result<OnlineDetails, Error> {
        do {
            return .success(try await app.load(installed).details(of: hit.series))
        } catch {
            return .failure(error)
        }
    }

    /// Searches the other sources of the same kind for the same title, and adds them to the Source menu.
    private func addOthers() async {
        let key = TitleMatch.key(series.title)
        let novels = app.library.installed.first { $0.id == chosen.source }?.info.novels
        let others = app.library.installed.filter { other in other.info.novels == novels && !hits.contains { $0.source == other.id } }
        let found = await app.search(series.title, in: others, limit: 4)
        let extra = found.compactMap { hits in hits.first { TitleMatch.key($0.series.title) == key } }
        guard !extra.isEmpty else { return }
        hits += extra
        await ask(extra)
    }

    private func hasBook(_ hit: SearchHit) -> Bool { book(of: hit) != nil }

    private func book(of hit: SearchHit) -> Book? {
        guard let installed = app.library.installed.first(where: { $0.id == hit.source }) else { return nil }
        return app.library.book(from: BookOrigin(list: installed.list, source: installed.info.id, series: hit.series.id))
    }

    @discardableResult
    private func add(_ details: OnlineDetails, listed: Bool) async -> Book? {
        guard let installed else { return nil }
        adding = true
        defer { adding = false }
        do {
            return try await app.add(details, from: installed, listed: listed)
        } catch {
            app.fault = String(localized: "The series was not added: \(error.localizedDescription)")
            return nil
        }
    }

    /// Puts the title in the read list, or takes it out. A book with no place leaves the library.
    private func toggleList(_ details: OnlineDetails) async {
        if let book, book.listed {
            // A book with no place and no downloads leaves the library. Downloads stay with the book.
            if book.lastRead == nil && !app.hasDownloads(book.id) { app.delete(book) } else { app.update(book.id) { $0.listed = false } }
        } else {
            await add(details, listed: true)
        }
    }

    /// The place of a chapter in the book. A book that does not have the chapter yet gets the chapters of the page first.
    private func place(of index: Int, _ details: OnlineDetails, in book: Book) -> Int? {
        func find() -> Int? { app.novel(of: book)?.chapters.firstIndex { $0.remote == details.chapters[index].id } }
        if let place = find() { return place }
        _ = try? app.merge(details, into: book)
        if let place = find() { return place }
        app.fault = ChapterFault.missing.localizedDescription
        return nil
    }

    /// A chapter opens in the reader. The series goes into the library first, so that the place stays.
    private func open(chapter index: Int, details: OnlineDetails) async {
        guard let book = await add(details, listed: false) else { return }
        guard let position = place(of: index, details, in: book) else { return }
        app.update(book.id) { $0.read(chapter: position, position: 0) }
        reading = app.book(book.id)
    }
}
