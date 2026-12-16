import HestiaKit
import SwiftUI

/// Ambient's weather, bottom left: the temperature, then the condition and
/// "High · Low · Feels", the age once stale, and the source's credit.
struct AmbientWeather: View {
    let report: WeatherReport
    let now: Date
    let age: WeatherRefresh.Age?

    var body: some View {
        HStack(alignment: .top, spacing: 22) {
            Text(degrees(report.now.temperature))
                .font(Frame.number(118))
                .lineLimit(1)
            VStack(alignment: .leading, spacing: 8) {
                ConditionLabel(condition: report.now.condition, daylight: report.now.isDaylight, size: 18)
                Text(highLowText(today: report.today(now, calendar: .autoupdatingCurrent), feelsLike: report.now.feelsLike))
                    .font(Frame.text(19, weight: .regular))
                    .foregroundColor(Frame.mute)
                WeatherAgeMark(age: age, size: 13)
                WeatherAttributionView(report: report)
            }
            .padding(.top, 10)
        }
    }
}

/// The "Next days" card on Paper's and Dial's Home: the coming days, as ruled
/// figures or temperature bars. Frame's Home leaves them to the Weather window
/// (#84).
struct NextDaysCard: View {
    let theme: Theme
    let report: WeatherReport
    let now: Date
    var count = 5

    var body: some View {
        let days = Array(report.days(from: now, calendar: .autoupdatingCurrent).dropFirst().prefix(count))
        if let range = WeatherReport.temperatureRange(days), !days.isEmpty {
            if theme == .paper {
                PaperNextDays(report: report, days: days)
            } else {
                DialNextDays(report: report, days: days, range: range)
            }
        }
    }
}

extension View {
    /// A tap opens the Weather window, where there is a way there.
    @ViewBuilder func opensWeather(_ open: (() -> Void)?) -> some View {
        if let open {
            Button(action: open) { contentShape(Rectangle()) }.buttonStyle(.plain)
        } else {
            self
        }
    }
}
