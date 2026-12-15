import HestiaKit
import SwiftUI

/// Ambient in the chosen theme.
struct ThemedAmbient: View {
    let theme: Theme
    @ObservedObject var calendar: CalendarModel
    /// Frame shows the weather; Paper and Dial show the temperature.
    let weather: WeatherModel

    var body: some View {
        content.liveAnimation(calendar.events)
    }

    @ViewBuilder private var content: some View {
        switch theme {
        case .frame: AmbientScreen(calendar: calendar, weather: weather)
        case .paper, .dial:
            TimelineView(.everyMinute) { context in
                if theme == .paper {
                    PaperAmbient(
                        now: context.date, next: Agenda.next(calendar.events, now: context.date),
                        calendar: calendar.calendar
                    )
                } else {
                    DialAmbient(
                        now: context.date,
                        today: Agenda.days(calendar.events, now: context.date, count: 1, calendar: calendar.calendar).first,
                        calendar: calendar.calendar
                    )
                }
            }
        }
    }
}

/// Glance (and Active's Today) in the chosen theme.
struct ThemedGlance: View {
    let theme: Theme
    @ObservedObject var calendar: CalendarModel
    /// Frame shows the weather; Paper and Dial show the temperature.
    @ObservedObject var weather: WeatherModel
    /// Whose each event is, on Frame's Home.
    var family = Family()
    /// Who's home, on Frame's Home.
    let people: PeopleModel
    /// A child's chores left, on Frame's Home.
    let toDo: ToDoModel
    /// What Frame's Home counts down to.
    var countdowns: [Countdown] = []
    /// Set on Active's Today, where a tap on the weather opens its screen.
    var openWeather: (() -> Void)?
    /// One tap on a member's button on Frame's Home.
    var openMember: (UUID) -> Void = { _ in }

    var body: some View {
        content.liveAnimation(calendar.events)
    }

    @ViewBuilder private var content: some View {
        switch theme {
        case .frame: GlanceScreen(
            calendar: calendar, weather: weather, family: family, people: people, toDo: toDo,
            countdowns: countdowns, openWeather: openWeather, openMember: openMember
        )
        case .paper, .dial:
            TimelineView(.everyMinute) { context in
                let days = Agenda.days(
                    calendar.events, now: context.date, count: CalendarModel.dayCount, calendar: calendar.calendar
                )
                if theme == .paper {
                    PaperGlance(
                        now: context.date, access: calendar.access, days: days,
                        weather: weather.shown(at: context.date), weatherAge: weather.age(at: context.date),
                        openWeather: openWeather
                    )
                } else {
                    DialGlance(
                        now: context.date, access: calendar.access, days: days, calendar: calendar.calendar,
                        weather: weather.shown(at: context.date), weatherAge: weather.age(at: context.date),
                        openWeather: openWeather
                    )
                }
            }
        }
    }
}

/// Night in the chosen theme.
struct ThemedNight: View {
    let theme: Theme

    var body: some View {
        switch theme {
        case .frame: NightScreen()
        case .paper: TimelineView(.everyMinute) { PaperNight(now: $0.date) }
        case .dial: TimelineView(.everyMinute) { DialNight(now: $0.date) }
        }
    }
}

#Preview("Paper Ambient") {
    PaperAmbient(now: Date.now, next: Agenda.next(GlanceSample.events, now: Date.now), calendar: .current)
}

#Preview("Paper Glance") {
    PaperGlance(
        now: Date.now, access: .granted,
        days: Agenda.days(GlanceSample.events, now: Date.now, count: 2, calendar: .current)
    )
}

#Preview("Paper Night") {
    PaperNight(now: Date.now)
}

#Preview("Dial Ambient") {
    DialAmbient(
        now: Date.now,
        today: Agenda.days(GlanceSample.events, now: Date.now, count: 1, calendar: .current).first,
        calendar: .current
    )
}

#Preview("Dial Glance") {
    DialGlance(
        now: Date.now, access: .granted,
        days: Agenda.days(GlanceSample.events, now: Date.now, count: 2, calendar: .current),
        calendar: .current
    )
}

#Preview("Dial Night") {
    DialNight(now: Date.now)
}
