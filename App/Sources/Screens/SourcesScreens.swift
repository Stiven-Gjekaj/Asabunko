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
        saved = String(localized: "Saved \(list.count) sources.")
    }
}
