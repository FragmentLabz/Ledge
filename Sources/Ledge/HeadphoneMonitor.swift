import Foundation
import IOBluetooth
import Observation

/// Battery of connected Bluetooth headphones / AirPods.
struct HeadphoneBattery: Equatable {
    let name: String
    var left: Int?
    var right: Int?
    var caseLevel: Int?
    /// Headphones with one battery (most over-ear ones) only have this.
    var single: Int?

    /// One number to show: the single battery, or the lower of the two earbuds.
    var main: Int? {
        if let single { return single }
        switch (left, right) {
        case let (l?, r?): return min(l, r)
        case let (l?, nil): return l
        case let (nil, r?): return r
        default: return nil
        }
    }

    var hasEarbuds: Bool { left != nil || right != nil }

    var symbol: String {
        let lower = name.lowercased()
        if lower.contains("airpods max") { return "airpodsmax" }
        if lower.contains("airpods pro") { return "airpodspro" }
        if lower.contains("airpods") { return "airpods" }
        if lower.contains("beats") { return "beats.headphones" }
        return "headphones"
    }
}

/// Reads headphone battery from macOS's Bluetooth stack.
///
/// The numbers macOS shows in its own Bluetooth menu live on each device as
/// (undocumented) properties like `batteryPercentLeft`. We check each one exists
/// before reading it, so if Apple renames them we just show nothing instead of crashing.
@Observable
final class HeadphoneMonitor {
    var connected: HeadphoneBattery?

    /// Called when headphones connect, so the island can pop up their battery.
    @ObservationIgnored var onConnect: ((HeadphoneBattery) -> Void)?
    @ObservationIgnored private var timer: Timer?

    /// Bluetooth access needs the permission message in Info.plist, which only the
    /// real .app has - under `swift run` macOS would close the app, so we skip it.
    private var allowed: Bool { Bundle.main.bundleIdentifier != nil }

    init() {
        guard allowed else { return }
        refresh(announce: false) // no pop-up for headphones that were already on at launch
        // Battery changes slowly; a check every minute is plenty (and macOS can bundle it).
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        timer?.tolerance = 15
    }

    /// Which headphones we've already shown the pop-up for, so it appears once per connection.
    @ObservationIgnored private var announcedFor: String?

    /// Check now, and again a few seconds later: headphones report their battery a
    /// moment after they connect.
    func refreshSoon() {
        guard allowed else { return }
        refresh()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.refresh() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.refresh() }
    }

    func refresh(announce: Bool = true) {
        guard allowed else { return }
        let found = Self.readConnectedHeadphones()
        if let found, found.main != nil, announcedFor != found.name {
            announcedFor = found.name
            if announce { onConnect?(found) }
        }
        if found == nil { announcedFor = nil }
        connected = found
    }

    private static func readConnectedHeadphones() -> HeadphoneBattery? {
        guard let devices = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else { return nil }
        for device in devices where device.isConnected() {
            // Only audio devices (headphones, earbuds, speakers).
            guard device.deviceClassMajor == UInt32(kBluetoothDeviceClassMajorAudio) else { continue }
            let battery = HeadphoneBattery(
                name: device.name ?? "Headphones",
                left: percent(device, "batteryPercentLeft"),
                right: percent(device, "batteryPercentRight"),
                caseLevel: percent(device, "batteryPercentCase"),
                single: percent(device, "batteryPercentSingle") ?? percent(device, "batteryPercentCombined")
            )
            return battery
        }
        return nil
    }

    private static func percent(_ device: IOBluetoothDevice, _ key: String) -> Int? {
        guard device.responds(to: NSSelectorFromString(key)),
              let number = device.value(forKey: key) as? NSNumber,
              number.intValue > 0, number.intValue <= 100 else {
            return nil
        }
        return number.intValue
    }
}
