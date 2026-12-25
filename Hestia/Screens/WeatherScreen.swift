import HestiaKit
import SwiftUI

/// The weather over Home, opened from its temperature, in the theme's look.
struct ThemedWeather: View {
    let theme: Theme
    let weather: WeatherModel
    /// The instant drawn instead of the clock's, for tests with a fixed day.
    var fixedNow: Date?
    let close: () -> Void

    var body: some View {
        WeatherScreen(weather: weather, fixedNow: fixedNow, close: close)
            .environment(\.weatherLook, WeatherLook(theme))
            // The system's spinner and controls are light on Dial's dark page.
            .environment(\.colorScheme, theme == .dial ? .dark : .light)
    }
}

/// The weather screen (#145), full screen over Home, in the form chosen in
/// Settings › Weather. It opens at today and
/// now each time: what a finger chose goes with the view.
struct WeatherScreen: View {
    @ObservedObject var weather: WeatherModel
    var fixedNow: Date?
    var calendar = Calendar.autoupdatingCurrent
    let close: () -> Void

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = fixedNow ?? context.date
            WeatherScreenContent(
                now: now, report: weather.shown(at: now), age: weather.age(at: now),
                isLoading: weather.isLoading, problems: weather.problemLines, calendar: calendar,
                style: weather.settings.screen, warnings: weather.warnings.warnings.upcoming(at: now), close: close
            )
        }
    }
}

/// The screen for given data, so previews and snapshots can feed it directly.
struct WeatherScreenContent: View {
    @Environment(\.weatherLook) private var look
    let now: Date
    let report: WeatherReport?
    let age: WeatherRefresh.Age?
    let isLoading: Bool
    let problems: [String]
    let calendar: Calendar
    var style = WeatherScreenStyle.dayLine
    var opensAt = DayLine.Opening()
    var columnsOpenAt = WeatherColumns.Opening()
    var skyOpensAt = LivingSky.Opening()
    /// Those not over, the worst first (#155).
    var warnings: [WeatherWarning] = []
    @State var showsWarnings = false
    let close: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            look.page.ignoresSafeArea()
            if let report {
                let timeline = WeatherTimeline(report, now: now, calendar: calendar)
                switch style {
                case .dayLine: DayLine(timeline: timeline, age: age, calendar: calendar, warnings: warnings, openWarnings: openWarnings, opensAt: opensAt)
                case .livingSky: LivingSky(timeline: timeline, age: age, calendar: calendar, warnings: warnings, openWarnings: openWarnings, opensAt: skyOpensAt)
                case .columns: WeatherColumns(timeline: timeline, age: age, calendar: calendar, warnings: warnings, openWarnings: openWarnings, opensAt: columnsOpenAt)
                }
            } else {
                empty
            }
        }
        .overlay(alignment: .topTrailing) { closeButton }
        .overlay {
            if showsWarnings, !warnings.isEmpty {
                WarningSheet(warnings: warnings, now: now, calendar: calendar) { showsWarnings = false }.transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: Motion.tab), value: showsWarnings)
        // The last one ran out: another mustn't open the sheet by itself.
        .onChange(of: warnings.isEmpty) { if $0 { showsWarnings = false } }
        .foregroundColor(look.ink)
        .accessibilityAddTraits(.isModal)
    }

    private func openWarnings() {
        showsWarnings = true
        Log.display.notice("weather warnings opened: \(warnings.count, privacy: .public)")
    }

    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark")
                .font(.system(size: 20, weight: .semibold))
                .frame(width: 54, height: 54)
                .background(look.button, in: Circle())
                .overlay(Circle().strokeBorder(look.ink, lineWidth: look.isRuled ? 1 : 0))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundColor(look.ink)
        .accessibilityLabel(Text("Close"))
        .padding(.top, 20)
        .padding(.trailing, DayLine.margin)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Weather").font(look.serif(52))
            Rectangle().fill(look.ink).frame(height: look.isRuled ? 1 : 3)
            if isLoading {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Fetching the weather…").font(look.serif(28))
                }
            } else {
                if problems.isEmpty { Text("No weather yet.").font(look.serif(28)) }
                ForEach(problems, id: \.self) { Text($0).font(look.serif(28)) }
                Text("Choose where the weather comes from in Settings › Weather.")
                    .font(look.text(18, weight: .regular)).foregroundColor(look.mute)
            }
            if let worst = warnings.first {
                WarningStrip(
                    warning: worst, others: Array(warnings.dropFirst()), when: WarningText.when(worst, now: now, calendar: calendar),
                    open: openWarnings
                )
                .padding(.top, 10)
            }
        }
        .padding(.horizontal, 34)
        // Clear of the close button.
        .padding(.top, 84)
    }
}

#Preview("Weather screen") {
    WeatherScreenContent(
        now: .now, report: SampleWeather.report(now: .now, hours: 150), age: .fresh, isLoading: false,
        problems: [], calendar: .autoupdatingCurrent, close: {}
    )
}
