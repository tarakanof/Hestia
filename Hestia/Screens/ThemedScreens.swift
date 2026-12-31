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
