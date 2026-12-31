import Foundation

/// Reads an EPUB 2 or EPUB 3 into the folder of a book.
/// The importer copies every file of the EPUB into content/, and writes novel.json with the
/// chapters in the order of the spine and their titles from the table of contents.
public enum EPUBImporter {
    public enum Failure: Error, Equatable {
        case noPackage
        case noChapters
        /// The EPUB has DRM, so the text cannot be read.
        case encrypted
    }

    public static func importBook(from url: URL, into folder: URL) throws -> Novel {
        let manager = FileManager.default
        let content = folder.appendingPathComponent("content", isDirectory: true)
        try manager.createDirectory(at: content, withIntermediateDirectories: true)
        do {
            var files: [String] = []
            try ArchiveReader.forEachFile(in: url) { entry, read in
                guard let path = safePath(entry.path) else { return }
                let file = content.appendingPathComponent(path)
                try manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try read().write(to: file)
                files.append(normalize(path))
            }
            let (novel, cover) = try readPackage(in: content, files: files, fallbackTitle: ComicImporter.title(fromFileName: url.lastPathComponent))
            if let cover {
                try? Thumbnail.make(from: content.appendingPathComponent(cover), to: folder.appendingPathComponent("cover.jpg"))
            }
            try novel.save(to: folder)
            return novel
        } catch {
            try? manager.removeItem(at: folder)
            throw error
        }
    }

    /// A path in the archive that stays in the folder, or nil.
    static func safePath(_ path: String) -> String? {
        let parts = path.split(separator: "/").map(String.init)
        guard !parts.isEmpty, !path.hasPrefix("/"), !parts.contains(".."), !parts.contains("") else { return nil }
        return parts.joined(separator: "/")
    }

    /// The novel, and the path of its cover image from content/.
    /// `files` has the path of each file of the archive.
    static func readPackage(in content: URL, files: [String], fallbackTitle: String) throws -> (Novel, String?) {
        let known = Set(files)
        let anyCase = Dictionary(files.map { ($0.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        /// The path of the file that a link in `folder` points to. A book made on a computer can have a link with
        /// another case than its file, and an iPhone finds only the exact name.
        func resolve(_ href: String, in folder: String) -> String {
            let link = href.components(separatedBy: "#")[0]
            let path = normalize(folder + "/" + (link.removingPercentEncoding ?? link))
            if known.contains(path) { return path }
            // Some tools also write the name of the file in the archive with percent signs.
            let raw = normalize(folder + "/" + link)
            return known.contains(raw) ? raw : anyCase[path.lowercased()] ?? path
        }

        let encrypted = (try? Data(contentsOf: content.appendingPathComponent("META-INF/encryption.xml")))
            .flatMap(XMLElement.parse)?.descendants("CipherReference").compactMap { $0["URI"] } ?? []
        // Fonts can be obfuscated with no DRM. Only an encrypted chapter stops the import.
        if encrypted.contains(where: { $0.lowercased().contains("htm") }) { throw Failure.encrypted }
        guard let containerData = try? Data(contentsOf: content.appendingPathComponent("META-INF/container.xml")),
              let container = XMLElement.parse(containerData),
              let opfPath = container.descendants("rootfile").first?["full-path"].map({ resolve($0, in: "") }),
              let opfData = try? Data(contentsOf: content.appendingPathComponent(opfPath)),
              let opf = XMLElement.parse(opfData)
        else { throw Failure.noPackage }

        let base = (opfPath as NSString).deletingLastPathComponent
        func resolve(_ href: String) -> String { resolve(href, in: base) }

        var manifest: [String: (href: String, type: String, properties: String)] = [:]
        for item in opf.descendants("item") {
            guard let id = item["id"], let href = item["href"] else { continue }
            manifest[id] = (href, item["media-type"] ?? "", item["properties"] ?? "")
        }

        let metadata = opf.child("metadata")
        let title = metadata?.child("title")?.allText.nonEmpty ?? fallbackTitle
        let author = metadata?.children("creator").map(\.allText).filter { !$0.isEmpty }.joined(separator: ", ").nonEmpty
        let summary = metadata?.child("description")?.allText.nonEmpty.map(stripTags)
        let language = metadata?.child("language")?.allText.nonEmpty

        // The titles of the table of contents, by the path of their file.
        var titles: [String: String] = [:]
        if let nav = manifest.values.first(where: { $0.properties.split(separator: " ").contains("nav") }),
           let data = try? Data(contentsOf: content.appendingPathComponent(resolve(nav.href))),
           let root = XMLElement.parse(data) {
            let navBase = (resolve(nav.href) as NSString).deletingLastPathComponent
            let tocs = root.descendants("nav").filter { ($0["epub:type"] ?? $0["type"] ?? "").contains("toc") }
            for link in (tocs.first ?? root).descendants("a") {
                guard let href = link["href"], let text = link.allText.nonEmpty else { continue }
                let path = resolve(href, in: navBase)
                if titles[path] == nil { titles[path] = text }
            }
        }
        let spine = opf.child("spine")
        // Some books do not name the NCX in the spine. Then its type finds it.
        if titles.isEmpty, let ncx = spine?["toc"].flatMap({ manifest[$0] }) ?? manifest.values.first(where: { $0.type == "application/x-dtbncx+xml" }),
           let data = try? Data(contentsOf: content.appendingPathComponent(resolve(ncx.href))),
           let root = XMLElement.parse(data) {
            let ncxBase = (resolve(ncx.href) as NSString).deletingLastPathComponent
            for point in root.descendants("navPoint") {
                guard let src = point.child("content")?["src"], let text = point.child("navLabel")?.allText.nonEmpty else { continue }
                let path = resolve(src, in: ncxBase)
                if titles[path] == nil { titles[path] = text }
            }
        }

        var chapters: [Novel.Chapter] = []
        for itemref in spine?.children("itemref") ?? [] {
            guard let id = itemref["idref"], let item = manifest[id], isChapter(item.type) else { continue }
            let path = resolve(item.href)
            // A chapter with no file in the archive cannot open.
            guard known.contains(path) else { continue }
            chapters.append(Novel.Chapter(title: titles[path], path: "content/" + path))
        }
        guard !chapters.isEmpty else { throw Failure.noChapters }
        // The name of a chapter does not always have "htm".
        let paths = Set(chapters.map(\.path))
        if encrypted.contains(where: { paths.contains("content/" + resolve($0, in: "")) }) { throw Failure.encrypted }

        // The cover: EPUB 3 marks it, EPUB 2 names it in the metadata.
        let coverID = manifest.first(where: { $0.value.properties.split(separator: " ").contains("cover-image") })?.key
            ?? metadata?.children("meta").first(where: { $0["name"] == "cover" })?["content"]
        let coverHref = coverID.flatMap { manifest[$0] }.flatMap { $0.type.hasPrefix("image/") ? $0.href : nil }
            ?? manifest.values.filter { $0.type.hasPrefix("image/") && $0.href.lowercased().contains("cover") }.map(\.href).sorted().first
        let novel = Novel(
            title: title, author: author, summary: summary, language: language,
            rightToLeft: spine?["page-progression-direction"] == "rtl", chapters: chapters
        )
        return (novel, coverHref.map(resolve))
    }

    /// EPUB 2 permits the old type of a chapter too.
    private static func isChapter(_ type: String) -> Bool {
        type.contains("html") || type == "text/x-oeb1-document"
    }

    /// "OEBPS/text/../images/a.png" gives "OEBPS/images/a.png".
    static func normalize(_ path: String) -> String {
        var parts: [Substring] = []
        for part in path.split(separator: "/") {
            if part == "." { continue }
            if part == ".." { if !parts.isEmpty { parts.removeLast() }; continue }
            parts.append(part)
        }
        return parts.joined(separator: "/")
    }

    /// The text of HTML on one line, with no tags and no entities.
    static func stripTags(_ html: String) -> String {
        XHTML.unescape(html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)).onOneLine
    }
}
