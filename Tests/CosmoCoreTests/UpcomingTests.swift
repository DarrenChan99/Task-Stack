import Foundation
import Testing
@testable import CosmoCore

@Suite struct UpcomingTests {
    let cal = Calendar.current
    var now: Date { cal.date(bySettingHour: 12, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_800_000_000))! }
    func at(_ day: Int, _ h: Int) -> Date { cal.date(byAdding: .day, value: day, to: cal.date(bySettingHour: h, minute: 0, second: 0, of: now)!)! }
    func event(_ title: String, _ start: Date, allDay: Bool = false) -> CalendarEvent {
        CalendarEvent(id: title, title: title, start: start, end: start.addingTimeInterval(allDay ? 86400 : 3600), isAllDay: allDay, colorHex: 0x3366FF)
    }

    @Test func mergesTodaysRemainingEventsWithComingUpItemsByDate() {
        var item = Item(kind: .task, title: "Essay", dueAt: at(2, 9))
        item.id = 1
        let rows = Upcoming.merge(comingUp: [item],
                                  events: [event("Past", at(0, 9)), event("Dentist", at(1, 15)), event("Standup", at(0, 14))], now: now)
        #expect(rows.map(\.title) == ["Standup", "Dentist", "Essay"])
    }

    @Test func dropsEventsBeyondTheHorizonAndKeepsAllDayToday() {
        let rows = Upcoming.merge(comingUp: [], events: [event("Holiday", cal.startOfDay(for: now), allDay: true),
                                                         event("Far", at(TodayGrouping.comingUpDays + 2, 9))], now: now)
        #expect(rows.map(\.title) == ["Holiday"])
    }
}
