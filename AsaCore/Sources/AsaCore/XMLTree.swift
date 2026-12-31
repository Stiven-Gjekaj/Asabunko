import Foundation

/// A small tree of an XML document. The names are local names, with no prefix.
/// The keys of the attributes keep their prefix, such as "epub:type", and also have the local name.
public final class XMLElement: @unchecked Sendable {
    public let name: String
    public let attributes: [String: String]
    public private(set) var children: [XMLElement] = []
    /// The text and the children in the order of the document.
    private var content: [Part] = []
    public weak var parent: XMLElement?

    private enum Part {
        case text(String)
        case child(XMLElement)
    }

    /// The elements of XHTML and FB2 that mark words in a line. The text goes on through them with no space.
    private static let inlineNames: Set<String> = [
        "a", "abbr", "acronym", "b", "bdi", "bdo", "big", "cite", "code", "del", "dfn", "em", "emphasis", "font", "i", "ins",
        "kbd", "mark", "q", "rb", "ruby", "s", "samp", "small", "span", "strike", "strikethrough", "strong", "style", "sub", "sup",
        "time", "tt", "u", "var", "wbr",
    ]

    /// The reading above a word of Japanese or Chinese, and the brackets around it. It is a note and not a part of the line.
    private static let readingNames: Set<String> = ["rt", "rtc", "rp"]

    init(name: String, attributes: [String: String]) {
        self.name = name
        self.attributes = attributes
    }

    public subscript(attribute: String) -> String? { attributes[attribute] }

    /// The first child with the name.
    public func child(_ name: String) -> XMLElement? { children.first { $0.name == name } }

    public func children(_ name: String) -> [XMLElement] { children.filter { $0.name == name } }

    /// Each element below this one with the name, in the order of the document.
    public func descendants(_ name: String) -> [XMLElement] {
        var found: [XMLElement] = []
        for child in children {
            if child.name == name { found.append(child) }
            found += child.descendants(name)
        }
        return found
    }

    /// The text of this element only, without the text of its children.
    public var text: String {
        if content.count == 1, case let .text(text) = content[0] { return text }
        return content.map { if case let .text(text) = $0 { text } else { "" } }.joined()
    }

    /// The text of this element and of all elements below it, in the order of the document, with the spaces made one.
    /// The reading of a word in <ruby> is not in it.
    public var allText: String {
        var text = ""
        addText(to: &text)
        return text.onOneLine
    }

    private func addText(to text: inout String) {
        for part in content {
            switch part {
            case let .text(own): text += own
            case let .child(child):
                if Self.readingNames.contains(child.name) { continue }
                // An element such as a paragraph or a line break is apart from the text around it.
                let space = Self.inlineNames.contains(child.name) ? "" : " "
                text += space
                child.addText(to: &text)
                text += space
            }
        }
    }

    private func add(_ child: XMLElement) {
        children.append(child)
        content.append(.child(child))
    }

    /// The parser gives a long text in many pieces. The old piece leaves the list first, so that no piece makes a copy of it.
    private func add(_ more: String) {
        guard case var .text(text)? = content.last else { return content.append(.text(more)) }
        content.removeLast()
        text += more
        content.append(.text(text))
    }

    /// Parses a document. A document of XHTML can use the entities of HTML, such as &nbsp;, which XML does not know.
    /// The parser stops at them, or leaves them out when the document has a DOCTYPE. So they become characters first.
    public static func parse(_ data: Data) -> XMLElement? {
        // The parser gets UTF-8, so the declaration with the encoding of the file goes.
        let text = TextDecoding.decodeMarkup(data)
            .replacingOccurrences(of: #"^\s*<\?xml[^>]*\?>"#, with: "", options: .regularExpression)
        let own = ownEntities(of: text)
        let known = MOBIImporter.replace("&([a-z][a-z0-9._-]*);", in: text) { match in
            // These are the entities of XML.
            if ["amp", "lt", "gt", "quot", "apos"].contains(match[1]) { return match[0] }
            let value = own[match[1]] ?? XHTML.unescape(match[0])
            return value == match[0] ? value : XHTML.escape(value)
        }
        return Builder.parse(Data(known.utf8))
    }

    /// The short texts that the DOCTYPE of the document gives a name. The parser leaves them out.
    /// A long text, or one with an element or with another entity, does not become a character here.
    private static func ownEntities(of text: String) -> [String: String] {
        guard let start = text.range(of: "<!DOCTYPE"), let end = text.range(of: "]>", range: start.upperBound..<text.endIndex) else { return [:] }
        var found: [String: String] = [:]
        let pattern = #/<!ENTITY\s+([A-Za-z][A-Za-z0-9._\-]*)\s+(?:"([^"<%]{0,200})"|'([^'<%]{0,200})')\s*>/#
        for match in text[start.upperBound..<end.lowerBound].matches(of: pattern) {
            let value = XHTML.unescape(String(match.2 ?? match.3 ?? ""))
            // The first definition of a name wins.
            guard found[String(match.1)] == nil, value.firstMatch(of: #/&[A-Za-z]/#) == nil else { continue }
            found[String(match.1)] = value
        }
        return found
    }

    private final class Builder: NSObject, XMLParserDelegate {
        /// The code that reads a tree calls itself for each level, so a very deep document can fill the stack.
        static let maximumDepth = 200
        var root: XMLElement?
        var current: XMLElement?
        var depth = 0

        static func parse(_ data: Data) -> XMLElement? {
            let builder = Builder()
            let parser = XMLParser(data: data)
            parser.shouldProcessNamespaces = true
            parser.shouldResolveExternalEntities = false
            parser.delegate = builder
            guard parser.parse() else { return nil }
            return builder.root
        }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            depth += 1
            guard depth <= Self.maximumDepth else { return parser.abortParsing() }
            var all = attributes
            for (key, value) in attributes {
                if let colon = key.firstIndex(of: ":") { all[String(key[key.index(after: colon)...])] = all[String(key[key.index(after: colon)...])] ?? value }
            }
            let element = XMLElement(name: name, attributes: all)
            element.parent = current
            current?.add(element)
            if root == nil { root = element }
            current = element
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            current?.add(string)
        }

        func parser(_ parser: XMLParser, foundCDATA data: Data) {
            current?.add(String(decoding: data, as: UTF8.self))
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            depth -= 1
            current = current?.parent
        }
    }
}
