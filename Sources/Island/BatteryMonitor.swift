import Foundation
import IOKit.ps
import Observation

/// Reads the battery from macOS whenever it changes.
/// @Observable means any SwiftUI view reading these properties
/// redraws automatically when they change (like INotifyPropertyChanged in C#).
@Observable
final class BatteryMonitor {
    var level = 0
    var isCharging = false
    var isPluggedIn = false
    var hasBattery = false

    /// Called the moment a charger is plugged in, with the battery %.
    @ObservationIgnored var onPluggedIn: ((Int) -> Void)?
    @ObservationIgnored private var hasReadOnce = false

    init() {
        update()

        // Ask macOS to tell us whenever anything about the battery changes
        // (plugged in, unplugged, % changed), instead of checking on a timer.
        // IOKit is a C API, so the callback can't capture `self` like a normal
        // Swift closure. We pass `self` in as a raw pointer ("context") instead,
        // and turn it back into a BatteryMonitor inside the callback.
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ pointer in
            guard let pointer else { return }
            Unmanaged<BatteryMonitor>.fromOpaque(pointer).takeUnretainedValue().update()
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        }
    }

    func update() {
        // IOKit is an old C API, so the data comes back as Core Foundation types
        // that we convert into normal Swift arrays and dictionaries.
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
            return
        }

        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            if let current = description[kIOPSCurrentCapacityKey] as? Int,
               let max = description[kIOPSMaxCapacityKey] as? Int,
               max > 0 {
                level = current * 100 / max
                hasBattery = true
            }
            isCharging = (description[kIOPSIsChargingKey] as? Bool) ?? false

            // "AC Power" = plugged in (even if full and not actually charging).
            let pluggedIn = (description[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            if hasReadOnce && pluggedIn && !isPluggedIn {
                onPluggedIn?(level)
            }
            isPluggedIn = pluggedIn
        }
        hasReadOnce = true
    }
}
