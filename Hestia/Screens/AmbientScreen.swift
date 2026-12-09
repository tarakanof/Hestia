import HestiaKit
import SwiftUI

/// The clock seen from across the room (Frame theme): date line, a thick rule,
/// the clock filling the width, a thick rule, then the next event. Weather joins
/// the bottom row with #5.
struct AmbientScreen: View {
    @ObservedObject var calendar: CalendarModel

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 0) {
                FrameDateLine(date: context.date, size: 22)
                    .padding(.bottom, 22)
                FrameRule()
                Text(ClockText.time(
                    context.date, locale: .autoupdatingCurrent, timeZone: .autoupdatingCurrent
                ))
                .font(Frame.number(380))
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                FrameRule()
                HStack(alignment: .top) {
                    Spacer()
                    if let next = Agenda.next(calendar.events, now: context.date) {
                        UpNext(event: next, when: Agenda.when(next, now: context.date, calendar: calendar.calendar))
                    }
                }
                .frame(height: 120, alignment: .top)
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
        let time = Date.FormatStyle.dateTime.hour().minute()
        switch when {
        case .now(let until): return String(localized: "Now, until \(until.formatted(time))")
        case .today(let at): return at.formatted(time)
        case .tomorrow(let at): return String(localized: "Tomorrow \(at.formatted(time))")
        case .later(let at): return at.formatted(.dateTime.weekday().day().hour().minute())
        }
    }
}

#Preview("Ambient") {
    AmbientScreen(calendar: CalendarModel(source: SampleCalendar(), requestAccess: { true }))
}
