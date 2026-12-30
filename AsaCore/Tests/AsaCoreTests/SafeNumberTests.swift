import Testing
@testable import AsaCore

@Suite struct SafeNumberTests {
    @Test func writesANumberWithNoFractionAsAnInteger() {
        #expect([12, 12.5, 0, -3].map(\Double.plainText) == ["12", "12.5", "0", "-3"])
        #expect(Float(7).plainText == "7")
    }

    @Test func writesANumberThatNoIntegerCanHold() {
        #expect([1e20, -.infinity].map(\Double.plainText) == ["1e+20", "-inf"])
        #expect(Double.nan.plainText == "nan")
    }
}
