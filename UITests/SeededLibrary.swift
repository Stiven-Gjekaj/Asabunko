import UIKit
import XCTest

/// A library that a test writes to the disk before the app starts, so that the test needs no import.
struct SeededLibrary {
    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("asabunko-ui-\(UUID().uuidString)/library")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    /// Writes the library file. Each book is the value of `book(_:_:)`.
    func write(_ books: [[String: Any]], extra: [String: Any] = [:]) throws {
        let library = ["form": 1, "books": books, "defaultMode": "leftToRight"].merging(extra) { $1 }
        try JSONSerialization.data(withJSONObject: library).write(to: root.appendingPathComponent("library.json"))
    }

    func book(_ id: UUID, _ title: String, format: String, count: Int, extra: [String: Any] = [:]) -> [String: Any] {
        ["id": id.uuidString, "title": title, "format": format, "fileName": title, "pageCount": count,
         "added": "2026-01-01T10:00:00Z", "page": 0, "finished": false].merging(extra) { $1 }
    }

    /// Writes the chapters of a novel. Each chapter has a title and the content of its body.
    func novel(_ id: UUID, _ chapters: [(title: String, body: String)]) throws {
        let folder = try folder(id)
        for (index, chapter) in chapters.enumerated() {
            let page = "<html xmlns=\"http://www.w3.org/1999/xhtml\"><head><title>t</title></head><body>\(chapter.body)</body></html>"
            try Data(page.utf8).write(to: folder.appendingPathComponent("c\(index).xhtml"))
        }
        let list = chapters.enumerated().map { ["title": $1.title, "path": "c\($0).xhtml"] }
        try JSONSerialization.data(withJSONObject: ["title": "Novel", "rightToLeft": false, "chapters": list] as [String: Any])
            .write(to: folder.appendingPathComponent("novel.json"))
    }

    /// Numbered paragraphs, such as "Alpha 12.", each with the ID of its number.
    static func paragraphs(_ word: String, _ count: Int = 60) -> String {
        (1...count).map { "<p id=\"p\($0)\">\(word) \($0). A quiet line of the morning that is long enough for two lines.</p>" }.joined()
    }

    /// Writes the pages of a comic. Each page shows its number.
    func comic(_ id: UUID, _ sizes: [CGSize]) throws { try pages(sizes, in: folder(id)) }

    /// Writes a series whose chapters are on the device. Each chapter has the sizes of its pages.
    func series(_ id: UUID, _ chapters: [[CGSize]]) throws {
        let list = chapters.indices.map { ["title": "Part \($0 + 1)", "path": "chapters/c\($0)", "remote": "c\($0)"] }
        try JSONSerialization.data(withJSONObject: ["title": "Series", "rightToLeft": false, "chapters": list] as [String: Any])
            .write(to: folder(id).appendingPathComponent("novel.json"))
        for (index, sizes) in chapters.enumerated() where !sizes.isEmpty { try download(id, chapter: index, sizes) }
    }

    /// Writes the pages of one chapter of a series, as a download does.
    func download(_ id: UUID, chapter: Int, _ sizes: [CGSize]) throws {
        let folder = try folder(id).appendingPathComponent("chapters/c\(chapter)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try pages(sizes, in: folder)
        try Data().write(to: folder.appendingPathComponent(".complete"))
    }

    private func pages(_ sizes: [CGSize], in folder: URL) throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        for (index, size) in sizes.enumerated() {
            let page = UIGraphicsImageRenderer(size: size, format: format).image { context in
                UIColor(hue: CGFloat(index % 7) / 7, saturation: 0.35, brightness: 0.9, alpha: 1).setFill()
                context.fill(CGRect(origin: .zero, size: size))
                ("\(index + 1)" as NSString).draw(at: CGPoint(x: size.width / 3, y: size.height / 3), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 250)])
            }
            try page.jpegData(compressionQuality: 0.6)!.write(to: folder.appendingPathComponent(String(format: "%04d.jpg", index + 1)))
        }
    }

    /// The library as the app saved it. The app saves a short time after each change.
    func saved() -> [String: Any] {
        sleep(1)
        let data = (try? Data(contentsOf: root.appendingPathComponent("library.json"))) ?? Data()
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    func savedBook(_ id: UUID) -> [String: Any] {
        (saved()["books"] as? [[String: Any]])?.first { $0["id"] as? String == id.uuidString } ?? [:]
    }

    private func folder(_ id: UUID) throws -> URL {
        let folder = root.appendingPathComponent("Books/\(id.uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
