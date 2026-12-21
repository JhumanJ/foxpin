import CoreAudio
import Testing

@testable import FoxpinAudio

struct MicrophoneInputsTests {
    private let builtIn = InputDevices.Device(deviceID: 11, input: .init(id: "builtin", name: "Micro"))
    private let usb = InputDevices.Device(deviceID: 20, input: .init(id: "usb", name: "Micro"))

    @Test func defaultFollowsSystemWithoutChangingAnyDevice() throws {
        let first = InputDevices(devices: [usb, builtIn], defaultID: builtIn.deviceID)
        let route = try first.resolve(nil)
        #expect(route.deviceID == builtIn.deviceID)
        #expect(MicrophoneInputs(first).defaultUID == "builtin")
        try route.configure(set: { _ in Issue.record("Unexpected route change") }, read: { 0 })

        let second = InputDevices(devices: [builtIn, usb], defaultID: usb.deviceID)
        #expect(!route.matches(second, actualID: builtIn.deviceID))
        #expect(try second.resolve(route.selection).deviceID == usb.deviceID)
        #expect(MicrophoneInputs(second).defaultUID == "usb")
        #expect(MicrophoneInputs(first).devices == MicrophoneInputs(second).devices)
    }

    @Test func explicitChoiceIgnoresNameAndDefaultChanges() throws {
        let first = InputDevices(devices: [builtIn, usb], defaultID: usb.deviceID)
        let route = try first.resolve("usb")
        var assigned: AudioDeviceID?
        try route.configure(set: { assigned = $0 }, read: { assigned ?? 0 })
        #expect(assigned == usb.deviceID)
        let updated = InputDevices(devices: [usb, builtIn], defaultID: builtIn.deviceID)
        #expect(route.matches(updated, actualID: usb.deviceID))
        #expect(!route.matches(updated, actualID: builtIn.deviceID))
        #expect(try updated.resolve(route.selection) == route)
    }

    @Test func unavailableUnitOrIgnoredAssignmentStopsSetup() throws {
        let route = try InputDevices(devices: [builtIn, usb], defaultID: builtIn.deviceID).resolve("usb")
        #expect(throws: MicrophoneInputError.unavailable) {
            try route.configure(set: { _ in }, read: { builtIn.deviceID })
        }
        struct DeviceError: Error {}
        #expect(throws: MicrophoneInputError.unavailable) {
            try route.configure(set: { _ in throw DeviceError() }, read: { usb.deviceID })
        }
    }

    @Test func disconnectAndReconnectResolveByUIDInsteadOfReusingHardwareID() throws {
        let route = try InputDevices(devices: [builtIn, usb], defaultID: builtIn.deviceID).resolve("usb")
        let replacement = InputDevices.Device(deviceID: usb.deviceID, input: .init(id: "other", name: "Micro"))
        let disconnected = InputDevices(devices: [builtIn, replacement], defaultID: builtIn.deviceID)
        #expect(!route.matches(disconnected, actualID: usb.deviceID))
        #expect(throws: MicrophoneInputError.unavailable) { try disconnected.resolve(route.selection) }
        let reconnected = InputDevices.Device(deviceID: 34, input: usb.input)
        let updated = InputDevices(devices: [replacement, reconnected], defaultID: replacement.deviceID)
        #expect(!route.matches(updated, actualID: usb.deviceID))
        let retry = try updated.resolve(route.selection)
        #expect(retry.deviceID == 34 && retry.selection == "usb")
        #expect(retry.matches(updated, actualID: 34))
    }

    @Test func noDefaultDoesNotPickAnArbitraryDevice() throws {
        let none = InputDevices(devices: [], defaultID: nil)
        #expect(MicrophoneInputs(none).devices.isEmpty)
        #expect(throws: MicrophoneInputError.unavailable) { try none.resolve(nil) }
        let stale = InputDevices(devices: [usb], defaultID: builtIn.deviceID)
        #expect(MicrophoneInputs(stale).defaultUID == nil)
        #expect(throws: MicrophoneInputError.unavailable) { try stale.resolve(nil) }
        #expect(try stale.resolve("usb").deviceID == usb.deviceID)
    }
}
