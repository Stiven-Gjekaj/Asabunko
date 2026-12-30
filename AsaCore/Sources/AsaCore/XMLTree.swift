import Foundation

/// A small tree of an XML document. The names are local names, with no prefix.
/// The keys of the attributes keep their prefix, such as "epub:type", and also have the local name.
public final class XMLElement: @unchecked Sendable {
    public let name: String
    public let attributes: [String: String]
    public internal(set) var children: [XMLElement] = []
    public internal(set) var text = ""
    public weak var parent: XMLElement?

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

    /// The text of this element and of all elements below it, with the spaces made one.
    public var allText: String {
        var parts = [text]
        for child in children { parts.append(child.allText) }
        return parts.joined(separator: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Parses a document. A document of XHTML can use the entities of HTML, such as &nbsp;, which XML does not know.
    /// The parser stops at them, or leaves them out when the document has a DOCTYPE. So they become characters first.
    public static func parse(_ data: Data) -> XMLElement? {
        // The parser gets UTF-8, so the declaration with the encoding of the file goes.
        let text = TextDecoding.decodeMarkup(data)
            .replacingOccurrences(of: #"^\s*<\?xml[^>]*\?>"#, with: "", options: .regularExpression)
        let known = MOBIImporter.replace("&([a-z][a-z0-9]*);", in: text) { match in
            // These are the entities of XML.
            if ["amp", "lt", "gt", "quot", "apos"].contains(match[1]) { return match[0] }
            let value = XHTML.unescape(match[0])
            return value == match[0] ? value : XHTML.escape(value)
        }
        return Builder.parse(Data(known.utf8))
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
            current?.children.append(element)
            if root == nil { root = element }
            current = element
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            current?.text += string
        }

        func parser(_ parser: XMLParser, foundCDATA data: Data) {
            current?.text += String(decoding: data, as: UTF8.self)
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            depth -= 1
            current = current?.parent
        }
    }
}
