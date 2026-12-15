import Foundation
import Observation

/// A simple countdown timer (5 min, 25 min Pomodoro, etc).
///
/// Instead of counting down second by second, we store the moment it should END.
/// "Time left" is then just `endDate - now`, so it can never drift, even if the
/// Mac is busy or asleep.
@Observable
final class CountdownTimer {
    /// When the timer will finish. nil = not running.
    var endDate: Date?
    /// Time left while paused. nil = not paused.
    var pausedRemaining: TimeInterval?

    var isRunning: Bool { endDate != nil }
    var isPaused: Bool { pausedRemaining != nil }
    /// Running or paused - either way it should show in the notch.
    var isActive: Bool { isRunning || isPaused }

    /// Called when the countdown hits zero.
    @ObservationIgnored var onFinish: (() -> Void)?
    @ObservationIgnored private var checker: Timer?

    func start(minutes: Double) {
        endDate = Date().addingTimeInterval(minutes * 60)
        pausedRemaining = nil
        watchForFinish()
    }

    func pause() {
        guard let endDate else { return }
        pausedRemaining = max(0, endDate.timeIntervalSinceNow)
        self.endDate = nil
        checker?.invalidate()
    }

    func resume() {
        guard let remaining = pausedRemaining else { return }
        endDate = Date().addingTimeInterval(remaining)
        pausedRemaining = nil
        watchForFinish()
    }

    func cancel() {
        endDate = nil
        pausedRemaining = nil
        checker?.invalidate()
    }

    func addMinute() {
        if let endDate {
            self.endDate = endDate.addingTimeInterval(60)
            watchForFinish()
        } else if let remaining = pausedRemaining {
            pausedRemaining = remaining + 60
        }
    }

    func remaining(at date: Date) -> TimeInterval {
        if let endDate { return max(0, endDate.timeIntervalSince(date)) }
        return pausedRemaining ?? 0
    }

    /// Sets ONE alarm for the end time, instead of checking over and over.
    private func watchForFinish() {
        checker?.invalidate()
        guard let endDate else { return }
        let alarm = Timer(fire: endDate, interval: 0, repeats: false) { [weak self] _ in
            self?.finish()
        }
        alarm.tolerance = 0.1
        RunLoop.main.add(alarm, forMode: .common)
        checker = alarm
    }

    private func finish() {
        // If +1 min moved the end time after this alarm was set, set a new one.
        guard let endDate, endDate <= Date().addingTimeInterval(0.2) else {
            watchForFinish()
            return
        }
        self.endDate = nil
        onFinish?()
    }
}

/// 125 -> "2:05", 3725 -> "1:02:05"
func formatCountdown(_ seconds: TimeInterval) -> String {
    let total = Int(seconds.rounded(.up))
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
    return String(format: "%d:%02d", m, s)
}
