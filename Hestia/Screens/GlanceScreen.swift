import HestiaKit
import SwiftUI

/// Someone is in front of the panel: the clock, the next event, and today's
/// and tomorrow's agenda (Frame theme). Weather joins the top row with #5.
struct GlanceScreen: View {
    @ObservedObject var calendar: CalendarModel

    var body: some View {
        TimelineView(.everyMinute) { context in
            GlanceContent(
                now: context.date,
                access: calendar.access,
                days: Agenda.days(
                    calendar.events, now: context.date,
                    count: CalendarModel.dayCount, calendar: calendar.calendar
                ),
                next: Agenda.next(calendar.events, now: context.date),
                calendar: calendar.calendar
            )
        }
    }
}

/// The Glance layout for given data, so previews and tests can feed it directly.
struct GlanceContent: View {
    let now: Date
    let access: CalendarAccess
    let days: [AgendaDay]
    let next: CalendarEvent?
    let calendar: Calendar

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            FrameRule().padding(.top, 14)
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 18) {
                    if access == .denied {
                        AccessOffCard()
                    } else if let next {
                        NextEventCard(event: next, when: Agenda.when(next, now: now, calendar: calendar))
                    }
                    if let today = days.first {
                        AgendaSection(
                            label: String(localized: "Today"), day: today, maxRows: next == nil ? 9 : 6,
                            showsEmpty: access != .denied
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if days.count > 1 {
                    AgendaSection(
                        label: String(localized: "Tomorrow"), day: days[1], maxRows: 11, showsEmpty: access != .denied
                    )
                        .padding(18)
                        .background(Frame.card, in: RoundedRectangle(cornerRadius: 20))
                        .frame(width: 330, alignment: .top)
                }
            }
            .padding(.top, 20)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 36)
        .padding(.top, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Frame.paper.ignoresSafeArea())
        .foregroundColor(Frame.ink)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(ClockText.time(now, locale: .autoupdatingCurrent, timeZone: calendar.timeZone))
                .font(Frame.number(150))
                .lineLimit(1)
            FrameDateLine(date: now, size: 17)
        }
    }
}

/// The next event, large, in its calendar's colour.
struct NextEventCard: View {
    let event: CalendarEvent
    let when: AgendaWhen

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(whenText).font(Frame.serif(26)).opacity(0.9)
            Text(event.title)
                .font(Frame.serif(52).italic())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if !event.calendarTitle.isEmpty {
                Text(event.calendarTitle).font(Frame.text(17, weight: .medium)).opacity(0.9)
            }
        }
        .foregroundColor(.white)
        .padding(.horizontal, 26)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(event.color.color, in: RoundedRectangle(cornerRadius: 22))
    }

    private var whenText: String {
        let time = Date.FormatStyle.dateTime.hour().minute()
        switch when {
        case .now(let until): return String(localized: "Now · until \(until.formatted(time))")
        case .today(let at): return String(localized: "Today · \(at.formatted(time))")
        case .tomorrow(let at): return String(localized: "Tomorrow · \(at.formatted(time))")
        case .later(let at): return at.formatted(.dateTime.weekday(.wide).day().month().hour().minute())
        }
    }
}

/// "TODAY 8 December" over a rule, then one row per event.
struct AgendaSection: View {
    let label: String
    let day: AgendaDay
    let maxRows: Int
    /// Says "Nothing planned" for an empty day; off when calendars can't be read,
    /// so an empty day isn't mistaken for a free one.
    var showsEmpty = true

    var body: some View {
        let rows = day.allDay.map(Row.allDay) + day.timed.map(Row.timed)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(label.uppercased()).font(Frame.caps(15)).tracking(1)
                Text(day.day.formatted(.dateTime.day().month(.wide)))
                    .font(Frame.serif(22)).foregroundColor(Frame.mute)
            }
            .padding(.bottom, 6)
            FrameRule(height: 2)
            if rows.isEmpty && showsEmpty {
                Text("Nothing planned")
                    .font(Frame.serif(22)).foregroundColor(Frame.mute)
                    .padding(.top, 12)
            }
            ForEach(rows.prefix(maxRows)) { row in
                AgendaRow(row: row)
            }
            if rows.count > maxRows {
                Text("+ \(rows.count - maxRows) more")
                    .font(Frame.caps(13)).foregroundColor(Frame.mute)
                    .padding(.top, 6)
            }
        }
    }

    enum Row: Identifiable {
        case allDay(CalendarEvent)
        case timed(AgendaEntry)

        var id: String {
            switch self {
            case .allDay(let e): "a" + e.id
            case .timed(let e): "t" + e.id
            }
        }
    }
}

struct AgendaRow: View {
    let row: AgendaSection.Row

    var body: some View {
        HStack(spacing: 12) {
            Text(timeText)
                .font(Frame.caps(13))
                .frame(width: 64, alignment: .leading)
            Circle().fill(event.color.color).frame(width: 12, height: 12)
            Text(event.title)
                .font(Frame.text(19))
                .lineLimit(1)
                .layoutPriority(1)
            if !event.calendarTitle.isEmpty {
                Text(event.calendarTitle)
                    .font(Frame.text(15, weight: .regular))
                    .foregroundColor(Frame.mute)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .opacity(isOver ? 0.4 : 1)
    }

    private var event: CalendarEvent {
        switch row {
        case .allDay(let e): e
        case .timed(let e): e.event
        }
    }

    private var isOver: Bool {
        if case .timed(let e) = row { return e.isOver }
        return false
    }

    private var timeText: String {
        switch row {
        case .allDay: return String(localized: "ALL DAY")
        case .timed(let e):
            switch e.time {
            case .starts(let start): return start.formatted(.dateTime.hour().minute())
            case .ends(let end): return "…" + end.formatted(.dateTime.hour().minute())
            case .allDay: return String(localized: "ALL DAY")
            }
        }
    }
}

/// Shown instead of the next event when calendar access is off.
struct AccessOffCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Calendars are off").font(Frame.serif(34).italic())
            Text("Allow Hestia in Settings › Privacy & Security › Calendars.")
                .font(Frame.text(17, weight: .medium))
                .foregroundColor(Frame.mute)
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Frame.card, in: RoundedRectangle(cornerRadius: 22))
    }
}

#Preview("Glance") {
    GlanceContent(
        now: .now, access: .granted, days: GlanceSample.days, next: GlanceSample.next,
        calendar: .autoupdatingCurrent
    )
}

/// Fictional events for previews and screenshots.
enum GlanceSample {
    static let calendar = Calendar.autoupdatingCurrent

    static var events: [CalendarEvent] {
        let today = calendar.startOfDay(for: .now)
        func at(_ hour: Int, _ minute: Int = 0, day: Int = 0) -> Date {
            calendar.date(byAdding: .minute, value: (day * 24 + hour) * 60 + minute, to: today)!
        }
        let mila = EventColor(red: 0.055, green: 0.624, blue: 0.431)
        let mum = EventColor(red: 0.871, green: 0.247, blue: 0.482)
        let dad = EventColor(red: 0.243, green: 0.435, blue: 0.961)
        let family = EventColor(red: 0.486, green: 0.302, blue: 1)
        func e(_ t: String, _ s: Date, _ end: Date, _ who: String, _ c: EventColor, allDay: Bool = false) -> CalendarEvent {
            CalendarEvent(id: t + "\(s)", title: t, start: s, end: end, isAllDay: allDay, calendarID: who, calendarTitle: who, color: c)
        }
        return [
            e("Recycling day", at(0), at(0, day: 1), "Family", family, allDay: true),
            e("School run", at(8), at(8, 45), "Dad", dad),
            e("Dentist", at(10), at(11), "Mila", mila),
            e("Lunch with Anna", at(13), at(14), "Mum", mum),
            e("Swimming", at(16, 30), at(17, 30), "Mila", mila),
            e("Dinner at the Petrovs", at(19), at(21), "Family", family),
            e("Dad in Berlin", at(0, day: 1), at(0, day: 2), "Dad", dad, allDay: true),
            e("Piano lesson", at(9, day: 1), at(9, 45, day: 1), "Mila", mila),
            e("Parent meeting", at(18, 30, day: 1), at(19, 30, day: 1), "Mum", mum),
        ]
    }

    static var days: [AgendaDay] { Agenda.days(events, now: .now, count: 2, calendar: calendar) }
    static var next: CalendarEvent? { Agenda.next(events, now: .now) }
}
