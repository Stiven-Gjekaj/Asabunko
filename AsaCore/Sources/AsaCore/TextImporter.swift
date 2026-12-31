import Foundation

/// Reads a TXT or an HTML file into the folder of a book as a novel.
public enum TextImporter {
    /// A long text with no headings gets parts of about this many characters.
    static let partLength = 60_000

    public static func importText(from url: URL, into folder: URL) throws -> Novel {
        let text = TextDecoding.decode(try Data(contentsOf: url))
        guard text.nonEmpty != nil else { throw EPUBImporter.Failure.noChapters }
        let title = ComicImporter.title(fromFileName: url.lastPathComponent)
        return try write(chapters: split(text), title: title, into: folder)
    }

    public static func importHTML(from url: URL, into folder: URL) throws -> Novel {
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = try Data(contentsOf: url)
        try data.write(to: folder.appendingPathComponent("chapter.html"))
        let html = TextDecoding.decodeMarkup(data)
        let found = html.range(of: "<title[^>]*>[\\s\\S]*?</title>", options: [.regularExpression, .caseInsensitive])
            .map { EPUBImporter.stripTags(String(html[$0])) }?.nonEmpty
        let novel = Novel(title: found ?? ComicImporter.title(fromFileName: url.lastPathComponent),
                          chapters: [.init(title: nil, path: "chapter.html")])
        try novel.save(to: folder)
        return novel
    }

    /// The pattern of a heading.
    /// "Part" and "book" also start lines of prose, so such a word needs a number: "2", "IV", "Two", or "the First".
    /// Digits permit any text after them. A number in letters is also a usual word, so the text after it has a rule.
    /// "Part One The Sea" and "Part one: the sea" are headings, and "part one of the plan" is prose.
    private static let heading: NSRegularExpression = {
        let units: String = "zero|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve"
        let teens: String = "(?:thir|four|fif|six|seven|eigh|nine)teen(?:th)?"
        let tens: String = "(?:twen|thir|for|fif|six|seven|eigh|nine)(?:ty|tieth)"
        let large: String = "(?:hundred|thousand)(?:th)?"
        let ordinals: String = "first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth|eleventh|twelfth"
        let word: String = #"(?:\#(units)|\#(teens)|\#(tens)|\#(large)|\#(ordinals))\b"#
        // A dash with spaces is not in a number: "Chapter One - One night" has the title "One night".
        let join: String = #"(?:\s+|[-\x{2010}\x{2011}])"#
        // The "*+" keeps all the words of a number. If not, "twenty-one of us" is "twenty", a dash, and a title.
        let words: String = #"(?:the\s+)?\#(word)(?:\#(join)(?:(?:and|&)\#(join))?\#(word))*+"#
        let theLast: String = #"the\s+(?:last|final|\d+(?:st|nd|rd|th))\b"#
        // Some old books write IIII for IV.
        let roman: String = #"(?=[ivxlcdm])m{0,3}(?:cm|cd|d?c{0,4})(?:xc|xl|l?x{0,4})(?:ix|iv|v?i{0,4})\b"#

        // After a number in letters: the end, a separator, or a space and no small letter. A comma can be before the space. "One-half" is a usual word.
        let separator: String = #"\s*(?:[.:：…–—)\]]|-(?!(?-i:\p{Ll})))"#
        let end: String = #"(?=\s*$|\#(separator)|,?\s+(?-i:[^\p{Ll}\s]))"#
        let inLetters: String = #"(?:\#(words)|\#(theLast)|\#(roman))\#(end)"#

        let before: String = #"[\s.:：#№(\[–—-]*(?:(?:no\.|no(?=\s*\d)|number\b)\s*)?"#
        let numbered: String = #"(?:(?:chapter|part|volume|book)\b|chap\.)\#(before)(?:\p{N}|\#(inLetters))"#
        let named: String = #"(?:prologue|epilogue|interlude|afterword|side story)\b"#
        let asian: String = "第[0-9０-９〇零一二三四五六七八九十百千两]+[章話话節节回卷部].{0,40}"
        let pattern: String = #"^\s*(?:(?:\#(numbered)|\#(named))[^\n]{0,80}|\#(asian))\s*$"#
        return try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }()

    /// The chapters of a text: a line such as "Chapter 12", "Prologue", or "第十二章" starts a chapter.
    /// With fewer than two headings, a long text gets parts at the ends of paragraphs.
    static func split(_ text: String) -> [(title: String?, text: String)] {
        let normal = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let lines = normal.components(separatedBy: "\n")
        var chapters: [(title: String?, lines: [String])] = [(nil, [])]
        var headings = 0
        for line in lines {
            let range = NSRange(line.startIndex..., in: line)
            if !isLong(line, over: 90), heading.firstMatch(in: line, range: range) != nil {
                headings += 1
                chapters.append((line.trimmingCharacters(in: .whitespaces), []))
            } else {
                chapters[chapters.count - 1].lines.append(line)
            }
        }
        if headings >= 2 {
            var result = chapters.map { ($0.title, $0.lines.joined(separator: "\n")) }
            // The text before the first heading is a chapter only when it has text.
            if result.first?.1.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true { result.removeFirst() }
            // A line of a table of contents looks like a chapter with no text. The real chapter comes later.
            var later: Set<String> = []
            let real = result.reversed().filter { title, text in
                let isNew = title.map { later.insert($0.lowercased()).inserted } ?? true
                return isNew || text.nonEmpty != nil
            }
            return real.reversed()
        }
        guard isLong(normal, over: partLength) else { return [(nil, normal)] }
        var parts: [(String?, String)] = []
        var current = ""
        // The count of a text reads all of it, so each paragraph counts one time only.
        var length = 0
        for paragraph in lines.flatMap(cut) {
            current += paragraph + "\n"
            length += paragraph.count + 1
            if length >= partLength {
                parts.append(("Part \(parts.count + 1)", current))
                current = ""
                length = 0
            }
        }
        if !current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { parts.append(("Part \(parts.count + 1)", current)) }
        return parts
    }

    /// True when the text has more characters than the limit. It does not read the text after the limit.
    private static func isLong(_ text: String, over limit: Int) -> Bool {
        text.index(text.startIndex, offsetBy: limit, limitedBy: text.endIndex).map { $0 < text.endIndex } ?? false
    }

    /// Cuts a line that is longer than a part. Each cut is after the end of a sentence, or else after a space.
    private static func cut(_ line: String) -> [Substring] {
        var pieces: [Substring] = []
        var rest = line[...]
        while let limit = rest.index(rest.startIndex, offsetBy: partLength, limitedBy: rest.endIndex), limit < rest.endIndex {
            let near = rest[limit...].prefix(1_000)
            let end = near.firstIndex { ".!?。！？".contains($0) } ?? near.firstIndex(of: " ")
            // A quotation mark after the sentence is a part of it.
            var next = end.map { rest.index(after: $0) } ?? limit
            while next < rest.endIndex, "\"'\u{201D}\u{2019}」』".contains(rest[next]) { next = rest.index(after: next) }
            pieces.append(rest[..<next])
            rest = rest[next...]
        }
        return pieces + [rest]
    }

    /// The heading and the paragraphs of a chapter of plain text.
    static func body(title: String?, text: String) -> String {
        (title.map { "<h2>\(XHTML.escape($0))</h2>\n" } ?? "") + XHTML.paragraphs(text)
    }

    static func write(chapters: [(title: String?, text: String)], title: String, author: String? = nil, summary: String? = nil, language: String? = nil, into folder: URL) throws -> Novel {
        let manager = FileManager.default
        let dir = folder.appendingPathComponent("chapters", isDirectory: true)
        try manager.createDirectory(at: dir, withIntermediateDirectories: true)
        var list: [Novel.Chapter] = []
        for (index, chapter) in chapters.enumerated() {
            let name = String(format: "%04d.xhtml", index + 1)
            let page = XHTML.document(title: chapter.title, body: body(title: chapter.title, text: chapter.text), language: language)
            try Data(page.utf8).write(to: dir.appendingPathComponent(name))
            list.append(.init(title: chapter.title, path: "chapters/" + name))
        }
        let novel = Novel(title: title, author: author, summary: summary, language: language, chapters: list)
        try novel.save(to: folder)
        return novel
    }
}

/// Reads a FictionBook 2 file, the common format of Russian e-books.
public enum FB2Importer {
    public static func importBook(from url: URL, into folder: URL) throws -> Novel {
        guard let root = XMLElement.parse(try Data(contentsOf: url)) else { throw EPUBImporter.Failure.noPackage }
        let manager = FileManager.default
        try manager.createDirectory(at: folder.appendingPathComponent("chapters/images"), withIntermediateDirectories: true)

        // The images are in base64, in <binary> elements at the end of the file.
        var images: [String: String] = [:]
        for (index, binary) in root.children("binary").enumerated() {
            guard let id = binary["id"], let data = Data(base64Encoded: binary.text, options: .ignoreUnknownCharacters) else { continue }
            let ext = (binary["content-type"] ?? "image/jpeg").contains("png") ? "png" : "jpg"
            let name = "images/\(index).\(ext)"
            try data.write(to: folder.appendingPathComponent("chapters/" + name))
            images[id] = name
        }

        let info = root.child("description")?.child("title-info")
        let title = info?.child("book-title")?.allText.nonEmpty ?? ComicImporter.title(fromFileName: url.lastPathComponent)
        let author = info?.children("author").map { author in
            ["first-name", "middle-name", "last-name"].compactMap { author.child($0)?.allText.nonEmpty }.joined(separator: " ")
        }.filter { !$0.isEmpty }.joined(separator: ", ").nonEmpty
        let summary = info?.child("annotation")?.allText.nonEmpty
        let language = info?.child("lang")?.allText.nonEmpty

        func href(_ element: XMLElement) -> String? {
            let link = element["href"] ?? element["l:href"] ?? element["xlink:href"]
            return link.map { $0.hasPrefix("#") ? String($0.dropFirst()) : $0 }.flatMap { images[$0] }
        }

        func picture(_ element: XMLElement) -> String {
            href(element).map { "<p><img src=\"\($0)\" alt=\"\"/></p>" } ?? ""
        }

        /// The text of the element in a tag, then the images that are in the text.
        func block(_ tag: String, _ element: XMLElement) -> String {
            let text = element.allText, pictures = element.descendants("image").map(picture).joined()
            return (text.isEmpty && !pictures.isEmpty ? "" : "<\(tag)>\(XHTML.escape(text))</\(tag)>") + pictures
        }

        func render(_ element: XMLElement) -> String {
            switch element.name {
            case "subtitle", "title": return block("h3", element)
            case "empty-line": return "<br/>"
            case "image": return picture(element)
            case "poem", "stanza", "cite", "epigraph":
                return "<blockquote>" + element.children.map(render).joined(separator: "\n") + "</blockquote>"
            case "table", "tr":
                return "<\(element.name)>" + element.children.map(render).joined() + "</\(element.name)>"
            case "td", "th":
                return "<\(element.name)>\(XHTML.escape(element.allText))" + element.descendants("image").map(picture).joined() + "</\(element.name)>"
            case "p", "v", "text-author": return block("p", element)
            // An element that the importer does not know keeps its text.
            default: return element.text.nonEmpty == nil ? element.children.map(render).joined(separator: "\n") : block("p", element)
            }
        }

        /// The parts of a section or a body that are not its title and not its sections.
        func content(of element: XMLElement) -> String {
            element.children.filter { $0.name != "section" && $0.name != "title" }.map(render).joined(separator: "\n")
        }

        // Each section with text is a chapter. A section that only holds sections gives its title to the first of them.
        var chapters: [(title: String?, body: String)] = []
        func addChapter(_ name: String?, heading: String?, body: String) {
            chapters.append((name, (heading.map { "<h2>\(XHTML.escape($0))</h2>\n" } ?? "") + body))
        }
        func walk(_ section: XMLElement, inherited: String?) {
            let own = section.child("title")?.allText.nonEmpty
            let body = content(of: section)
            let subsections = section.children("section")
            if body.nonEmpty != nil || subsections.isEmpty {
                addChapter([inherited, own].compactMap { $0 }.joined(separator: ": ").nonEmpty, heading: own, body: body)
                for sub in subsections { walk(sub, inherited: nil) }
            } else {
                for (index, sub) in subsections.enumerated() { walk(sub, inherited: index == 0 ? [inherited, own].compactMap { $0 }.joined(separator: ": ").nonEmpty : nil) }
            }
        }
        for body in root.children("body") where body["name"] != "notes" {
            // The text before the first section, such as the epigraph of the book, is a chapter.
            if let start = content(of: body).nonEmpty {
                let title = body.child("title")?.allText.nonEmpty
                addChapter(title, heading: title, body: start)
            }
            for section in body.children("section") { walk(section, inherited: nil) }
        }
        guard !chapters.isEmpty else { throw EPUBImporter.Failure.noChapters }

        var list: [Novel.Chapter] = []
        for (index, chapter) in chapters.enumerated() {
            let name = String(format: "%04d.xhtml", index + 1)
            try Data(XHTML.document(title: chapter.title, body: chapter.body, language: language).utf8)
                .write(to: folder.appendingPathComponent("chapters/" + name))
            list.append(.init(title: chapter.title, path: "chapters/" + name))
        }
        if let coverID = info?.child("coverpage")?.child("image").flatMap(href) {
            try? Thumbnail.make(from: folder.appendingPathComponent("chapters/" + coverID), to: folder.appendingPathComponent("cover.jpg"))
        }
        let novel = Novel(title: title, author: author, summary: summary, language: language, chapters: list)
        try novel.save(to: folder)
        return novel
    }
}
