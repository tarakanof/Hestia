import HestiaKit
import SwiftUI

/// Ambient in the chosen theme.
struct ThemedAmbient: View {
    let theme: Theme
    @ObservedObject var calendar: CalendarModel
    @ObservedObject var weather: WeatherModel

    var body: some View {
        TimelineView(.everyMinute) { context in
            AmbientScreen(
                theme: theme, now: context.date, events: calendar.events, calendar: calendar.calendar,
                report: weather.shown(at: context.date), age: weather.age(at: context.date)
            )
        }
        .liveAnimation(calendar.events)
    }
}

/// Glance (and Active's Today) in the chosen theme.
struct ThemedGlance: View {
    let theme: Theme
    @ObservedObject var calendar: CalendarModel
    let weather: WeatherModel
    /// Whose each event is, and the names on Home.
    var family = Family()
    /// Who's home, on the members' buttons.
    let people: PeopleModel
    /// A child's chores left, on their button.
    let toDo: ToDoModel
    /// What Home counts down to.
    var countdowns: [Countdown] = []
    /// Whose plans and which day it shows, shared with the Calendar screen.
    var reading: Binding<ReadingContext> = .constant(ReadingContext())
    /// The time scale, and whether a finger can move it.
    var showsScale = false
    var scaleMoves = true
    /// Set on Active's Today, where a tap on the weather opens its screen.
    var openWeather: (() -> Void)?
    /// A long press on a member's button on Home.
    var openMember: (UUID) -> Void = { _ in }
    /// Home Assistant's messages, newest first, on Home (#90).
    var messages: [PanelMessage] = []
    var dismissMessage: (UUID) -> Void = { _ in }
    /// The instant drawn instead of the clock's, for tests with a fixed day.
    var fixedNow: Date?

    var body: some View {
        GlanceScreen(
            theme: theme, calendar: calendar, weather: weather, family: family, people: people, toDo: toDo,
            countdowns: countdowns, reading: reading, showsScale: showsScale, scaleMoves: scaleMoves,
            openWeather: openWeather, openMember: openMember,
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

#Preview("Paper Night") {
    PaperNight(now: Date.now)
}

#Preview("Dial Night") {
    DialNight(now: Date.now)
}
