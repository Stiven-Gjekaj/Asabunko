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

    /// A device can fail to open a secret one time, such as before the first unlock.
    @Test func aSecretThatTheDeviceCannotReadAtFirstStays() {
        let box = SecretBox()
        box.secrets.write(#"{"password":"tea"}"#)
        box.busy = true
        var values = SecretValues<String>(box.secrets, old: [:])
        #expect(values["password"] == nil)
        box.busy = false
        values["session"] = "1"
        #expect(SecretValues<String>(box.secrets, old: [:]).all == ["password": "tea", "session": "1"])
        values["password"] = nil
        #expect(SecretValues<String>(box.secrets, old: [:]).all == ["session": "1"])
    }

    @Test func aSecretThatTheSourceRemovesDoesNotComeBackFromALateRead() {
        let box = SecretBox()
        box.secrets.write(#"{"password":"tea","session":"1"}"#)
        box.busy = true
        var values = SecretValues<String>(box.secrets, old: [:])
        box.busy = false
        values["password"] = nil
        #expect(SecretValues<String>(box.secrets, old: [:]).all == ["session": "1"])
    }
}
