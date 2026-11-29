import AppKit
import CosmoCore
import EventKit

/// Apple Calendar via EventKit (Google calendars synced into it show up too). Read events, add/remove captured ones.
final class CalendarService {
    private let ek = EKEventStore()
    private let store: Store
    private var observer: Any?
    var onChange: () -> Void = {}

    init(store: Store) {
        self.store = store
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: ek, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onChange() }
        }
    }

    var hasAccess: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    /// Asks once (first launch after install); later launches return the stored answer.
    func requestAccess() async {
        guard EKEventStore.authorizationStatus(for: .event) == .notDetermined else { return onChange() }
        do { _ = try await ek.requestFullAccessToEvents() } catch { NSLog("Cosmo calendar access: \(error)") }
        onChange()
    }

    func events(from start: Date, to end: Date) -> [CalendarEvent] {
        guard hasAccess else { return [] }
        let predicate = ek.predicateForEvents(withStart: start, end: end, calendars: nil)
        var out = ek.events(matching: predicate).map { e in
            // Occurrences of a series share eventIdentifier; the original occurrence date tells them apart (and survives a move).
            let base = e.eventIdentifier ?? UUID().uuidString
            let id = e.hasRecurrenceRules ? "\(base)@\(Int(e.occurrenceDate?.timeIntervalSince1970 ?? 0))" : base
            let text = [e.location, e.notes].compactMap { $0 }.joined(separator: " ").lowercased()
            let video = ["zoom.us", "meet.google", "teams.microsoft", "webex", "facetime"].contains { text.contains($0) }
            var ev = CalendarEvent(id: id, title: e.title ?? "Event", start: e.startDate, end: e.endDate,
                                 isAllDay: e.isAllDay, colorHex: Self.hex(e.calendar?.cgColor),
                                 attendees: e.attendees?.count ?? 0, calendarTitle: e.calendar?.title ?? "",
                                 calendarType: Self.type(e.calendar?.type), hasURL: e.url != nil || video)
            ev.recurring = e.hasRecurrenceRules
            return ev
        }
        // Repeats only count when spread out (weekly practice), not a two-day competition on back-to-back days.
        let counts = Dictionary(grouping: out, by: { CalendarTriage.key($0.title) }).mapValues { evs in
            let starts = evs.map(\.start)
            return starts.max()!.timeIntervalSince(starts.min()!) >= 5 * 86_400 ? evs.count : 1
        }
        for i in out.indices {
            out[i].occurrences = counts[CalendarTriage.key(out[i].title)] ?? 1
        }
        return out
    }

    private static func type(_ t: EKCalendarType?) -> String {
        switch t {
        case .birthday: "birthday"
        case .subscription: "subscription"
        case .calDAV: "caldav"
        case .exchange: "exchange"
        default: "local"
        }
    }

    // MARK: new events

    var writableCalendars: [EKCalendar] { hasAccess ? ek.calendars(for: .event).filter(\.allowsContentModifications) : [] }

    var targetCalendarId: String? {
        get { try? store.setting("calendarId") }
        set { try? store.setSetting("calendarId", newValue ?? "") }
    }

    private var targetCalendar: EKCalendar? {
        targetCalendarId.flatMap { ek.calendar(withIdentifier: $0) } ?? ek.defaultCalendarForNewEvents
    }

    /// Returns the new event's id, or nil without access (the capture then becomes a reminder).
    func add(_ p: ParsedCapture) -> String? {
        guard hasAccess, let start = p.dueAt, let calendar = targetCalendar else { return nil }
        let e = EKEvent(eventStore: ek)
        e.title = p.title
        e.startDate = start
        e.endDate = start.addingTimeInterval(Double(max(p.estimateMin, 15)) * 60)
        e.calendar = calendar
        do {
            try ek.save(e, span: .thisEvent, commit: true)
            return e.eventIdentifier
        } catch {
            NSLog("Cosmo calendar save: \(error)")
            return nil
        }
    }

    func remove(_ id: String) {
        guard let e = ek.event(withIdentifier: id) else { return }
        do { try ek.remove(e, span: .thisEvent, commit: true) } catch { NSLog("Cosmo calendar remove: \(error)") }
    }

    private static func hex(_ cg: CGColor?) -> UInt32 {
        guard let c = cg.flatMap({ NSColor(cgColor: $0)?.usingColorSpace(.sRGB) }) else { return 0xFF7A8A }
        return UInt32(c.redComponent * 255) << 16 | UInt32(c.greenComponent * 255) << 8 | UInt32(c.blueComponent * 255)
    }
}
