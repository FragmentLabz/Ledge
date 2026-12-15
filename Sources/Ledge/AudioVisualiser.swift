import CoreAudio
import Foundation
import Observation

/// Listens to what your Mac is playing and turns it into 4 bar heights (0...1):
/// bass, low-mids, high-mids, treble.
///
/// How: a Core Audio "process tap" (macOS 14.2+) copies the sound going to your
/// speakers. We attach it to a private, invisible "aggregate device" so we can read
/// it, and Core Audio hands us chunks of samples about 100 times a second.
///
/// The first time, macOS asks for "System Audio Recording" permission. If you say
/// no, we just get silence and the bars fall back to the fake animation.
@Observable
final class AudioVisualiser {
    var levels: [Float] = [0, 0, 0, 0]
    /// True while real sound is coming through. False = use the fake animation.
    var hasSignal = false

    /// Needs a real .app (with the permission message in Info.plist).
    /// Under `swift run` macOS would refuse, so we don't even try.
    var isAvailable: Bool { Bundle.main.bundleIdentifier != nil }

    @ObservationIgnored private var tapID = AudioObjectID(kAudioObjectUnknown)
    @ObservationIgnored private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    @ObservationIgnored private var procID: AudioDeviceIOProcID?
    @ObservationIgnored private var running = false
    private let queue = DispatchQueue(label: "island.audio")

    func start() {
        guard isAvailable, !running else { return }
        do {
            try startTap()
            running = true
        } catch {
            print("Visualiser couldn't start: \(error)")
            stopTap()
        }
    }

    func stop() {
        guard running else { return }
        stopTap()
        running = false
        levels = [0, 0, 0, 0]
        hasSignal = false
    }

    // MARK: Core Audio setup

    private func startTap() throws {
        // 1. A tap on everything going to the speakers (excluding no apps).
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        try check(AudioHardwareCreateProcessTap(description, &tapID), "create tap")

        // 2. What format the sound arrives in (we mostly need the sample rate).
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        try check(AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &format), "read tap format")

        // 3. A private aggregate device that contains the tap, clocked by your speakers.
        let outputUID = try defaultOutputUID()
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Ledge Visualiser",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapDriftCompensationKey: true,
                kAudioSubTapUIDKey: description.uuid.uuidString,
            ]],
        ]
        try check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID), "create aggregate device")

        // Ask for bigger chunks of audio: 2048 samples is ~43 ms, so the callback runs
        // ~23 times a second instead of ~100. Plenty for 4 bars, and far fewer wake-ups.
        var frames: UInt32 = 2048
        var bufferAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyBufferFrameSize,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        _ = AudioObjectSetPropertyData(aggregateID, &bufferAddress, 0, nil, UInt32(MemoryLayout<UInt32>.size), &frames)

        // 4. A callback that receives the samples on our background queue.
        let analyser = BandAnalyser(sampleRate: Float(format.mSampleRate))
        let publish: ([Float], Bool) -> Void = { [weak self] levels, signal in
            DispatchQueue.main.async {
                guard let self else { return }
                self.levels = levels
                // Setting it, even to the same value, makes SwiftUI re-check the views that use it.
                if self.hasSignal != signal { self.hasSignal = signal }
            }
        }
        let status = AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, queue) { _, inputData, _, _, _ in
            let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inputData))
            guard let buffer = buffers.first, let data = buffer.mData else { return }
            let channels = Int(max(buffer.mNumberChannels, 1))
            let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
            let samples = UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: count)
            if let result = analyser.process(samples, channels: channels) {
                publish(result.levels, result.hasSignal)
            }
        }
        try check(status, "create audio callback")

        // 5. Go.
        try check(AudioDeviceStart(aggregateID, procID), "start listening")
    }

    private func stopTap() {
        let unknown = AudioObjectID(kAudioObjectUnknown)
        if aggregateID != unknown {
            if let procID {
                _ = AudioDeviceStop(aggregateID, procID)
                _ = AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            _ = AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        if tapID != unknown {
            _ = AudioHardwareDestroyProcessTap(tapID)
        }
        procID = nil
        aggregateID = unknown
        tapID = unknown
    }

    /// The ID string of whatever your sound is currently coming out of (speakers, AirPods...).
    private func defaultOutputUID() throws -> String {
        var deviceID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        try check(
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID),
            "find output device"
        )

        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        address.mSelector = kAudioDevicePropertyDeviceUID
        try check(AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &uid), "read output device ID")
        guard let uid else { throw AudioSetupError(step: "read output device ID", status: -1) }
        return uid.takeRetainedValue() as String
    }

    private func check(_ status: OSStatus, _ step: String) throws {
        if status != 0 { throw AudioSetupError(step: step, status: status) }
    }
}

struct AudioSetupError: Error, CustomStringConvertible {
    let step: String
    let status: OSStatus
    var description: String { "\(step) failed (OSStatus \(status))" }
}

/// Turns raw samples into 4 bar levels. Lives on the audio queue only.
///
/// Each bar listens to a few frequencies using the Goertzel algorithm: a cheap way
/// to ask "how much of THIS one frequency is in the sound?" without doing a full FFT.
final class BandAnalyser {
    private let sampleRate: Float
    /// Frequencies in Hz for each bar: bass, low-mids, high-mids, treble.
    private let bands: [[Float]] = [
        [50, 80, 120],
        [250, 400, 600],
        [1200, 2000, 3000],
        [5000, 8000, 11000],
    ]
    private var smoothed: [Float] = [0, 0, 0, 0]
    private var peaks: [Float] = [0.002, 0.002, 0.002, 0.002]
    private var lastSend: UInt64 = 0
    private var lastLoud: UInt64 = 0

    init(sampleRate: Float) {
        self.sampleRate = sampleRate > 0 ? sampleRate : 48000
    }

    func process(_ samples: UnsafeBufferPointer<Float>, channels: Int) -> (levels: [Float], hasSignal: Bool)? {
        let frames = samples.count / channels
        guard frames > 32 else { return nil }

        var raw: [Float] = []
        for frequencies in bands {
            var total: Float = 0
            for f in frequencies {
                total += goertzel(samples, channels: channels, frames: frames, frequency: f)
            }
            raw.append(total / Float(frequencies.count))
        }

        let now = DispatchTime.now().uptimeNanoseconds
        if (raw.max() ?? 0) > 0.0003 { lastLoud = now }

        for i in 0..<raw.count {
            // Auto-gain: compare each band to its own recent loudest value, so quiet
            // and loud songs both fill the bars. That peak slowly fades over time.
            peaks[i] = max(peaks[i] * 0.99, raw[i], 0.002)
            let target = min(raw[i] / peaks[i], 1)
            // Jump up instantly, fall back more slowly - like a real level meter.
            smoothed[i] = target > smoothed[i] ? target : smoothed[i] * 0.6 + target * 0.4
        }

        // Never more than ~25 screen updates a second.
        guard now - lastSend > 38_000_000 else { return nil }
        lastSend = now
        let recentlyLoud = lastLoud > 0 && now - lastLoud < 1_500_000_000
        return (smoothed, recentlyLoud)
    }

    private func goertzel(_ x: UnsafeBufferPointer<Float>, channels: Int, frames: Int, frequency: Float) -> Float {
        let coeff = 2 * cos(2 * Float.pi * frequency / sampleRate)
        var s1: Float = 0
        var s2: Float = 0
        var i = 0
        // Step by `channels` so we only read the left channel of interleaved audio.
        while i < frames * channels {
            let s0 = x[i] + coeff * s1 - s2
            s2 = s1
            s1 = s0
            i += channels
        }
        let power = s1 * s1 + s2 * s2 - coeff * s1 * s2
        return sqrt(max(power, 0)) / Float(frames)
    }
}
