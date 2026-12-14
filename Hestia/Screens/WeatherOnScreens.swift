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

/// Glance's weather, next to the clock: temperature, condition, high and low,
/// and the next hours with rain shaded.
struct GlanceWeather: View {
    let report: WeatherReport
    let now: Date
    let age: WeatherRefresh.Age?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 14) {
                Text(degrees(report.now.temperature))
                    .font(Frame.number(92))
                    .lineLimit(1)
                VStack(alignment: .leading, spacing: 4) {
                    ConditionLabel(condition: report.now.condition, daylight: report.now.isDaylight, size: 15)
                    Text(highLowText(today: report.today(now, calendar: .autoupdatingCurrent), feelsLike: nil))
                        .font(Frame.text(15, weight: .regular))
                        .foregroundColor(Frame.mute)
                    WeatherAgeMark(age: age, size: 12)
                }
                .padding(.top, 8)
            }
            HourlyStrip(hours: report.hours(from: now, count: 6), width: 54)
        }
    }
}

/// Glance's "Next days" card: the coming days as temperature bars.
struct NextDaysCard: View {
    let report: WeatherReport
    let now: Date
    var count = 5

    var body: some View {
        let days = Array(report.days(from: now, calendar: .autoupdatingCurrent).dropFirst().prefix(count))
        if let range = WeatherReport.temperatureRange(days), !days.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("NEXT DAYS").font(Frame.caps(13)).tracking(1).foregroundColor(Frame.mute)
                    Spacer()
                    WeatherAttributionView(report: report)
                }
                .padding(.bottom, 6)
                ForEach(days, id: \.date) { day in
                    Divider().overlay(Frame.hairline)
                    DayBarRow(day: day, range: range, isToday: false, size: 15)
                        .padding(.vertical, 6)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(Frame.card, in: RoundedRectangle(cornerRadius: 20))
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
