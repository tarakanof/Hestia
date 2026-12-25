import HestiaKit
import SwiftUI

/// The weather over Home, opened from its temperature. Frame has a screen of
/// its own (#146); Paper and Dial keep the Weather window until theirs (#147).
struct ThemedWeather: View {
    let theme: Theme
    let weather: WeatherModel
    /// The instant drawn instead of the clock's, for tests with a fixed day.
    var fixedNow: Date?
    let close: () -> Void

    var body: some View {
        if theme == .frame {
            WeatherScreen(weather: weather, fixedNow: fixedNow, close: close)
        } else {
            WeatherWindow(weather: weather, fixedNow: fixedNow, close: close)
        }
    }
}

/// The weather screen (#145), full screen over Home. It opens at today and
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
                isLoading: weather.isLoading, problems: weather.problemLines, calendar: calendar, close: close
            )
        }
    }
}

/// The screen for given data, so previews and snapshots can feed it directly.
struct WeatherScreenContent: View {
    let now: Date
    let report: WeatherReport?
    let age: WeatherRefresh.Age?
    let isLoading: Bool
    let problems: [String]
    let calendar: Calendar
    var opensAt = DayLine.Opening()
    let close: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            Frame.paper.ignoresSafeArea()
            if let report {
                DayLine(
                    timeline: WeatherTimeline(report, now: now, calendar: calendar), age: age, calendar: calendar,
                    opensAt: opensAt
                )
            } else {
                empty
            }
        }
        .overlay(alignment: .topTrailing) { closeButton }
        .foregroundColor(Frame.ink)
        .accessibilityAddTraits(.isModal)
    }

    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark")
                .font(.system(size: 20, weight: .semibold))
                .frame(width: 54, height: 54)
                .background(Frame.card, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundColor(Frame.ink)
        .accessibilityLabel(Text("Close"))
        .padding(.top, 20)
        .padding(.trailing, DayLine.margin)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Weather").font(Frame.serif(52))
            FrameRule()
            if isLoading {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Fetching the weather…").font(Frame.serif(28))
                }
            } else {
                if problems.isEmpty { Text("No weather yet.").font(Frame.serif(28)) }
                ForEach(problems, id: \.self) { Text($0).font(Frame.serif(28)) }
                Text("Choose where the weather comes from in Settings › Weather.")
                    .font(Frame.text(18, weight: .regular)).foregroundColor(Frame.mute)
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
