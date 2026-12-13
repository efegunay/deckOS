import AppKit
import DeckCore
import EventKit

/// Reads the next 48 hours of events from every calendar for the calendar tile (protocol.md 7.6,
/// security.md 5.9). Asks for Calendar access only when a `calendar.next` tile exists; reads
/// on start, every 5 minutes and when Calendar reports a change. Never writes.
final class CalendarMonitor {
    /// Events, or nil when access is denied; on the main queue.
    var onChange: (([CalendarEventInfo]?) -> Void)?
    /// The last calendar tile was removed: forget what was read (security.md 5.9).
    var onDisable: (() -> Void)?
    var enabled = false {
        didSet {
            if enabled && !oldValue { requestAndRead() }
            if !enabled && oldValue { onDisable?() }
        }
    }

    private let store = EKEventStore()
    private var timer: Timer?
    private var observer: NSObjectProtocol?

    func start() {
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store,
                                                          queue: .main) { [weak self] _ in self?.read() }
        let timer = Timer(timeInterval: 5 * 60, repeats: true) { [weak self] _ in self?.read() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func requestAndRead() {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess:
            read()
        case .notDetermined:
            // macOS asks once; the answer comes back on another queue.
            store.requestFullAccessToEvents { [weak self] granted, _ in
                DispatchQueue.main.async {
                    if granted { self?.read() } else { self?.onChange?(nil) }
                }
            }
        default:
            onChange?(nil)
        }
    }

    private func read() {
        guard enabled else { return }
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { onChange?(nil); return }
        let now = Date()
        let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-24 * 3_600),
                                                 end: now.addingTimeInterval(CalendarTile.horizon),
                                                 calendars: nil)
        // EventKit promises no order: the earliest 200 that have not ended (the tile drops ended
        // ones anyway), not any 200.
        let found = store.events(matching: predicate)
            .filter { ($0.endDate ?? now) >= now }
            .sorted { $0.compareStartDate(with: $1) == .orderedAscending }
        let events = found.prefix(200).compactMap { e -> CalendarEventInfo? in
            guard let start = e.startDate, let end = e.endDate, e.status != .canceled else { return nil }
            // Like the Calendar widget: invitations the user declined are not shown.
            if e.attendees?.first(where: { $0.isCurrentUser })?.participantStatus == .declined { return nil }
            let color = e.calendar?.color?.usingColorSpace(.sRGB)
            return CalendarEventInfo(title: e.title ?? "", start: start.timeIntervalSince1970,
                                     end: end.timeIntervalSince1970, allDay: e.isAllDay,
                                     red: Double(color?.redComponent ?? 0), green: Double(color?.greenComponent ?? 0.5),
                                     blue: Double(color?.blueComponent ?? 1))
        }
        onChange?(Array(events))
    }
}
