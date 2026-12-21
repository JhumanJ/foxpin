import CoreAudio
import Foundation

package struct MicrophoneInput: Identifiable, Equatable, Sendable {
    package let id: String
    package let name: String

    package init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

package enum MicrophoneInputError: Error { case unavailable }

package struct MicrophoneInputs: Equatable, Sendable {
    package let devices: [MicrophoneInput]
    package let defaultUID: String?

    package init(devices: [MicrophoneInput], defaultUID: String?) {
        self.devices = devices
        self.defaultUID = defaultUID
    }

    /// Reading HAL metadata does not open an input stream.
    package static func current() -> Self {
        Self(.current())
    }

    init(_ inputs: InputDevices) {
        self.init(
            devices: inputs.devices.map(\.input).sorted {
                let order = $0.name.localizedStandardCompare($1.name)
                return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
            },
            defaultUID: inputs.devices.first { $0.deviceID == inputs.defaultID }?.input.id)
    }

    package static func observeChanges(_ changed: @escaping @MainActor () -> Void) -> MicrophoneInputObservation {
        MicrophoneInputObservation(changed)
    }
}

/// Keep this token while the device picker or a recording is active.
package final class MicrophoneInputObservation {
    private let system = AudioObjectID(kAudioObjectSystemObject)
    private let listener: AudioObjectPropertyListenerBlock
    private var properties = [AudioObjectPropertyAddress]()

    fileprivate init(_ changed: @escaping @MainActor () -> Void) {
        listener = { _, _ in Task { @MainActor in changed() } }
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice] {
            var property = AudioObjectPropertyAddress(
                mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            if AudioObjectAddPropertyListenerBlock(system, &property, .main, listener) == noErr {
                properties.append(property)
            }
        }
    }

    deinit {
        for var property in properties {
            AudioObjectRemovePropertyListenerBlock(system, &property, .main, listener)
        }
    }
}

/// A Core Audio object ID is valid only for this connection. The preference is the persistent UID.
struct InputDevices {
    struct Device: Equatable {
        let deviceID: AudioDeviceID
        let input: MicrophoneInput
    }
    let devices: [Device]
    let defaultID: AudioDeviceID?

    struct Route: Equatable {
        let selection: String?
        let deviceID: AudioDeviceID

        /// A nil selection leaves AVAudioEngine in its native system-default mode.
        func configure(set: (AudioDeviceID) throws -> Void, read: () -> AudioDeviceID) throws {
            guard selection != nil else { return }
            do { try set(deviceID) } catch { throw MicrophoneInputError.unavailable }
            guard read() == deviceID else { throw MicrophoneInputError.unavailable }
        }

        func matches(_ devices: InputDevices, actualID: AudioDeviceID) -> Bool {
            (selection == nil || deviceID == actualID) && (try? devices.resolve(selection)) == self
        }
    }

    func resolve(_ uid: String?) throws -> Route {
        guard
            let device = devices.first(where: { device in
                if let uid { return device.input.id == uid }
                return device.deviceID == defaultID
            })
        else { throw MicrophoneInputError.unavailable }
        return Route(selection: uid, deviceID: device.deviceID)
    }

    static func current() -> Self {
        let system = AudioObjectID(kAudioObjectSystemObject)
        let devices = ids(system).compactMap { id -> Device? in
            guard id != kAudioObjectUnknown, number(id, kAudioDevicePropertyDeviceIsAlive) == 1,
                hasInput(id),
                let uid = string(id, kAudioDevicePropertyDeviceUID), !uid.isEmpty,
                let name = string(id, kAudioObjectPropertyName), !name.isEmpty
            else { return nil }
            return Device(deviceID: id, input: MicrophoneInput(id: uid, name: name))
        }
        return Self(devices: devices, defaultID: number(system, kAudioHardwarePropertyDefaultInputDevice))
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private static func number(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var property = address(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout.size(ofValue: value))
        guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var property = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue: value))
        guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    private static func ids(_ system: AudioObjectID) -> [AudioDeviceID] {
        var property = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        let stride = UInt32(MemoryLayout<AudioDeviceID>.stride)
        guard AudioObjectGetPropertyDataSize(system, &property, 0, nil, &size) == noErr, size >= stride,
            size.isMultiple(of: stride)
        else { return [] }
        var values = [AudioDeviceID](repeating: 0, count: Int(size / stride))
        guard AudioObjectGetPropertyData(system, &property, 0, nil, &size, &values) == noErr else { return [] }
        return Array(values.prefix(Int(size / stride)))
    }

    private static func hasInput(_ device: AudioDeviceID) -> Bool {
        var property = address(kAudioDevicePropertyStreamConfiguration)
        property.mScope = kAudioDevicePropertyScopeInput
        var size: UInt32 = 0
        let minimum = MemoryLayout<AudioBufferList>.size
        guard AudioObjectGetPropertyDataSize(device, &property, 0, nil, &size) == noErr,
            size >= minimum, size <= 1_048_576
        else { return false }
        let storage = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { storage.deallocate() }
        guard AudioObjectGetPropertyData(device, &property, 0, nil, &size, storage) == noErr,
            size >= minimum
        else { return false }
        let list = storage.assumingMemoryBound(to: AudioBufferList.self)
        guard list.pointee.mNumberBuffers <= 1 + (Int(size) - minimum) / MemoryLayout<AudioBuffer>.stride
        else { return false }
        return UnsafeMutableAudioBufferListPointer(list).contains { $0.mNumberChannels > 0 }
    }
}
