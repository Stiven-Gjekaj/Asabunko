import Foundation
import class SwiftSoup.Entities

/// The chapters of a novel or of an online series in the folder of its book. Each importer of text writes it.
public struct Novel: Codable, Sendable, Equatable {
    public static let fileName = "novel.json"

    public struct Chapter: Codable, Sendable, Equatable {
        /// The title from the table of contents, or nil when the book does not give one.
        public var title: String?
        /// The path of the XHTML or HTML file, from the folder of the book.
        public var path: String
        /// The ID of the chapter in its online source. Its file comes when the user opens it.
        public var remote: String?

        public init(title: String?, path: String, remote: String? = nil) {
            self.title = title
            self.path = path
            self.remote = remote
        }

        /// A path that leaves the folder of the book is a fault. A backup of another person can have one.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            title = try c.decodeIfPresent(String.self, forKey: .title)
            path = try c.decode(String.self, forKey: .path)
            remote = try c.decodeIfPresent(String.self, forKey: .remote)
            guard let safe = EPUBImporter.safePath(path), !safe.contains("\0"), safe.split(separator: "/").contains(where: { $0 != "." }) else {
                throw DecodingError.dataCorruptedError(forKey: .path, in: c, debugDescription: "The path leaves the folder of the book.")
            }
        }
    }

    public var title: String
    public var author: String?
    public var summary: String?
    public var language: String?
    /// True when the pages go from the right to the left, as in a Japanese novel.
    public var rightToLeft: Bool
    public var chapters: [Chapter]

    public init(title: String, author: String? = nil, summary: String? = nil, language: String? = nil, rightToLeft: Bool = false, chapters: [Chapter]) {
        self.title = title
        self.author = author
        self.summary = summary
        self.language = language
        self.rightToLeft = rightToLeft
        self.chapters = chapters
    }

    public static func load(from folder: URL) throws -> Novel {
        try JSONDecoder().decode(Novel.self, from: Data(contentsOf: folder.appendingPathComponent(fileName)))
    }

    public func save(to folder: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(self).write(to: folder.appendingPathComponent(Self.fileName), options: .atomic)
    }
}

/// Writes text as simple XHTML, so that each importer of text gives the same kind of chapter.
public enum XHTML {
    /// Escapes the signs of XML, and leaves out the characters that XML does not permit, such as a form feed.
    /// One such character stops the parser, and the reader then shows no more of the chapter.
    public static func escape(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": out.append(contentsOf: "&amp;".unicodeScalars)
            case "<": out.append(contentsOf: "&lt;".unicodeScalars)
            case ">": out.append(contentsOf: "&gt;".unicodeScalars)
            case "\"": out.append(contentsOf: "&quot;".unicodeScalars)
            case "\t", "\n", "\r": out.append(scalar)
            case "\u{0}"..."\u{1F}", "\u{FFFE}", "\u{FFFF}": break
            default: out.append(scalar)
            }
        }
        return String(out)
    }

    /// Changes the entities of HTML into their characters. An entity that HTML does not know stays.
    static func unescape(_ text: String) -> String {
        (try? Entities.unescape(string: text, strict: true)) ?? text
    }

    public static func document(title: String?, body: String, language: String? = nil) -> String {
        let lang = language.map { " xml:lang=\"\(escape($0))\" lang=\"\(escape($0))\"" } ?? ""
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE html>
        <html xmlns="http://www.w3.org/1999/xhtml"\(lang)>
        <head><meta charset="UTF-8"/><title>\(escape(title ?? ""))</title></head>
        <body>
        \(body)
        </body>
        </html>
        """
    }

    /// The paragraphs of plain text. A blank line ends a paragraph. With no blank line, each line is a paragraph.
    public static func paragraphs(_ text: String) -> String {
        let normal = text.withUnixLineEnds
            // A blank line at the start or at the end is not between two paragraphs.
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let blocks: [String]
        if normal.contains("\n\n") {
            blocks = normal.components(separatedBy: "\n\n").map { $0.replacingOccurrences(of: "\n", with: " ") }
        } else {
            blocks = normal.components(separatedBy: "\n")
        }
        return blocks
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { "<p>\(escape($0))</p>" }
            .joined(separator: "\n")
    }
}

/// Reads text in the encoding that it has.
public enum TextDecoding {
    public static func decode(_ data: Data) -> String {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) { return String(decoding: data.dropFirst(3), as: UTF8.self) }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return utf16(data.dropFirst(2), bigEndian: data.first == 0xFE)
        }
        if let bigEndian = utf16ByteOrder(data) { return utf16(data, bigEndian: bigEndian) }
        if let text = String(data: data, encoding: .utf8) ?? damagedUTF8(data) { return text }
        return decode(data, as: detect(data))
    }

    /// Reads XML or HTML. The encoding that the start of the file names comes before a guess.
    static func decodeMarkup(_ data: Data) -> String {
        // The mark at the start of a Unicode text is correct also when the name is not.
        if [[0xEF, 0xBB, 0xBF], [0xFF, 0xFE], [0xFE, 0xFF]].contains(where: { data.starts(with: $0) }) { return decode(data) }
        let start = String(decoding: data.prefix(1024), as: UTF8.self)
        let pattern = #"(?:<\?xml[^>]*?encoding|<meta[^>]*?charset)\s*=\s*["']?([A-Za-z0-9_.:-]+)"#
        guard let match = start.range(of: pattern, options: [.regularExpression, .caseInsensitive]),
              let name = start[match].split(whereSeparator: { "=\"' ".contains($0) }).last.map({ $0.lowercased() }),
              // The name is readable as UTF-8, so the text is not UTF-16.
              !name.hasPrefix("utf-"), let encoding = encoding(named: name)
        else { return decode(data) }
        return decode(data, as: encoding)
    }

    /// The encoding with an IANA name, such as "windows-1251", or nil.
    static func encoding(named name: String) -> String.Encoding? {
        // As in a browser, the old names of these encodings mean the larger encodings that hold them.
        let larger = ["gb2312": "gb18030", "gbk": "gb18030", "iso-8859-1": "windows-1252"]
        let cf = CFStringConvertIANACharSetNameToEncoding((larger[name] ?? name) as CFString)
        return cf == kCFStringEncodingInvalidId ? nil : String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
    }

    /// Finds the encoding of a text that is not Unicode, from a part of it that has bytes above 0x7F.
    private static func detect(_ data: Data) -> String.Encoding {
        let first = data.firstIndex { $0 >= 0x80 } ?? data.startIndex
        let sample = Data(data[max(data.startIndex, first - 1024)...].prefix(65_536))
        let high = sample.filter { $0 >= 0x80 }
        // Many old web novels are in Shift JIS. The system often does not find it, so it comes first when it gives
        // kana. Other text in Shift JIS gives half-width kana or wrong characters.
        let japanese = decode(sample, as: .shiftJIS).unicodeScalars
        let kana = japanese.filter { (0x3040...0x30FF).contains($0.value) }.count
        let strange = japanese.filter { (0xFF61...0xFF9F).contains($0.value) || $0 == "\u{FFFD}" }.count
        if kana > 0 && strange * 20 < japanese.count { return .shiftJIS }
        // Russian text has a byte above 0x7F for almost each letter. The system does not find KOI8-R, where the
        // small letters are 0xC0 to 0xDF. In Windows-1251, these are the capital letters.
        let small = high.filter { (0xC0...0xDF).contains($0) }.count, letters = high.filter { $0 >= 0xC0 }.count
        if small * 10 > high.count * 7, letters * 20 > high.count * 19, high.count * 3 > sample.count,
           let russian = encoding(named: "koi8-r") { return russian }

        let names = ["gb18030", "big5", "euc-jp", "euc-kr", "windows-1251", "windows-1250", "windows-1252"]
        let options: [StringEncodingDetectionOptionsKey: Any] = [
            .suggestedEncodingsKey: names.compactMap { encoding(named: $0) }.map { NSNumber(value: $0.rawValue) },
            .useOnlySuggestedEncodingsKey: true,
        ]
        let found = String.Encoding(rawValue: NSString.stringEncoding(for: sample, encodingOptions: options, convertedString: nil, usedLossyConversion: nil))
        // An Icelandic text looks like Russian to the system, but most of its letters are below 0x80.
        let western = found == .windowsCP1251 && high.count * 3 < high.count + sample.filter { ($0 | 0x20) >= 0x61 && ($0 | 0x20) <= 0x7A }.count
        return found.rawValue == 0 || western ? .windowsCP1252 : found
    }

    /// Reads text in an encoding that is known. A wrong byte becomes U+FFFD, and the other text stays.
    static func decode(_ data: Data, as encoding: String.Encoding) -> String {
        if let text = String(data: data, encoding: encoding) { return text }
        var text: NSString?
        let options: [StringEncodingDetectionOptionsKey: Any] = [
            .suggestedEncodingsKey: [NSNumber(value: encoding.rawValue)], .useOnlySuggestedEncodingsKey: true, .allowLossyKey: true,
        ]
        _ = NSString.stringEncoding(for: data, encodingOptions: options, convertedString: &text, usedLossyConversion: nil)
        return text as String? ?? String(decoding: data, as: UTF8.self)
    }

    /// The text when the data is UTF-8 with a few wrong bytes, or nil. Text in another encoding has almost no
    /// correct character of two bytes or more.
    private static func damagedUTF8(_ data: Data) -> String? {
        let text = String(decoding: data, as: UTF8.self)
        var wrong = 0, correct = 0
        for scalar in text.unicodeScalars where scalar.value >= 0x80 {
            if scalar == "\u{FFFD}" { wrong += 1 } else { correct += 1 }
        }
        return wrong * 4 <= correct ? text : nil
    }

    /// The byte order of UTF-16 with no mark: true for the high byte first, or nil when the data is not UTF-16.
    /// The high byte of a space and of a Latin letter is zero, and other text has no zero bytes.
    private static func utf16ByteOrder(_ data: Data) -> Bool? {
        var zeros = [0, 0]
        let sample = data.prefix(65_536)
        for (index, byte) in sample.enumerated() where byte == 0 { zeros[index % 2] += 1 }
        let most = max(zeros[0], zeros[1]), fewest = min(zeros[0], zeros[1])
        guard most > 2, most * 40 > sample.count, fewest * 20 < most else { return nil }
        return zeros[0] > zeros[1]
    }

    private static func utf16(_ data: Data, bigEndian: Bool) -> String {
        let bytes = [UInt8](data)
        let units = stride(from: 0, to: bytes.count - 1, by: 2).map { (at: Int) -> UInt16 in
            let high = UInt16(bytes[bigEndian ? at : at + 1]), low = UInt16(bytes[bigEndian ? at + 1 : at])
            return (high << 8) | low
        }
        return String(decoding: units, as: UTF16.self)
    }
}

extension Novel {
    /// What a merge did to the list of the chapters.
    public struct Merged: Equatable, Sendable {
        /// The indices of the new chapters.
        public var added: [Int]
        /// The new index of each chapter that the novel had before.
        public var places: [Int]
    }

    /// Adds the chapters of the source that the novel does not have yet, each at its place in the order of the source.
    /// A chapter that the source removed stays, so that its file and the place in it do not go.
    @discardableResult
    public mutating func merge(_ online: [OnlineChapter], fileExtension: String = "html") -> Merged {
        let old = chapters
        let inSource = Set(online.map(\.id))
        var indices: [String: Int] = [:]
        for (index, chapter) in old.enumerated() { if let remote = chapter.remote, indices[remote] == nil { indices[remote] = index } }
        var first = Set<String>()
        let known = online.filter { first.insert($0.id).inserted }.compactMap { indices[$0.id] }
        // When the source changed its order, a place between two old chapters means nothing. The new chapters go to the end.
        let ordered = zip(known, known.dropFirst()).allSatisfy { $0 <= $1 }

        // The new chapters that come before each old chapter. The last list is the end of the novel.
        var before = Array(repeating: [Chapter](), count: old.count + 1)
        var place = ordered ? known.first ?? old.count : old.count
        var seen = Set<String>(), count = old.count
        for chapter in online where seen.insert(chapter.id).inserted {
            if let index = indices[chapter.id] {
                guard ordered else { continue }
                place = index + 1
                // A chapter that the source removed stays next to the chapter before it.
                while place < old.count, !(old[place].remote.map(inSource.contains) ?? false) { place += 1 }
            } else {
                count += 1
                let name = String(format: "chapters/%05d.%@", count, fileExtension)
                before[place].append(Chapter(title: chapter.title, path: name, remote: chapter.id))
            }
        }

        var merged = Merged(added: [], places: [])
        chapters = []
        for (index, new) in before.enumerated() {
            merged.added += chapters.count..<(chapters.count + new.count)
            chapters += new
            guard index < old.count else { continue }
            merged.places.append(chapters.count)
            chapters.append(old[index])
        }
        return merged
    }

    /// The place in the list of the source of the chapter at `place` in the book. The two are not the same number, because
    /// the book keeps the chapters that the source removed. For such a chapter, it is the next chapter that the source has,
    /// or the last one before it.
    public func index(of place: Int, in online: [OnlineChapter]) -> Int? {
        guard chapters.indices.contains(place) else { return nil }
        let indices = Dictionary(online.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        func index(_ chapter: Chapter) -> Int? { chapter.remote.flatMap { indices[$0] } }
        return chapters[place...].lazy.compactMap(index).first ?? chapters[..<place].reversed().lazy.compactMap(index).first
    }

    /// The place in this novel of a chapter of an older copy, such as the copy of an open reader. A merge keeps the path of each chapter.
    public func place(of index: Int, from old: Novel) -> Int? {
        guard old.chapters.indices.contains(index) else { return nil }
        // Two chapters of a file can have the same path, and then their places do not move.
        if chapters.indices.contains(index), chapters[index].path == old.chapters[index].path { return index }
        return chapters.firstIndex { $0.path == old.chapters[index].path }
    }

    /// Writes the novel into the folder of its book, in the place of the novel that is there.
    /// The file of a chapter stays only when the old novel has the same chapter at the same path.
    /// With `sameSource` false, no file stays, because two sources can use the same ID for two chapters.
    public func replace(in folder: URL, sameSource: Bool) throws {
        let manager = FileManager.default
        let files = folder.appendingPathComponent("chapters", isDirectory: true)
        try manager.createDirectory(at: files, withIntermediateDirectories: true)
        let old = sameSource ? (try? Novel.load(from: folder))?.chapters ?? [] : []
        let remotes = Dictionary(old.map { ($0.path, $0.remote) }, uniquingKeysWith: { first, _ in first })
        func name(_ path: String) -> String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }
        let kept = Set(chapters.filter { $0.remote != nil && remotes[$0.path] == $0.remote }.map { name($0.path) })
        for file in try manager.contentsOfDirectory(at: files, includingPropertiesForKeys: nil) where !kept.contains(name(file.path)) {
            try manager.removeItem(at: file)
        }
        try save(to: folder)
    }
}
