import HestiaKit
import SwiftUI

/// Ambient's weather, bottom left: the temperature, then the condition and
/// "High · Low · Feels" and the age once stale.
struct AmbientWeather: View {
    let report: WeatherReport
    let now: Date
    let age: WeatherRefresh.Age?

    var body: some View {
        HStack(alignment: .top, spacing: 22) {
            Text(degrees(report.now.temperature))
                .font(Frame.number(96))
                .lineLimit(1)
            VStack(alignment: .leading, spacing: 8) {
                ConditionLabel(condition: report.now.condition, daylight: report.now.isDaylight, size: 18)
                Text(highLowText(today: report.today(now, calendar: .autoupdatingCurrent), feelsLike: report.now.feelsLike))
                    .font(Frame.text(19, weight: .regular))
                    .foregroundColor(Frame.mute)
                WeatherAgeMark(age: age, size: 13)
            }
            .padding(.top, 10)
        }
    }
}

extension View {
    /// A tap opens the weather screen, where there is a way there.
    @ViewBuilder func opensWeather(_ open: (() -> Void)?) -> some View {
        if let open {
            Button(action: open) { contentShape(Rectangle()) }.buttonStyle(.plain)
        } else {
            self
        }
    }
}
