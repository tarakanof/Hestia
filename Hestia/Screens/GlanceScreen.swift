import HestiaKit
import SwiftUI

/// Someone is in front of the panel: the clock and the weather, the next
/// event, today's and tomorrow's agenda, and the coming days (Frame theme).
struct GlanceScreen: View {
    @ObservedObject var calendar: CalendarModel
    @ObservedObject var weather: WeatherModel
    var openWeather: (() -> Void)?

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
                calendar: calendar.calendar,
                weather: weather.shown(at: context.date),
                weatherAge: weather.age(at: context.date),
                openWeather: openWeather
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
    var weather: WeatherReport?
    var weatherAge: WeatherRefresh.Age?
    var openWeather: (() -> Void)?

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

                VStack(spacing: 14) {
                    if let weather {
                        NextDaysCard(report: weather, now: now)
                            .opensWeather(openWeather)
                    }
                    if days.count > 1 {
                        AgendaSection(
                            label: String(localized: "Tomorrow"), day: days[1], maxRows: weather == nil ? 11 : 4,
                            showsEmpty: access != .denied
                        )
                            .padding(18)
                            .background(Frame.card, in: RoundedRectangle(cornerRadius: 20))
                    }
                }
                .frame(width: 330, alignment: .top)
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
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                let time = ClockText.time(now, locale: .autoupdatingCurrent, timeZone: calendar.timeZone)
                Text(time)
                    .rollingDigits(time)
                    // A 12-hour time is half as wide again.
                    .font(Frame.number(time.count > 5 ? 108 : 150))
                    .lineLimit(1)
                FrameDateLine(date: now, size: 17)
            }
            if let weather {
                HStack(alignment: .top, spacing: 24) {
                    GlanceWeather(report: weather, now: now, age: weatherAge)
                    Spacer(minLength: 0)
                    WeatherNoteView(note: WeatherNote(weather, now: now), size: 34)
                }
                .opensWeather(openWeather)
            }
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
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .fixedSize(horizontal: false, vertical: true)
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
        .opacity(isOver ? 0.4 : event.shade)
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
        calendar: .autoupdatingCurrent, weather: SampleWeather.report(now: .now)
    )
}

/// Fictional events for previews and screenshots.
enum GlanceSample {
    static let calendar = Calendar.autoupdatingCurrent
    static var events: [CalendarEvent] {
        SampleEvents.events(in: Agenda.range(now: .now, count: 2, calendar: calendar))
    }
    static var days: [AgendaDay] { Agenda.days(events, now: .now, count: 2, calendar: calendar) }
    static var next: CalendarEvent? { Agenda.next(events, now: .now) }
}
