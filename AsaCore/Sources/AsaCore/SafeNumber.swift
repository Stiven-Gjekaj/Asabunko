import Foundation

extension BinaryFloatingPoint where Self: LosslessStringConvertible {
    /// The number as text, with no fraction when it has none: "12" for 12.0 and "12.5" for 12.5.
    /// A source or a title can give a number that no Int can hold. Its text is then the text of the number itself.
    public var plainText: String { Int(exactly: self).map(String.init) ?? String(self) }
}
