import IOKit.pwr_mgt

/// Stops the display going to sleep, the same way video players do.
///
/// macOS lets apps take out an "assertion": a polite request like "please don't
/// dim the screen right now". Releasing it gives normal sleep back.
final class KeepAwake {
    private var assertion = IOPMAssertionID(0)
    private(set) var active = false

    func set(_ on: Bool) {
        guard on != active else { return }
        if on {
            var id = IOPMAssertionID(0)
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Ledge is keeping the display awake" as CFString,
                &id
            )
            if result == 0 {
                assertion = id
                active = true
            }
        } else {
            IOPMAssertionRelease(assertion)
            active = false
        }
    }
}
