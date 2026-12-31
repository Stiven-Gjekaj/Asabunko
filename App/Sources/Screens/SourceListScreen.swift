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
