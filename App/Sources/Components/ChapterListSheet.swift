import AsaCore
import SwiftUI

/// The chapters of a book in a sheet of a reader, with a search. A tap opens the chapter.
struct ChapterListSheet: View {
    let chapters: [Novel.Chapter]
    let current: Int
    /// The name of a chapter by its index.
    let name: (Int) -> String
    let onOpen: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    /// All chapters, or the chapters whose title or number has the text of the search.
    private var shown: [Int] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return Array(chapters.indices) }
        return chapters.indices.filter { String($0 + 1) == query || (chapters[$0].title ?? "").localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List(shown, id: \.self) { index in
                    Button {
                        onOpen(index)
                        dismiss()
                    } label: {
                        HStack {
                            Text(name(index)).font(Karla.font(16, index == current ? .bold : .regular))
                            Spacer()
                            if index == current { Image(systemName: "bookmark.fill").foregroundStyle(Palette.accent) }
                        }
                    }
                    .listRowBackground(Palette.surface)
                    .id(index)
                }
                .asaForm()
                .onAppear { proxy.scrollTo(current, anchor: .center) }
            }
            .navigationTitle("Chapters")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Title or number")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .asaScreen()
        }
    }
}
