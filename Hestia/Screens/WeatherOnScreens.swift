import HestiaKit
import SwiftUI

/// Ambient's weather: the temperature, then the condition and
/// "High · Low · Feels" and the age once stale.
struct AmbientWeather: View {
    @Environment(\.pageLook) private var look
    let report: WeatherReport
    let now: Date
    let age: WeatherRefresh.Age?
    let ink: Color

    var body: some View {
        HStack(alignment: .center, spacing: 18) {
            Text(degrees(report.now.temperature))
                .font(look.number(74))
                .lineLimit(1)
            VStack(alignment: .leading, spacing: 8) {
                ConditionLabel(condition: report.now.condition, daylight: report.now.isDaylight, size: 18)
                Text(highLowText(today: report.today(now, calendar: .autoupdatingCurrent), feelsLike: report.now.feelsLike))
                    .font(look.text(17, weight: .regular))
                WeatherAgeMark(age: age, size: 13, tint: ink)
            }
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
