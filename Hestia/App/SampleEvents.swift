import Foundation
import HestiaKit

/// A fictional family's calendars around today, for previews, screenshots and
/// the `-sample-calendar` / `-sample-home-assistant` launch arguments. Today
/// is ordinary, tomorrow has three overlapping evening events, the day after
/// is busy, a trip covers three days, and a night train crosses midnight.
/// Weekly events fill the weeks around them.
enum SampleEvents {
    struct Person {
        let entityID: String
        let name: String
        let color: EventColor
    }

    static let mila = Person(entityID: "calendar.mila", name: "Mila", color: EventColor(red: 0.055, green: 0.624, blue: 0.431))
    static let mum = Person(entityID: "calendar.mum", name: "Mum", color: EventColor(red: 0.871, green: 0.247, blue: 0.482))
    static let dad = Person(entityID: "calendar.dad", name: "Dad", color: EventColor(red: 0.243, green: 0.435, blue: 0.961))
    static let family = Person(entityID: "calendar.family", name: "Family", color: EventColor(red: 0.486, green: 0.302, blue: 1))
    static let people = [family, mum, dad, mila]

    /// Events overlapping `interval`, relative to the day `now` falls on.
    static func events(
        in interval: DateInterval, now: Date = .now, calendar: Calendar = .autoupdatingCurrent
    ) -> [CalendarEvent] {
        let today = calendar.startOfDay(for: now)
        let first = calendar.dateComponents([.day], from: today, to: interval.start).day ?? 0
        let last = calendar.dateComponents([.day], from: today, to: interval.end).day ?? 0
        return (first - 1...last + 1)
            .flatMap { events(onDay: $0, today: today, calendar: calendar) }
            .filter { $0.end > interval.start && $0.start < interval.end }
    }

    // swiftlint:disable:next function_body_length
    private static func events(onDay offset: Int, today: Date, calendar: Calendar) -> [CalendarEvent] {
        let day = calendar.date(byAdding: .day, value: offset, to: today)!
        func at(_ hour: Int, _ minute: Int = 0, plusDays: Int = 0) -> Date {
            let base = calendar.date(byAdding: .day, value: plusDays, to: day)!
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: base)!
        }
        func timed(_ title: String, _ start: Date, _ end: Date, _ who: Person, at place: String? = nil) -> CalendarEvent {
            event(title, start, end, who, allDay: false, place: place)
        }
        func allDay(_ title: String, days: Int, _ who: Person) -> CalendarEvent {
            event(title, day, calendar.date(byAdding: .day, value: days, to: day)!, who, allDay: true)
        }

        switch offset {
        case 0:
            return [
                allDay("Recycling day", days: 1, family),
                timed("School run", at(8), at(8, 45), dad),
                timed("Dentist", at(10), at(11), mila, at: "Smile Clinic, 2nd floor"),
                timed("Lunch with Anna", at(13), at(14), mum),
                timed("Swimming", at(16, 30), at(17, 30), mila, at: "City pool"),
                timed("Dinner at the Petrovs", at(19), at(21), family, at: "12 Linden Street"),
            ]
        case 1:
            return [
                allDay("Dad in Berlin", days: 3, dad),
                timed("Piano lesson", at(9), at(9, 45), mila),
                timed("Football", at(18), at(19), mila, at: "Park field"),
                timed("Parent meeting", at(18, 30), at(19, 30), mum),
                timed("Choir", at(18, 45), at(20, 15), family),
            ]
        case 2:
            return [
                allDay("Bake sale", days: 1, mila),
                timed("School run", at(8), at(8, 45), mum),
                timed("Team call", at(9), at(10), mum),
                timed("Physio", at(9, 30), at(10, 15), dad),
                timed("Plumber visit", at(11), at(12), family),
                timed("Lunch with Oleg", at(12, 30), at(13, 30), dad),
                timed("Art club", at(15), at(16), mila),
                timed("Groceries", at(16, 30), at(17, 15), mum),
                timed("Homework help", at(17, 30), at(18, 30), dad),
                timed("Family film", at(20), at(22), family),
            ]
        case 3:
            return [
                timed("Market", at(10), at(12), family, at: "Town square"),
                timed("Birthday party — Lena", at(15), at(17), mila),
            ]
        case 4:
            return [timed("Night train to Riga", at(22), at(6, 30, plusDays: 1), dad)]
        case 6:
            return [timed("Grandma's lunch", at(11), at(14), family)]
        case -2:
            return [timed("Cinema", at(20), at(22, 30), family)]
        case -1, 5:
            return []
        default:
            // Weekly events in the weeks around.
            switch calendar.component(.weekday, from: day) {
            case 2: return [timed("Football", at(17), at(18), mila)]
            case 4: return [timed("Yoga", at(12), at(13), mum)]
            case 6: return [timed("Pizza night", at(18, 30), at(20), family)]
            case 7:
                return [timed("Gym", at(7), at(8), dad), timed("Swimming", at(10), at(11), mila)]
            default: return []
            }
        }
    }

    private static func event(
        _ title: String, _ start: Date, _ end: Date, _ who: Person, allDay: Bool, place: String? = nil
    ) -> CalendarEvent {
        CalendarEvent(
            id: "\(who.entityID)|\(title)|\(start.timeIntervalSinceReferenceDate)",
            title: title, start: start, end: end, isAllDay: allDay,
            calendarID: who.entityID, calendarTitle: who.name, color: who.color, location: place
        )
    }
}

/// Serves `SampleEvents`; never touches the iPad's calendars.
struct SampleCalendar: CalendarSource {
    func read(_ interval: DateInterval) async throws -> CalendarRead {
        CalendarRead(
            events: SampleEvents.events(in: interval),
            calendars: SampleEvents.people.map { .init(id: $0.entityID, name: $0.name) }
        )
    }
}
