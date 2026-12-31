import Foundation

/// Chooses the sources of a list that the app installs with no question.
public enum SourceLanguages {
    /// Codes of sources for all languages.
    private static let everyLanguage: Set<String> = ["", "multi", "all", "global", "international"]

    /// True when the source is in one of the languages, such as "en" or "en-US", or in all languages.
    /// A list can give a code, such as "en", or a name, such as "English".
    public static func matches(_ language: String, preferred: [String]) -> Bool {
        let value = language.trimmingCharacters(in: .whitespaces).lowercased()
        if everyLanguage.contains(value) { return true }
        let codes = Set(preferred.map { code(of: $0) })
        if codes.contains(code(of: value)) { return true }
        let english = Locale(identifier: "en")
        return codes.contains { english.localizedString(forLanguageCode: $0)?.lowercased() == value }
    }

    /// The sources to install: in the languages, and not for adults when `adult` is false.
    public static func pick(_ sources: [SourceInfo], preferred: [String], adult: Bool) -> [SourceInfo] {
        sources.filter { (adult || !$0.adult) && matches($0.language, preferred: preferred) }
    }

    /// The changes to the sources of one list after a save of the source list.
    public struct Plan {
        public var install: [SourceInfo]
        /// The new versions of installed sources.
        public var update: [SourceInfo]
        public var remove: Set<String>
    }

    /// The app installs the English sources that are not on the device yet, and removes the installed sources that
    /// left the list. An installed source gets the version of the list when it has a different one, in each language.
    /// The list decides, because not each version has numbers, and a list can take back a version that does not work.
    /// The other installed sources stay as they are, so a save does not download them again.
    public static func sync(_ available: [SourceInfo], installed: [SourceInfo], adult: Bool) -> Plan {
        let versions = Dictionary(installed.map { ($0.id, $0.version) }, uniquingKeysWith: { a, _ in a })
        let install = pick(available, preferred: ["en"], adult: adult).filter { versions[$0.id] == nil }
        let update = available.filter { info in versions[info.id].map { $0 != info.version } ?? false }
        // A list with no sources is most likely a fault of its server, and a source that goes takes its settings with it.
        let remove = available.isEmpty ? [] : Set(versions.keys).subtracting(available.map(\.id))
        return Plan(install: install, update: update, remove: remove)
    }

    /// "en" from "en-US" or "en_GB".
    private static func code(of language: String) -> String {
        String(language.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? "")
    }
}
