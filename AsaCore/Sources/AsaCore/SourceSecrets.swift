import Foundation

/// The place of the secret values of one source, as one text. The app gives an entry of the Keychain.
public struct SourceSecrets: Sendable {
    let read: @Sendable () -> String?
    let write: @Sendable (String?) -> Void

    public init(read: @escaping @Sendable () -> String?, write: @escaping @Sendable (String?) -> Void) {
        self.read = read
        self.write = write
    }

    /// The same values in memory. A change of the copy does not go to the device.
    public func copy() -> SourceSecrets {
        let box = Box(read())
        return SourceSecrets(read: { box.value }, write: { box.value = $0 })
    }

    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var text: String?
        init(_ text: String?) { self.text = text }
        var value: String? {
            get { lock.withLock { text } }
            set { lock.withLock { text = newValue } }
        }
    }
}

/// The secret values of one source. They stay in the secrets of the device.
/// The file of an older version can have some of them, and these stay there only until the secrets have them.
struct SecretValues<Value: Codable & Equatable> {
    private var values: [String: Value] = [:]
    /// True when the values have what the device keeps. A read can fail one time, and a save must not write over the secrets that it did not show.
    private var known = false
    /// The values that must stay in the file, because the device refused them.
    private(set) var left: [String: Value]
    private let secrets: SourceSecrets?

    /// `old` are the secret values in the file of an older version.
    init(_ secrets: SourceSecrets?, old: [String: Value]) {
        self.secrets = secrets
        left = old
        load()
        if !old.isEmpty {
            load()
            values.merge(old) { _, old in old }
            save()
        }
    }

    subscript(key: String) -> Value? {
        get { values[key] }
        set {
            load()
            values[key] = newValue
            save()
        }
    }

    var all: [String: Value] { values }

    /// Adds a value that was in the file until now.
    mutating func move(_ value: Value, for key: String) {
        load()
        values[key] = value
        left[key] = value
        save()
    }

    /// Reads the secrets of the device until one read gives them. A value that is here already is newer.
    private mutating func load() {
        guard !known, let kept = secrets?.read().flatMap({ try? JSONDecoder().decode([String: Value].self, from: Data($0.utf8)) }) else { return }
        values.merge(kept) { value, _ in value }
        known = true
    }

    /// Puts the values into the secrets. A value of the file goes only when the secrets have it, so that no sign-in is lost.
    private mutating func save() {
        let text = values.isEmpty ? nil : (try? JSONEncoder().encode(values)).map { String(decoding: $0, as: UTF8.self) }
        secrets?.write(text)
        let moved = secrets != nil && secrets?.read() == text
        if moved { known = true }
        left = moved ? [:] : values.filter { left[$0.key] != nil }
    }
}
