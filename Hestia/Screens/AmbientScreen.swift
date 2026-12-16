import HestiaKit
import SwiftUI

/// The clock seen from across the room (Frame theme): date line and the
/// weather note, a thick rule, the clock filling the width, a thick rule, then
/// the weather and the next event.
struct AmbientScreen: View {
    @ObservedObject var calendar: CalendarModel
    @ObservedObject var weather: WeatherModel

    var body: some View {
        TimelineView(.everyMinute) { context in
            let report = weather.shown(at: context.date)
            let time = ClockText.time(context.date, locale: .app, timeZone: .autoupdatingCurrent)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    FrameDateLine(date: context.date, size: 22)
                        .padding(.top, 12)
                    Spacer()
                    if let report {
                        WeatherNoteView(note: WeatherNote(report, now: context.date), size: 46)
                    }
                }
                .padding(.bottom, 22)
                FrameRule()
                Text(time)
                .rollingDigits(time)
                .font(Frame.number(380))
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                FrameRule()
                HStack(alignment: .top) {
                    if let report {
                        AmbientWeather(report: report, now: context.date, age: weather.age(at: context.date))
                    }
                    Spacer()
                    if let next = Agenda.next(calendar.events, now: context.date) {
                        UpNext(event: next, when: Agenda.when(next, now: context.date, calendar: calendar.calendar))
                    }
                }
                .frame(height: 150, alignment: .top)
                .padding(.top, 24)
            }
            .padding(.horizontal, 60)
            .padding(.top, 50)
            .foregroundColor(Frame.ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Frame.paper.ignoresSafeArea())
        }
    }
}

/// "UP NEXT", the title in serif italic, its time and calendar.
struct UpNext: View {
    let event: CalendarEvent
    let when: AgendaWhen

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            Text("UP NEXT").font(Frame.caps(14)).tracking(1).foregroundColor(Frame.mute)
            HStack(spacing: 12) {
                Circle().fill(event.color.color).frame(width: 14, height: 14)
                Text(event.title).font(Frame.serif(42).italic()).lineLimit(1)
            }
            Text([timeText, event.calendarTitle].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(Frame.text(18, weight: .regular))
                .foregroundColor(Frame.mute)
        }
    }

    private var timeText: String {
        let time = Date.FormatStyle.appDateTime.hour().minute()
        switch when {
        case .now(let until): return String(localized: "Now, until \(until.formatted(time))", bundle: .app, locale: .app)
        case .today(let at): return at.formatted(time)
        case .tomorrow(let at): return String(localized: "Tomorrow \(at.formatted(time))", bundle: .app, locale: .app)
        case .later(let at): return at.formatted(.appDateTime.weekday().day().hour().minute())
        }
    }
}

#Preview("Ambient") {
    AmbientScreen(
        calendar: CalendarModel(source: SampleCalendar(), requestAccess: { true }),
        weather: .preview
    )
}
