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
    let weather: WeatherModel
    /// Whose each event is, and Home's member buttons.
    var family = Family()
    /// Who's home, on the members' buttons.
    let people: PeopleModel
    /// A child's chores left, on their button.
    let toDo: ToDoModel
    /// What Home counts down to.
    var countdowns: [Countdown] = []
    /// Whose plans and which day Frame shows, shared with the Calendar screen.
    var reading: Binding<ReadingContext> = .constant(ReadingContext())
    /// Frame's time scale, and whether a finger can move it.
    var showsScale = false
    var scaleMoves = true
    /// Set on Active's Today, where a tap on the weather opens its screen.
    var openWeather: (() -> Void)?
    var openMoon: () -> Void = {}
    /// One tap on a member's button on Home.
    var openMember: (UUID) -> Void = { _ in }
    /// Home Assistant's messages, newest first, on Frame's Home (#90).
    var messages: [PanelMessage] = []
    var dismissMessage: (UUID) -> Void = { _ in }
    /// The instant drawn instead of the clock's, for tests with a fixed day.
    var fixedNow: Date?

    var body: some View {
        GlanceScreen(
            theme: theme, calendar: calendar, weather: weather, family: family, people: people, toDo: toDo,
            countdowns: countdowns, reading: reading, showsScale: showsScale, scaleMoves: scaleMoves,
            openWeather: openWeather, openMoon: openMoon, openMember: openMember,
            messages: messages, dismissMessage: dismissMessage, fixedNow: fixedNow
        )
        .liveAnimation(calendar.events)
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
