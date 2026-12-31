import AsaCore
import SwiftUI

/// The look, the reader, and the facts about the app.
struct SettingsScreen: View {
    @Environment(AppModel.self) private var app
    @AppStorage(Appearance.key) private var appearance = Appearance.system
    @State private var showFontLicense = false
    @State private var newer: String?
    @State private var exporting: BackupFile?
    @State private var restoring = false
    @State private var pending: Backup?
    @State private var message: String?
    @State private var startingOver = false
    @AppStorage(ReaderSettings.keepAwakeKey) private var keepAwake = true
    @AppStorage(AppModel.privateReadingKey) private var privateReading = false
    @AppStorage(ChapterChecks.enabledKey) private var checks = false
    @AppStorage(ChapterChecks.wifiKey) private var wifiOnly = false

    var body: some View {
        NavigationStack {
            Form {
                if app.libraryLocked {
                    Section {
                        Button("Start a new library", role: .destructive) { startingOver = true }
                    } header: {
                        Text("The library did not load")
                    } footer: {
                        Text("Asabunko does not save while the library file cannot be read, so the file stays as it is. Restore a backup below, or start a new, empty library. A copy of the old file stays next to it.")
                    }
                }
                Section {
                    NavigationLink { SourcesHomeScreen() } label: {
                        LabeledContent {
                            Text("\(app.library.installed.count) installed")
                        } label: {
                            Label("Sources", systemImage: "square.stack.3d.up")
                        }
                    }
                    NavigationLink { MoveBooksScreen() } label: { Label("Move books to another source", systemImage: "arrow.left.arrow.right") }
                    NavigationLink { StorageScreen() } label: { Label("Storage", systemImage: "internaldrive") }
                    NavigationLink { TrackersScreen() } label: { Label("Trackers", systemImage: "chart.line.uptrend.xyaxis") }
                } footer: {
                    Text("Your catalogs and source lists, and the sources that Search and Discover use.")
                }
                Section {
                    Toggle("Check in the background", isOn: Binding(get: { checks }, set: { on in
                        checks = on
                        ChapterChecks.schedule()
                        if on { Task { if !(await ChapterChecks.askForNotifications()) { message = String(localized: "Turn on the notifications of Asabunko in the Settings app to know about new chapters.") } } }
                    }))
                    Toggle("Download only on Wi-Fi", isOn: $wifiOnly)
                } header: {
                    Text("New chapters")
                } footer: {
                    Text("The books of your read list check for new chapters some times each day, when iOS lets the app run. A notification tells you about new chapters. A book with \"Download new chapters\" on downloads them after the check.")
                }
                Section("Look") {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(Appearance.allCases) { Text($0.name).tag($0) }
                    }
                }
                Section {
                    Picker("Reading mode", selection: Binding(get: { app.library.defaultMode }, set: { app.setDefaultMode($0) })) {
                        ForEach(ReadingMode.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                    Toggle("Keep the screen on", isOn: $keepAwake)
                    Toggle("Private reading", isOn: $privateReading)
                } header: {
                    Text("Reader")
                } footer: {
                    Text("A book uses this mode until you choose a mode for it in the reader. A comic with \"YesAndRightToLeft\" in its ComicInfo.xml opens from the right to the left. With \"Keep the screen on\", the screen does not go dark while a book is open. With \"Private reading\", the books that you read do not go into the history or into Continue reading.")
                }
                Section {
                    Button("Save a backup") {
                        do { exporting = BackupFile(data: try app.backup()) } catch { message = error.localizedDescription }
                    }
                    Button("Restore a backup") { restoring = true }
                } header: {
                    Text("Backup")
                } footer: {
                    Text("The backup is one file with your books, your places, your sources, and the chapters of your online books. It does not hold the files of your books or the passwords of your sources. Keep it in Files or in iCloud Drive.")
                }
                Section {
                    if let newer {
                        Link(destination: URL(string: AppInfo.repository + "/releases/latest")!) {
                            Label("Version \(newer) is available", systemImage: "arrow.down.circle")
                        }
                        .font(Karla.font(16, .bold))
                    }
                    Link(destination: URL(string: AppInfo.kofi)!) {
                        Label("Support the project on Ko-fi", systemImage: "cup.and.saucer")
                    }
                    Link(destination: URL(string: AppInfo.repository)!) {
                        Label("Source code on GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    LabeledContent("Version", value: AppInfo.version)
                } header: {
                    Text("About")
                } footer: {
                    Text("Asabunko keeps your books on this device. It has no account and no analytics. The app asks GitHub for the newest version.")
                }
                Section("Licenses") {
                    Text("The code is under the GPL-3.0-or-later licence. Karla, the font of the app, is under the SIL Open Font License, Version 1.1. The archives open with libarchive, under the BSD License.")
                        .foregroundStyle(Palette.textSecondary)
                    Button(showFontLicense ? "Hide the font license" : "Show the font license") {
                        showFontLicense.toggle()
                    }
                    if showFontLicense {
                        Text(Self.fontLicense)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Palette.textSecondary)
                            .textSelection(.enabled)
                    }
                }
            }
            .asaForm()
            .asaScreen()
            .navigationTitle("Settings")
            .task { newer = await UpdateCheck.newerVersion() }
            .fileExporter(
                isPresented: Binding(get: { exporting != nil }, set: { if !$0 { exporting = nil } }),
                document: exporting, contentType: .json,
                // The time is in the name, so a new backup does not take the place of an older one.
                defaultFilename: "Asabunko " + Self.stamp.string(from: .now)
            ) { result in
                exporting = nil
                if case let .failure(error) = result, (error as? CocoaError)?.code != .userCancelled { message = error.localizedDescription }
            }
            .filePicker(isPresented: $restoring, types: [.json]) { urls in
                guard let url = urls.first else {
                    message = String(localized: "iOS did not give the file to Asabunko. Choose it again.")
                    return
                }
                do {
                    pending = try Backup.decode(Data(contentsOf: url))
                } catch Backup.Failure.newer {
                    message = String(localized: "A newer version of Asabunko made this backup. Update the app first.")
                } catch {
                    message = String(localized: "This file is not a backup of Asabunko.")
                }
            }
            .confirmationDialog(
                "Restore the backup?",
                isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                titleVisibility: .visible
            ) {
                Button("Restore", role: .destructive) {
                    guard let backup = pending else { return }
                    pending = nil
                    Task {
                        let result = await app.restore(backup)
                        // An alert that comes while the dialog closes does not show, so it waits for the dialog.
                        try? await Task.sleep(for: .milliseconds(600))
                        var text = String(localized: "The backup is restored.")
                        if !result.skipped.isEmpty {
                            text += "\n\n" + String(localized: "Import these books again, because their files are not on this device:") + "\n" + result.skipped.joined(separator: "\n")
                        }
                        if !result.sources.isEmpty {
                            text += "\n\n" + String(localized: "These sources did not download. Open Settings, Sources, and install them again when you have a network:") + "\n" + result.sources.joined(separator: "\n")
                        }
                        message = text
                    }
                }
            } message: {
                Text(restoreText)
            }
            .confirmationDialog("Start a new library?", isPresented: $startingOver, titleVisibility: .visible) {
                Button("Start a new library", role: .destructive) { app.startNewLibrary() }
            } message: {
                Text("The new library is empty. The copy of the old file stays.")
            }
            .alert("Backup", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") { message = nil }
            } message: {
                Text(message ?? "")
            }
        }
    }

    /// What the restore does, with the books that leave the device.
    private var restoreText: String {
        var text = String(localized: "The backup takes the place of your library and your sources. Your online books come back, and their chapters download again.")
        let removed = pending.map(app.booksRemoved) ?? []
        guard !removed.isEmpty else { return text }
        text += "\n\n" + String(localized: "These books are not in the backup. They and their files leave this device:") + "\n" + removed.prefix(10).joined(separator: "\n")
        if removed.count > 10 { text += "\n" + String(localized: "And \(removed.count - 10) more") }
        return text
    }

    /// The date and the local time of a backup, with 24 hours, such as "2026-10-23 15-04-09".
    static let stamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return formatter
    }()

    /// The text of the SIL Open Font License, from the file next to the font.
    static var fontLicense: String {
        guard let url = Bundle.main.url(forResource: "Karla-OFL", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return "SIL Open Font License, Version 1.1: https://openfontlicense.org" }
        return text
    }
}
