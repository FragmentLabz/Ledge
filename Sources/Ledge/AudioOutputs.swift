import CoreAudio
import Foundation

/// A speaker, pair of headphones, AirPlay target... anything sound can come out of.
struct OutputDevice: Identifiable, Equatable {
    let id: AudioObjectID
    let name: String
    let transport: UInt32

    /// An icon that matches what the device is.
    var symbol: String {
        let lower = name.lowercased()
        switch transport {
        case UInt32(kAudioDeviceTransportTypeBluetooth), UInt32(kAudioDeviceTransportTypeBluetoothLE):
            if lower.contains("airpods max") { return "airpodsmax" }
            if lower.contains("airpods pro") { return "airpodspro" }
            if lower.contains("airpods") { return "airpods" }
            if lower.contains("speaker") || lower.contains("boom") || lower.contains("jbl") { return "hifispeaker.fill" }
            return "headphones"
        case UInt32(kAudioDeviceTransportTypeAirPlay):
            return "airplayaudio"
        case UInt32(kAudioDeviceTransportTypeHDMI), UInt32(kAudioDeviceTransportTypeDisplayPort):
            return "tv"
        case UInt32(kAudioDeviceTransportTypeUSB):
            return lower.contains("headset") || lower.contains("headphone") ? "headphones" : "hifispeaker.fill"
        case UInt32(kAudioDeviceTransportTypeBuiltIn):
            return lower.contains("headphone") ? "headphones" : "laptopcomputer"
        default:
            return "speaker.wave.2.fill"
        }
    }

    /// A short name that fits under an icon: "MacBook Pro Speakers" -> "MacBook Pro".
    var shortName: String {
        name.replacingOccurrences(of: " Speakers", with: "")
            .replacingOccurrences(of: " Speaker", with: "")
    }
}

/// Lists sound outputs and switches between them, through Core Audio
/// (the same place the Sound menu in Control Centre gets them from).
enum AudioOutputs {
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private static func address(_ selector: AudioObjectPropertySelector,
                                scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    /// Every device you can play sound through.
    static func list() -> [OutputDevice] {
        var where_ = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &where_, 0, nil, &size) == 0 else { return [] }

        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &where_, 0, nil, &size, &ids) == 0 else { return [] }

        return ids.compactMap { id in
            guard hasOutput(id), let name = name(of: id) else { return nil }
            let transport = transportType(of: id)
            // Skip "aggregate" devices: behind-the-scenes combinations (like our own visualiser's).
            if transport == UInt32(kAudioDeviceTransportTypeAggregate) { return nil }
            return OutputDevice(id: id, name: name, transport: transport)
        }
    }

    /// The device sound is coming out of right now.
    static func current() -> AudioObjectID? {
        var where_ = address(kAudioHardwarePropertyDefaultOutputDevice)
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &where_, 0, nil, &size, &id) == 0 else { return nil }
        return id
    }

    /// Send sound (and alert sounds) to `device`.
    static func select(_ device: AudioObjectID) {
        var id = device
        let size = UInt32(MemoryLayout<AudioObjectID>.size)
        for selector in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice] {
            var where_ = address(selector)
            _ = AudioObjectSetPropertyData(system, &where_, 0, nil, size, &id)
        }
    }

    // MARK: Device details

    private static func hasOutput(_ id: AudioObjectID) -> Bool {
        var where_ = address(kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeOutput)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &where_, 0, nil, &size) == 0 && size > 0
    }

    private static func name(of id: AudioObjectID) -> String? {
        var where_ = address(kAudioObjectPropertyName)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &where_, 0, nil, &size, &name) == 0, let name else { return nil }
        return name.takeRetainedValue() as String
    }

    private static func transportType(of id: AudioObjectID) -> UInt32 {
        var where_ = address(kAudioDevicePropertyTransportType)
        var type: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        _ = AudioObjectGetPropertyData(id, &where_, 0, nil, &size, &type)
        return type
    }
}
