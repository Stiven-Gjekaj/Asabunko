import AsaCore
import SwiftUI

/// The sources of the user, in Settings: the source list, the installed sources, and the lists by kind.
struct SourcesHomeScreen: View {
    @Environment(AppModel.self) private var app
    @AppStorage("browse.adult") private var adult = false

    var body: some View {
        List {
            Section {
                NavigationLink { SourcesScreen() } label: {
                    Label(app.library.sources.isEmpty ? "Add sources" : "Edit the source list", systemImage: "plus.circle")
                        .foregroundStyle(Palette.accent)
                }
                if let setup = app.sourceSetup {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Installing \(setup.done) of \(setup.total) sources").font(Karla.font(15))
                    }
                    .accessibilityElement(children: .combine)
                }
            } footer: {
                Text("Paste the URLs of your catalogs and source lists. Asabunko installs the English sources of each list, and the sources for all languages. Search and Discover use all installed sources.")
            }
            if !app.library.installed.isEmpty {
                Section {
                    ForEach(app.library.installed) { installed in
                        NavigationLink { OnlineSourceScreen(installed: installed) } label: {
                            HStack(spacing: 12) {
                                SourceIcon(url: installed.info.icon)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(installed.info.name).font(Karla.font(16, .bold))
                                    Text(installed.info.language + " · " + (installed.info.novels ? String(localized: "Novels") : String(localized: "Comics")))
                                        .font(Karla.font(12)).foregroundStyle(Palette.textSecondary)
                                }
                            }
                        }
                        .swipeActions {
                            Button("Remove", role: .destructive) { app.uninstall(installed) }
                        }
                    }
                } header: {
                    Text("Installed (\(app.library.installed.count))")
                } footer: {
                    Text("Swipe a source to remove it. Open a list below to add a source in another language.")
                }
            }
            ForEach(groups, id: \.title) { group in
                Section(group.title) {
                    ForEach(group.links) { link in
                        NavigationLink { destination(link) } label: { SourceRow(link: link) }
                    }
                }
            }
            Section {
                Toggle("Show sources for adults", isOn: $adult)
            } footer: {
                Text("A list marks some sources for adults. Asabunko does not install them and hides them until you turn this on.")
            }
        }
        .asaForm()
        .asaScreen()
        .navigationTitle("Sources")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var groups: [(title: String, links: [SourceLink])] {
        let kinds: [SourceKind?] = SourceKind.allCases + [nil]
        return kinds.compactMap { kind in
            let links = app.library.sources.filter { $0.kind == kind }
            return links.isEmpty ? nil : (kind?.name ?? String(localized: "Unknown kind"), links)
        }
    }

    @ViewBuilder
    private func destination(_ link: SourceLink) -> some View {
        switch link.kind {
        case .opds: OPDSFeedScreen(source: link, url: link.url, title: link.name ?? link.url.host ?? String(localized: "Catalog"))
        case .lnreader, .suwayomi, .aidoku, .paperback: SourceListScreen(link: link)
        case nil: DetectScreen(link: link)
        }
    }
}

/// One source, with its name and only the host of its URL.
struct SourceRow: View {
    let link: SourceLink

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(link.name ?? link.url.host ?? String(localized: "Source")).font(Karla.font(16, .bold))
                Text(link.username.map { String(localized: "\($0) at \(link.shortAddress)") } ?? link.shortAddress)
                    .font(Karla.font(13)).foregroundStyle(Palette.textSecondary).lineLimit(1)
            }
        } icon: {
            Image(systemName: link.kind?.symbol ?? "questionmark.circle").foregroundStyle(Palette.accent)
        }
    }
}

extension SourceKind {
    var name: String {
        switch self {
        case .opds: String(localized: "OPDS catalog")
        case .lnreader: String(localized: "LNReader plugins")
        case .aidoku: String(localized: "Aidoku sources")
        case .paperback: String(localized: "Paperback extensions")
        case .suwayomi: String(localized: "Suwayomi server")
        }
    }

    var symbol: String {
        switch self {
        case .opds: "server.rack"
        case .lnreader: "text.book.closed"
        case .aidoku: "square.stack.3d.up"
        case .paperback: "books.vertical.circle"
        case .suwayomi: "desktopcomputer"
        }
    }
}

/// Reads a source with no known kind and finds its kind from what it gives.
private struct DetectScreen: View {
    let link: SourceLink
    @Environment(AppModel.self) private var app
    @State private var fault: String?

    var body: some View {
        Group {
            if let fault {
                ContentUnavailableView("Unknown source", systemImage: "questionmark.circle", description: Text(fault))
            } else {
                ProgressView()
            }
        }
        .asaScreen()
        .task {
            do {
                if let kind = try await app.detect(link) {
                    app.learn(link.id, kind: kind, name: nil)
                } else if !Task.isCancelled {
                    fault = String(localized: "The URL does not give an OPDS catalog or a source list that Asabunko knows.")
                }
            } catch {
                // The task stops when the screen leaves, and it runs again when the screen comes back.
                if !Task.isCancelled { fault = error.localizedDescription }
            }
        }
    }
}

/// The source list as text, one URL on each line, as in ZettaStream. Save replaces the full list.
struct SourcesScreen: View {
    @Environment(AppModel.self) private var app
    @State private var draft = ""
    @State private var loaded = false
    @State private var saved: String?
    @FocusState private var editing: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Paste one URL on each line. Asabunko finds the kind of each source.")
                    .font(Karla.font(15)).foregroundStyle(Palette.textSecondary)
                kinds
                TextEditor(text: $draft)
                    .focused($editing)
                    .font(.system(size: 12, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(8)
                    // A long list scrolls inside the editor, so Save and Paste stay near it.
                    .frame(height: 220)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: corner, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).stroke(editing ? Palette.accent : Palette.outline))
                    .accessibilityLabel("Source list")
                Text("Save installs the sources of each new list. The new list replaces the old list. To remove a list and its sources, remove its line. For a server with an account, write https://user:password@host/... The password goes to the Keychain, and the list shows only the user name.")
                    .font(Karla.font(13)).foregroundStyle(Palette.textSecondary)
                HStack(spacing: 10) {
                    Button("Save", action: save).buttonStyle(PillButtonStyle())
                    // The system paste button reads the clipboard with no prompt. A plain
                    // button that reads UIPasteboard gets no text until the user permits it.
                    PasteButton(payloadType: String.self) { texts in
                        Task { @MainActor in draft = texts.joined(separator: "\n") }
                    }
                    .labelStyle(.titleOnly)
                    .tint(Palette.surfaceHigh)
                    .foregroundStyle(Palette.textPrimary)
                }
                if let saved {
                    Text(saved).font(Karla.font(14)).foregroundStyle(Palette.accent)
                }
                Text("Current list (\(app.library.sources.count))").font(Karla.font(18, .bold)).padding(.top, 8)
                ForEach(app.library.sources) { link in
                    SourceRow(link: link).frame(maxWidth: .infinity, alignment: .leading).card()
                }
            }
            .padding(gutter)
        }
        .scrollDismissesKeyboard(.interactively)
        .asaScreen()
        .navigationTitle("Sources")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { editing = false }
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            draft = SourceList.format(app.library.sources)
        }
    }

    private var kinds: some View {
        let rows: [(name: LocalizedStringKey, example: String)] = [
            ("An OPDS catalog: Komga, Kavita, Calibre-web", "https://.../opds/v1.2/catalog"),
            ("LNReader plugins, for web novels", "https://.../plugins.min.json"),
            ("Aidoku sources", "https://.../index.min.json"),
            ("Paperback 0.9 extensions", "https://.../versioning.json"),
            ("A Suwayomi server, for Mihon extensions", "http://...:4567"),
        ]
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(rows, id: \.example) { row in
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.name).font(Karla.font(14, .bold))
                    Text(row.example).font(.system(size: 12, design: .monospaced)).foregroundStyle(Palette.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
        .background(Palette.surfaceHigh, in: RoundedRectangle(cornerRadius: corner, style: .continuous))
    }

    private func save() {
        editing = false
        let list = app.saveSources(draft)
        draft = SourceList.format(list)
        saved = list.count == 1 ? String(localized: "Saved 1 source.") : String(localized: "Saved \(list.count) sources.")
    }
}

/// One page of an OPDS catalog.
struct OPDSFeedScreen: View {
    let source: SourceLink
    @Environment(AppModel.self) private var app
    let url: URL
    let title: String
    @State private var catalog = OPDSFeedScreen.pages()
    @State private var query = ""
    @State private var results = OPDSFeedScreen.pages()
    /// True from the search until the user clears the field.
    @State private var searched = false

    private typealias Pages = PageLoader<OPDSFeed, URL>

    private var feed: OPDSFeed? { catalog.content }
    /// The pages on the screen: the results of a search, or the catalog.
    private var shown: Pages { searched ? results : catalog }

    private static func pages() -> Pages {
        Pages { feed, more in
            feed.publications += more.publications
            feed.navigation += more.navigation
            return true
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if shown.refreshFailed { PageFault(pages: shown, title: "The catalog did not open") }
                if let feed = shown.content { content(feed) }
                PageEnd(pages: shown, title: shown.content == nil ? "The catalog did not open" : "The source did not answer") {
                    Task { await shown.loadMore { try await fetch($0) } }
                }
                .padding(.top, shown.content == nil ? 60 : 0)
            }
            .padding(.top, 8)
            .padding(.horizontal, gutter)
            .padding(.bottom, 32)
        }
        .asaScreen()
        .navigationTitle(searched ? String(localized: "Results") : feed?.title ?? title)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(SearchModifier(enabled: feed?.search != nil, query: $query, onSubmit: { Task { await search() } }, onClear: { searched = false; results.clear() }))
        // The task runs at each return to the screen, and the pages that loaded stay.
        .task { if feed == nil && !catalog.loading { await load() } }
        .refreshable { if searched { await search() } else { await load() } }
        .onChange(of: BrowserChecks.shared.passes) { Task { await shown.tryAgain() } }
    }

    @ViewBuilder
    private func content(_ feed: OPDSFeed) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            if !feed.navigation.isEmpty { links(feed.navigation) }
            ForEach(Array(feed.groups.enumerated()), id: \.offset) { _, group in
                VStack(alignment: .leading, spacing: 12) {
                    if !group.title.isEmpty { Text(group.title).font(Karla.font(19, .bold)) }
                    if !group.navigation.isEmpty { links(group.navigation) }
                    if !group.publications.isEmpty { grid(group.publications) }
                }
            }
            if !feed.publications.isEmpty { grid(feed.publications) }
            if feed.navigation.isEmpty && feed.publications.isEmpty && feed.groups.isEmpty {
                ContentUnavailableView("Nothing here", systemImage: "tray", description: Text("This page of the catalog is empty."))
            }
        }
    }

    private func links(_ links: [OPDSLink]) -> some View {
        VStack(spacing: 0) {
            ForEach(links, id: \.self) { link in
                NavigationLink {
                    OPDSFeedScreen(source: source, url: link.url, title: link.title)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(link.title).font(Karla.font(16, .medium))
                            if let summary = link.summary {
                                Text(summary).font(Karla.font(13)).foregroundStyle(Palette.textSecondary).lineLimit(1)
                            }
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                    }
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if link != links.last { Divider().overlay(Palette.outline) }
            }
        }
        .padding(.horizontal, 16)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).stroke(Palette.outline, lineWidth: 0.5))
    }

    private func grid(_ publications: [OPDSPublication]) -> some View {
        CoverGrid(
            items: publications,
            title: \.title,
            subtitle: \.author,
            cover: { $0.image.map { AppModel.request($0, source: source) } },
            destination: { PublicationScreen(source: source, publication: $0) }
        )
    }

    private func fetch(_ url: URL) async throws -> Pages.Page {
        let feed = try OPDS.parse(try await Network.data(for: AppModel.request(url, source: source)), base: url)
        return .init(feed, next: feed.next)
    }

    private func load() async {
        await catalog.load(keep: true) {
            let page = try await fetch(url)
            if url == source.url { app.learn(source.id, kind: .opds, name: page.content.title) }
            return page
        }
    }

    private func search() async {
        guard let search = feed?.search, !query.isEmpty else { return }
        let words = query
        searched = true
        await results.load {
            let template: String? = switch search {
            case let .template(text): text
            case let .description(url): OPDS.openSearchTemplate(try await Network.data(for: AppModel.request(url, source: source)))
            }
            guard let template, let url = OPDS.searchURL(template: template, query: words) else { throw OPDSError.notAFeed }
            return try await fetch(url)
        }
    }
}

extension OPDSError: @retroactive LocalizedError {
    public var errorDescription: String? { String(localized: "The address does not give an OPDS feed. Check the URL of the catalog.") }
}

/// The search field, only when the page can search.
private struct SearchModifier: ViewModifier {
    let enabled: Bool
    @Binding var query: String
    let onSubmit: () -> Void
    let onClear: () -> Void

    func body(content: Content) -> some View {
        if enabled {
            content
                .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always))
                .onSubmit(of: .search, onSubmit)
                .onChange(of: query) { _, text in if text.isEmpty { onClear() } }
        } else {
            content
        }
    }
}

/// One book of a catalog, with a button to read it now and a button to download it.
struct PublicationScreen: View {
    let source: SourceLink
    let publication: OPDSPublication
    @Environment(AppModel.self) private var app
    @State private var reading = false
    @State private var page = 0
    @State private var mode = ReadingMode.rightToLeft

    private var entry: BookOrigin { BookOrigin(list: source.id, source: "", series: publication.id) }
    private var downloading: Bool { app.downloadingPublications.contains(entry) }
    private var downloaded: Bool { app.library.hasBook(of: entry) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 16) {
                    RemoteCover(request: publication.image.map { AppModel.request($0, source: source) }, title: publication.title)
                        .frame(width: 120)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(publication.title).font(Karla.font(20, .bold))
                        if let author = publication.author {
                            Text(author).font(Karla.font(15)).foregroundStyle(Palette.textSecondary)
                        }
                        if let stream = publication.stream, stream.count > 0 {
                            Text("\(stream.count) pages").font(Karla.font(13)).foregroundStyle(Palette.textSecondary)
                        }
                    }
                }
                HStack(spacing: 12) {
                    if publication.stream != nil {
                        Button("Read now") { reading = true }.buttonStyle(PillButtonStyle())
                    }
                    if let download = publication.download {
                        Button(downloaded ? "In the library" : downloading ? "Downloading" : "Download") {
                            Task {
                                await app.download(entry, AppModel.request(download.url, source: source), title: publication.title, fileExtension: download.fileExtension)
                            }
                        }
                        .buttonStyle(PillButtonStyle())
                        .disabled(downloading || downloaded)
                    }
                }
                if publication.stream == nil && publication.download == nil {
                    Text("Asabunko cannot read the files of this book.").font(Karla.font(14)).foregroundStyle(Palette.textSecondary)
                }
                if let summary = publication.summary {
                    Text(summary).font(Karla.font(15)).foregroundStyle(Palette.textPrimary.opacity(0.9))
                }
            }
            .padding(gutter)
        }
        .asaScreen()
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            mode = app.library.defaultMode
            // The stream opens at the last page that the server keeps for the user.
            if let stream = publication.stream { page = stream.startPage }
        }
        .fullScreenCover(isPresented: $reading) {
            PageReader(title: publication.title, content: streamContent, page: $page, mode: $mode)
        }
        // A short time after the last turn, a Komga server gets the page. Kavita keeps it by itself.
        .task(id: page) {
            guard reading, let base = publication.stream?.komgaProgress(page: page), let url = base.url else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            var request = AppModel.request(url, source: source)
            request.httpMethod = base.httpMethod
            request.httpBody = base.httpBody
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            _ = try? await Network.data(for: request)
        }
    }

    private var streamContent: PageContent? {
        guard let stream = publication.stream else { return nil }
        return .images((0..<stream.count).compactMap { stream.url(page: $0) }.map { .remote(AppModel.request($0, source: source)) })
    }
}
