import AsaCore
import SwiftUI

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
