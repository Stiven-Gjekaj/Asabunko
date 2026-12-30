import Foundation

/// The text of the sites, in the encoding of a label such as "utf-8", "gbk", or "shift_jis".
extension JSRuntime {
    private static func encoding(_ name: CFStringEncodings) -> CFStringEncoding { CFStringEncoding(name.rawValue) }

    /// The encoding of a label, as the Encoding Standard of the web reads it. It reads the label of an old set as the
    /// larger set that the sites use, such as gb2312 as GB 18030. A label that nobody knows is UTF-8.
    private static func encoding(of label: String) -> CFStringEncoding {
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'"))).lowercased()
        switch name {
        case "gb2312", "gb_2312-80", "gbk", "x-gbk", "chinese", "gb18030": return encoding(.GB_18030_2000)
        case "shift_jis", "shift-jis", "sjis", "x-sjis", "ms_kanji", "windows-31j": return encoding(.dosJapanese)
        case "euc-kr", "ks_c_5601-1987", "ksc5601", "korean", "windows-949": return encoding(.dosKorean)
        case "big5", "big5-hkscs", "cn-big5", "x-x-big5": return encoding(.big5_HKSCS_1999)
        case "iso-8859-1", "latin1", "l1", "ascii", "us-ascii", "windows-1252", "cp1252", "x-cp1252": return CFStringBuiltInEncodings.windowsLatin1.rawValue
        case "utf-16", "utf-16le": return CFStringBuiltInEncodings.UTF16LE.rawValue
        default:
            let found = CFStringConvertIANACharSetNameToEncoding(name as CFString)
            return found == kCFStringEncodingInvalidId ? CFStringBuiltInEncodings.UTF8.rawValue : found
        }
    }

    /// The bytes of a text, with a question mark for a character that the encoding does not have.
    static func encode(_ text: String, label: String) -> Data {
        let native = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding(of: label)))
        return text.data(using: native, allowLossyConversion: true) ?? Data()
    }

    static func decode(_ data: Data, label: String) -> String {
        let encoding = encoding(of: label)
        switch encoding {
        case CFStringBuiltInEncodings.UTF8.rawValue:
            return withoutMark(String(decoding: data, as: UTF8.self))
        case CFStringBuiltInEncodings.UTF16LE.rawValue, CFStringBuiltInEncodings.UTF16BE.rawValue:
            let bytes = [UInt8](data), low = encoding == CFStringBuiltInEncodings.UTF16LE.rawValue ? 0 : 1
            let units = stride(from: 0, to: bytes.count - 1, by: 2).map { UInt16(bytes[$0 + low]) | UInt16(bytes[$0 + 1 - low]) << 8 }
            return withoutMark(String(decoding: units, as: UTF16.self))
        default:
            let native = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding))
            return String(data: data, encoding: native) ?? decodeInParts([UInt8](data), native, wide: isWide(encoding))
        }
    }

    /// The text with no byte order mark at its start. JSON.parse refuses the mark.
    private static func withoutMark(_ text: String) -> String {
        text.unicodeScalars.first == "\u{FEFF}" ? String(text.unicodeScalars.dropFirst()) : text
    }

    /// True for an encoding with characters of two bytes or more.
    private static func isWide(_ encoding: CFStringEncoding) -> Bool {
        [.GB_18030_2000, .dosJapanese, .dosKorean, .big5_HKSCS_1999, .EUC_JP].map(Self.encoding).contains(encoding)
    }

    /// The text of bytes that are not all correct. Only a part with a bad byte needs the slow way.
    /// A line end and "<" start a part, because they are never the second byte of a character.
    private static func decodeInParts(_ bytes: [UInt8], _ encoding: String.Encoding, wide: Bool) -> String {
        var text = ""
        var start = 0
        while start < bytes.count {
            let end = bytes[(start + 1)...].firstIndex { $0 == 0x0A || $0 == 0x3C } ?? bytes.count
            let part = Array(bytes[start..<end])
            text += String(bytes: part, encoding: encoding) ?? decodeByCharacter(part, encoding, wide: wide)
            start = end
        }
        return text
    }

    /// The text one character at a time, with U+FFFD in place of a bad byte.
    private static func decodeByCharacter(_ bytes: [UInt8], _ encoding: String.Encoding, wide: Bool) -> String {
        var text = String.UnicodeScalarView()
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            let lengths = byte < 0x80 ? 0..<0 : 1..<min(wide ? 5 : 2, bytes.count - index + 1)
            if let (length, piece) = lengths.lazy.compactMap({ n in String(bytes: bytes[index..<index + n], encoding: encoding).map { (n, $0) } }).first {
                text.append(contentsOf: piece.unicodeScalars)
                index += length
                continue
            }
            // An encoding of one byte keeps the control codes from 0x80 to 0x9F that it does not use.
            text.append(byte < 0x80 || (!wide && byte < 0xA0) ? Unicode.Scalar(byte) : "\u{FFFD}")
            index += 1
        }
        return String(text)
    }
}
