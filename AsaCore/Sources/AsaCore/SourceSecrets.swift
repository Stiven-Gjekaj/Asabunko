/// The place of the secret values of one source, as one text. The app gives an entry of the Keychain.
public struct SourceSecrets: Sendable {
    let read: @Sendable () -> String?
    let write: @Sendable (String?) -> Void

    public init(read: @escaping @Sendable () -> String?, write: @escaping @Sendable (String?) -> Void) {
        self.read = read
        self.write = write
    }
}
