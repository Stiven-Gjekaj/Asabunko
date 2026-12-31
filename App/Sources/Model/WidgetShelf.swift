import AsaCore
import Foundation
import WidgetKit

extension AppModel {
    private static let shelfWrites = DispatchQueue(label: "shelf", qos: .utility)

    /// Writes the first books of Continue reading for the widget, with a small cover of each.
    /// The widget reloads only when the shelf changes.
    func updateShelf() {
        guard let folder = Shelf.folder else { return }
        let items = library.continueReading.prefix(4).map { book in
            Shelf.Item(id: book.id, title: book.title, place: book.place, progress: book.progress, cover: "\(book.id.uuidString).jpg")
        }
        let new = Shelf(items: Array(items))
        if shelf == nil { shelf = Shelf.load() }
        guard new != shelf else { return }
        shelf = new
        let covers = library.continueReading.prefix(4).map { (cover(of: $0), folder.appendingPathComponent("\($0.id.uuidString).jpg")) }
        // One shelf after the other, so that an older shelf does not take the place of a newer one.
        Self.shelfWrites.async {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // A widget has a small memory limit, so it gets small covers.
            for (source, target) in covers where !FileManager.default.fileExists(atPath: target.path) {
                try? Thumbnail.make(from: source, to: target, maxPixels: 600)
            }
            // The cover of a book that is not on the shelf now, such as a book that the user deleted, goes away.
            let shown = Set(new.items.compactMap(\.cover))
            for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasSuffix(".jpg") && !shown.contains(name) {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
            }
            try? new.save()
            WidgetCenter.shared.reloadTimelines(ofKind: Shelf.widgetKind)
        }
    }
}

extension Book {
    /// "Page 3 of 20" for a comic or a PDF, or "Chapter 2 of 9" for a novel or a series.
    var place: String {
        switch format {
        case .comic, .pdf: String(localized: "Page \(page + 1) of \(pageCount)")
        case .novel: String(localized: "Chapter \(page + 1) of \(pageCount)")
        case .series: String(localized: "series.place", defaultValue: "Chapter \(page + 1) of \(pageCount)")
        }
    }

    /// "Chapter 2", for a chapter with no title. The index starts from 0.
    /// Chinese has one word for a chapter of a novel and another word for a chapter of a comic, so each has its own text.
    func chapterName(_ index: Int) -> String {
        // The number is text, so that it has no separator, as in "Chapter 1204".
        let number = String(index + 1)
        return format == .novel ? String(localized: "Chapter \(number)")
            : String(localized: "series.chapter", defaultValue: "Chapter \(number)")
    }
}
