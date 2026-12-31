import CoreGraphics
import EventKit
import HestiaKit

/// Reads events from every calendar on the iPad through EventKit. Read only:
/// Hestia never saves, changes or deletes anything in the store.
final class EventKitCalendar: CalendarSource, @unchecked Sendable {
    /// Posted by EventKit whenever events change, including iCloud syncs.
    static let changed = Notification.Name.EKEventStoreChanged

    let store = EKEventStore()

    func requestAccess() async -> Bool {
        // Ask only while undecided. On iPadOS 16 a second request after the
        // answer never returned, so a recheck reads the status instead.
        // `.authorized` is the same value as iOS 17's `.fullAccess`.
        let status = EKEventStore.authorizationStatus(for: .event)
        guard status == .notDetermined else { return status == .authorized }
        if #available(iOS 17.0, *) {
            return (try? await store.requestFullAccessToEvents()) ?? false
        } else {
            return (try? await store.requestAccess(to: .event)) ?? false
        }
    }

    func read(_ interval: DateInterval) async throws -> CalendarRead {
        let calendars = store.calendars(for: .event)
        let predicate = store.predicateForEvents(
            withStart: interval.start, end: interval.end, calendars: nil
        )
        return CalendarRead(
            events: store.events(matching: predicate).map(Self.event),
            calendars: calendars.map { .init(id: $0.calendarIdentifier, name: $0.title) }
        )
    }

    /// The iPad's event calendars, for Settings › Family.
    func calendars() -> [CalendarChoice] {
        guard EKEventStore.authorizationStatus(for: .event) == .authorized else { return [] }
        return store.calendars(for: .event)
            .map { CalendarChoice(id: $0.calendarIdentifier, name: $0.title) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func event(_ event: EKEvent) -> CalendarEvent {
        let start = event.startDate ?? Date.distantPast
        var result = CalendarEvent(
            // One identifier per occurrence: repeating events share the item's.
            id: "\(event.calendarItemIdentifier)@\(start.timeIntervalSinceReferenceDate)",
            title: event.title ?? "",
            start: start,
            end: end(event.endDate ?? start, isAllDay: event.isAllDay),
            isAllDay: event.isAllDay,
            calendarID: event.calendar?.calendarIdentifier ?? "",
            calendarTitle: event.calendar?.title ?? "",
            color: color(event.calendar?.cgColor),
            location: event.location
        )
        if event.calendar?.type == .birthday { result.isBirthday = true }
        return result
    }

    /// EventKit ends an all-day event at 23:59:59 of its last day. Hestia's
    /// events end at the next midnight, as Home Assistant's do.
    private static func end(_ end: Date, isAllDay: Bool) -> Date {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: end)
        guard isAllDay, day < end, let next = calendar.date(byAdding: .day, value: 1, to: day) else { return end }
        return calendar.startOfDay(for: next)
    }

    /// The calendar's colour in sRGB; grey when there is none.
    static func color(_ cgColor: CGColor?) -> EventColor {
        guard
            let space = CGColorSpace(name: CGColorSpace.sRGB),
            let rgb = cgColor?.converted(to: space, intent: .defaultIntent, options: nil),
            let c = rgb.components, c.count >= 3
        else {
            return EventColor(red: 0.55, green: 0.53, blue: 0.5)
        }
        return EventColor(red: Double(c[0]), green: Double(c[1]), blue: Double(c[2]))
    }
}
