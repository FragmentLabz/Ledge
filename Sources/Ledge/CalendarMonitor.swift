import AppKit
import EventKit
import Observation

/// Finds your next calendar event in the next 24 hours (skipping all-day ones).
/// Uses the same calendars as the Calendar app (iCloud, Google, etc).
@Observable
final class CalendarMonitor {
    var nextTitle: String?
    var nextStart: Date?
    var nextEnd: Date?
    var nextColour: NSColor?

    private let store = EKEventStore()
    @ObservationIgnored private var timer: Timer?

    init() {
        // Asking for calendar access needs the message in Info.plist,
        // which only exists in the real .app - so skip this under `swift run`.
        guard Bundle.main.bundleIdentifier != nil else { return }

        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess:
            begin()
        case .notDetermined:
            store.requestFullAccessToEvents { [weak self] granted, _ in
                DispatchQueue.main.async {
                    if granted { self?.begin() }
                }
            }
        default:
            break // said no before; change it in System Settings > Privacy & Security > Calendars
        }
    }

    private func begin() {
        refresh()
        // Re-check every minute, and whenever a calendar changes.
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        timer?.tolerance = 10
        _ = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.refresh()
        }
    }

    private func refresh() {
        let now = Date()
        guard let end = Calendar.current.date(byAdding: .hour, value: 24, to: now) else { return }
        let predicate = store.predicateForEvents(withStart: now, end: end, calendars: nil)
        let next = store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.endDate > now }
            .min { $0.startDate < $1.startDate }

        nextTitle = next?.title
        nextStart = next?.startDate
        nextEnd = next?.endDate
        nextColour = next?.calendar.color
    }
}
