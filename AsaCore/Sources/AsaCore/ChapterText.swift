import Foundation
import SwiftSoup

/// The text of a chapter as the page shows it.
public enum ChapterText {
    /// These tags start or end a line of the page. The other tags are in a line, so "<b>W</b>onder" is one word.
    private static let blocks: Set<String> = [
        "address", "article", "aside", "blockquote", "body", "br", "caption", "dd", "div", "dl", "dt", "fieldset", "figcaption", "figure",
        "footer", "h1", "h2", "h3", "h4", "h5", "h6", "header", "hr", "img", "li", "main", "nav", "ol", "p", "pre", "section", "table",
        "td", "th", "tr", "ul",
    ]
    /// The page does not show the text of these tags.
    private static let hidden: Set<String> = ["head", "script", "style"]

    public static func plain(_ html: String) -> String {
        let bytes = Array(html.utf8)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        var at = 0

        func find(_ text: String, from start: Int) -> Int? {
            let wanted = Array(text.utf8)
            guard bytes.count >= wanted.count else { return nil }
            var index = start
            while index <= bytes.count - wanted.count {
                // The search is for a tag, so a large letter is the same as a small one.
                if wanted.indices.allSatisfy({ lower(bytes[index + $0]) == wanted[$0] }) { return index }
                index += 1
            }
            return nil
        }
        func space() { if let last = out.last, last != 0x20 { out.append(0x20) } }

        while at < bytes.count {
            let byte = bytes[at]
            // A "<" starts a tag only before a letter, "/", "!", or "?". In "I <3 you", it is a part of the text.
            let next = at + 1 < bytes.count ? bytes[at + 1] : 0x20
            if byte != 0x3C || !(isLetter(next) || [0x2F, 0x21, 0x3F].contains(next)) {
                if byte == 0x20 || (0x09...0x0D).contains(byte) { space() } else { out.append(byte) }
                at += 1
                continue
            }
            if bytes[at...].starts(with: Array("<!--".utf8)) {
                at = find("-->", from: at + 4).map { $0 + 3 } ?? bytes.count
                continue
            }
            var index = at + 1
            let closes = index < bytes.count && bytes[index] == 0x2F
            if closes { index += 1 }
            let start = index
            while index < bytes.count, isLetterOrDigit(bytes[index]) { index += 1 }
            let name = String(decoding: bytes[start..<index].map(lower), as: UTF8.self)
            // A ">" in the value of an attribute does not end the tag.
            var quote: UInt8?
            while index < bytes.count, quote != nil || bytes[index] != 0x3E {
                if let open = quote { if bytes[index] == open { quote = nil } } else if !name.isEmpty, bytes[index] == 0x22 || bytes[index] == 0x27 { quote = bytes[index] }
                index += 1
            }
            let empty = index > at && index <= bytes.count && bytes[index - 1] == 0x2F
            at = min(index + 1, bytes.count)
            if blocks.contains(name) { space() }
            if hidden.contains(name), !closes, !empty { at = find("</" + name, from: at) ?? bytes.count }
        }
        var text = String(decoding: out, as: UTF8.self)
        if text.contains("&") { text = (try? Entities.unescape(text)) ?? text }
        return text.replacingOccurrences(of: "\u{A0}", with: " ").replacingOccurrences(of: "\u{AD}", with: "").trimmingCharacters(in: .whitespaces)
    }

    private static func lower(_ byte: UInt8) -> UInt8 { (0x41...0x5A).contains(byte) ? byte + 0x20 : byte }
    private static func isLetter(_ byte: UInt8) -> Bool { (0x61...0x7A).contains(lower(byte)) }
    private static func isLetterOrDigit(_ byte: UInt8) -> Bool { (0x30...0x39).contains(byte) || isLetter(byte) }
}
