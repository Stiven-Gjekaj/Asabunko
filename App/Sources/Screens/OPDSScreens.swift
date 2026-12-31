import AsaCore
import SwiftUI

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
