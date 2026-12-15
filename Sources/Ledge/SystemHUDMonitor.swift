import AppKit
import AudioToolbox
import CoreAudio
import CoreGraphics
import Foundation

/// Notices when the volume or screen brightness changes, so the island can show a level bar.
///
/// Volume: Core Audio tells us the moment it changes (a "property listener"), so
/// there's no checking at all until you press a key.
/// Brightness: there's no public "brightness changed" message, so we check 5 times
/// a second. That's one tiny function call, with some timing slack so macOS can
/// combine the wake-ups with others.
final class SystemHUDMonitor {
    var onVolume: ((Float, Bool) -> Void)?   // level 0...1, muted
    var onBrightness: ((Float) -> Void)?     // level 0...1
    /// Sound output switched (e.g. AirPods connected) - a good moment to check headphone battery.
    var onOutputDeviceChanged: (() -> Void)?

    private let unknown = AudioObjectID(kAudioObjectUnknown)
    private var listenedDevice = AudioObjectID(kAudioObjectUnknown)
    private var lastVolume: Float?
    private var lastMuted: Bool?
    private var lastBrightness: Float?
    private var brightnessTimer: Timer?
    private let display = SystemHUDMonitor.builtInDisplay()

    /// The same block has to be used to add and remove a listener, so we keep it.
    private lazy var volumeListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        self?.volumeMaybeChanged()
    }

    func start() {
        // When your sound output changes (speakers -> AirPods), move our listener to it.
        var defaultDevice = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        _ = AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultDevice, .main) { [weak self] _, _ in
            self?.attachToDefaultDevice()
        }
        attachToDefaultDevice()

        if Self.getBrightness != nil {
            startBrightnessChecks()
            // No point checking while the screen is off (lid closed, display asleep).
            let workspace = NSWorkspace.shared.notificationCenter
            sleepObservers = [
                workspace.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                    self?.brightnessTimer?.invalidate()
                    self?.brightnessTimer = nil
                },
                workspace.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                    self?.startBrightnessChecks()
                },
            ]
        }
    }

    private var sleepObservers: [NSObjectProtocol] = []

    private func startBrightnessChecks() {
        brightnessTimer?.invalidate()
        lastBrightness = readBrightness()
        brightnessTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            self?.checkBrightness()
        }
        brightnessTimer?.tolerance = 0.05
    }

    // MARK: Volume (Core Audio listeners)

    /// Everything that counts as "the volume": the main volume, mute, and the left/right channels
    /// (some devices only report per-channel changes).
    private var volumeAddresses: [AudioObjectPropertyAddress] {
        var list = [
            AudioObjectPropertyAddress(
                mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            ),
        ]
        for channel: UInt32 in [1, 2] {
            list.append(AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: channel
            ))
        }
        return list
    }

    private func attachToDefaultDevice() {
        if listenedDevice != unknown {
            for var address in volumeAddresses {
                _ = AudioObjectRemovePropertyListenerBlock(listenedDevice, &address, .main, volumeListener)
            }
        }

        guard let device = defaultOutputDevice() else {
            listenedDevice = unknown
            return
        }
        listenedDevice = device
        for var address in volumeAddresses {
            // Fails harmlessly for properties a device doesn't have.
            _ = AudioObjectAddPropertyListenerBlock(device, &address, .main, volumeListener)
        }

        // Remember the new device's volume without flashing - switching to AirPods
        // isn't you pressing a volume key.
        if let reading = readVolume(device) {
            lastVolume = reading.volume
            lastMuted = reading.muted
        }
        onOutputDeviceChanged?()
    }

    private func volumeMaybeChanged() {
        guard listenedDevice != unknown, let reading = readVolume(listenedDevice) else { return }
        // Several listeners can fire for one key press; only flash if something really changed.
        if let lastVolume, let lastMuted, abs(reading.volume - lastVolume) > 0.001 || reading.muted != lastMuted {
            onVolume?(reading.volume, reading.muted)
        }
        lastVolume = reading.volume
        lastMuted = reading.muted
    }

    private func defaultOutputDevice() -> AudioObjectID? {
        var device = unknown
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == 0,
              device != unknown else {
            return nil
        }
        return device
    }

    private func readVolume(_ device: AudioObjectID) -> (volume: Float, muted: Bool)? {
        // The same "main volume" the volume keys change.
        var volume: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &volume) == 0 else {
            return nil // e.g. HDMI outputs have no volume control
        }

        var muted: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        address.mSelector = kAudioDevicePropertyMute
        let hasMute = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &muted) == 0

        return (volume, hasMute && muted != 0)
    }

    // MARK: Brightness (private DisplayServices framework)

    private func checkBrightness() {
        guard let brightness = readBrightness() else { return }
        // Auto-brightness changes the screen in tiny slow steps; brightness keys
        // make bigger jumps. Only react to the big jumps.
        if let lastBrightness, abs(brightness - lastBrightness) > 0.02 {
            onBrightness?(brightness)
        }
        lastBrightness = brightness
    }

    /// Apple doesn't offer a public way to read the built-in screen's brightness,
    /// so we load the private function macOS itself uses. If it ever disappears,
    /// this is nil and brightness pop-ups are skipped.
    private typealias GetBrightnessFunction = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32

    private static let getBrightness: GetBrightnessFunction? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let symbol = dlsym(handle, "DisplayServicesGetBrightness") else {
            return nil
        }
        return unsafeBitCast(symbol, to: GetBrightnessFunction.self)
    }()

    private func readBrightness() -> Float? {
        guard let getBrightness = Self.getBrightness else { return nil }
        var value: Float = 0
        guard getBrightness(display, &value) == 0 else { return nil }
        return value
    }

    private static func builtInDisplay() -> CGDirectDisplayID {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        return ids.first(where: { CGDisplayIsBuiltin($0) != 0 }) ?? CGMainDisplayID()
    }
}
