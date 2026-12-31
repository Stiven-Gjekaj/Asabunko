import AsaCore
import SwiftUI

/// Reads a series of an online source, one chapter of pages at a time.
struct SeriesReaderScreen: View {
    let bookID: Book.ID
    @Environment(AppModel.self) private var app
    @State private var novel: Novel?
    @State private var chapter = 0
    /// The number of the chapters that the user opened. An answer for an older one must not show.
    @State private var opened = 0
    @State private var content: PageContent?
    @State private var page = 0
    @State private var fault: String?
    @State private var showChapters = false
    @State private var chapterQuery = ""
    @Environment(\.dismiss) private var dismiss

    private var book: Book? { app.book(bookID) }

    var body: some View {
        ZStack {
            if let fault {
                VStack(spacing: 14) {
                    ContentUnavailableView("The chapter did not load", systemImage: "wifi.exclamationmark", description: Text(fault))
                    Button("Try again") { Task { await load() } }.buttonStyle(PillButtonStyle())
                    Button("Close") { dismiss() }.font(Karla.font(16, .bold))
                }
                .asaScreen()
            } else {
                PageReader(
                    title: book?.title ?? "",
                    content: content,
                    page: $page,
                    mode: Binding(get: { book.map(app.mode(of:)) ?? .rightToLeft }, set: { mode in app.update(bookID) { $0.mode = mode } }),
                    subtitle: novel.flatMap { $0.chapters.indices.contains(chapter) ? $0.chapters[chapter].title : nil }
                )
                .overlay(alignment: .bottom) { chapterButtons }
            }
        }
        .task {
            guard let book else { return }
            novel = app.novel(of: book)
            chapter = min(book.page, max((novel?.chapters.count ?? 1) - 1, 0))
            await load()
        }
        .onChange(of: page) { keepPlace() }
        // A check for new chapters can put one before the open chapter, which then has a new place.
        .onChange(of: book?.pageCount) {
            guard let old = novel, let new = book.flatMap(app.novel(of:)), let place = new.place(of: chapter, from: old) else { return }
            novel = new
            chapter = place
        }
        .sheet(isPresented: $showChapters) { chapterList }
    }

    /// Keeps the page that shows as the place in the chapter. A chapter of one page is at its end.
    private func keepPlace() {
        guard let count = content?.count, count > 0 else { return }
        app.update(bookID) { $0.read(chapter: chapter, position: count > 1 ? Double(page) / Double(count - 1) : 1) }
    }

    /// Shows the pages at the place that the library keeps. To open a chapter is to read it.
    private func show(_ pages: [PageSource]) {
        let last = Double(max(pages.count - 1, 0))
        page = Int(((book?.position ?? 0) * last).rounded())
        content = .images(pages)
        keepPlace()
    }

    /// The pages of the chapter, from the source.
    private func load() async {
        // A chapter that downloaded opens from its files, with no network.
        if let files = app.downloadedPages(bookID, index: chapter) {
            fault = nil
            show(files.map(PageSource.file))
            return
        }
        guard let book, let novel, novel.chapters.indices.contains(chapter),
              let remote = novel.chapters[chapter].remote, let installed = app.installed(for: book), let origin = book.origin
        else {
            fault = String(localized: "The source of this series is not installed.")
            return
        }
        fault = nil
        content = nil
        // A tap on Next before the pages come starts a newer load. The older answer must not show.
        let asked = opened
        let title = novel.chapters[chapter].title ?? ""
        do {
            let source = try await app.load(installed)
            let result = try await source.content(
                of: OnlineChapter(id: remote, title: title), in: OnlineSeries(id: origin.series, title: book.title)
            )
            guard asked == opened else { return }
            guard case let .pages(requests) = result else { throw JSRuntimeError.badAnswer("The chapter has no pages.") }
            show(requests.map(PageSource.remote))
        } catch {
            if asked == opened { fault = error.localizedDescription }
        }
    }

    private func go(to index: Int) {
        guard let novel, novel.chapters.indices.contains(index) else { return }
        chapter = index
        opened += 1
        page = 0
        app.update(bookID) { $0.read(chapter: index, position: 0) }
        Task { await load() }
    }

    /// The buttons for the previous chapter, the list, and the next chapter. They show on the last page.
    @ViewBuilder
    private var chapterButtons: some View {
        if let count = content?.count, page >= count - 1, let novel {
            HStack(spacing: 10) {
                if chapter > 0 {
                    Button("Previous chapter") { go(to: chapter - 1) }.buttonStyle(PillButtonStyle())
                }
                Button { showChapters = true } label: { Image(systemName: "list.bullet") }
                    .buttonStyle(PillButtonStyle())
                    .accessibilityLabel("Chapters")
                if chapter + 1 < novel.chapters.count {
                    Button("Next chapter") { go(to: chapter + 1) }.buttonStyle(PillButtonStyle())
                }
            }
            .padding(.bottom, 96)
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
                List(shownChapters, id: \.offset) { index, item in
                    Button {
                        go(to: index)
                        showChapters = false
                    } label: {
                        HStack {
                            Text(item.title ?? book?.chapterName(index) ?? "").font(Karla.font(16, index == chapter ? .bold : .regular))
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
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showChapters = false } } }
            .asaScreen()
        }
    }
}
