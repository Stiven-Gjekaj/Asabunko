import Testing
@testable import AsaCore

@Suite struct SourceSecretsTests {
    @Test func aCopyHasTheValuesAndChangesNothingOnTheDevice() {
        let box = SecretBox()
        box.secrets.write("tea")
        let copy = box.secrets.copy()
        #expect(copy.read() == "tea")
        copy.write("milk")
        #expect(copy.read() == "milk")
        #expect(box.value == "tea")
        copy.write(nil)
        #expect(copy.read() == nil)
        #expect(box.value == "tea")
    }
}
