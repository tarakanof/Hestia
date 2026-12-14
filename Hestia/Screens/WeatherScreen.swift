import HestiaKit
import SwiftUI

/// The Weather screen, opened from Home's weather (Frame theme): now, today by
/// the hour, and the week.
struct WeatherScreen: View {
    @ObservedObject var weather: WeatherModel

    var body: some View {
        TimelineView(.everyMinute) { context in
            WeatherContent(
                now: context.date,
                report: weather.shown(at: context.date),
                age: weather.age(at: context.date),
                isLoading: weather.isLoading,
                problems: weather.problemLines,
                calendar: .autoupdatingCurrent
            )
        }
    }
}

/// The Weather layout for given data, so previews can feed it directly.
struct WeatherContent: View {
    let now: Date
    let report: WeatherReport?
    let age: WeatherRefresh.Age?
    let isLoading: Bool
    let problems: [String]
    let calendar: Calendar

    var body: some View {
        Group {
            if let report {
                content(report)
            } else {
                empty
            }
        }
        .padding(.horizontal, 36)
        .padding(.top, 24)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Frame.paper.ignoresSafeArea())
        .foregroundColor(Frame.ink)
    }

    private func content(_ report: WeatherReport) -> some View {
        let today = report.today(now, calendar: calendar)
        let days = Array(report.days(from: now, calendar: calendar).prefix(8))
        return HStack(alignment: .top, spacing: 28) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    HStack(alignment: .top, spacing: 20) {
                        Text(degrees(report.now.temperature))
                            .font(Frame.number(150))
                            .lineLimit(1)
                            .fixedSize()
                        VStack(alignment: .leading, spacing: 8) {
                            ConditionLabel(condition: report.now.condition, daylight: report.now.isDaylight, size: 20)
                                // A long one takes a second line.
                                .fixedSize(horizontal: false, vertical: true)
                            Text(highLowText(today: today, feelsLike: report.now.feelsLike))
                                .font(Frame.text(19, weight: .regular))
                                .foregroundColor(Frame.mute)
                                .fixedSize(horizontal: false, vertical: true)
                            if let today, let sunrise = today.sunrise, let sunset = today.sunset {
                                HStack(spacing: 14) {
                                    Label(hourText(sunrise), systemImage: "sunrise")
                                    Label(hourText(sunset), systemImage: "sunset")
                                }
                                .font(Frame.text(17, weight: .medium))
                                .foregroundColor(Frame.mute)
                                .fixedSize()
                            }
                        }
                        .padding(.top, 22)
                    }
                    Spacer(minLength: 0)
                }
                FrameRule().padding(.top, 8)
                sectionLabel(String(localized: "Today by the hour"), detail: now.formatted(.dateTime.day().month(.wide)))
                    .padding(.top, 18)
                let hours = report.hours(from: now, count: 24)
                if hours.isEmpty {
                    Text("No hourly forecast from this source.")
                        .font(Frame.serif(22)).foregroundColor(Frame.mute).padding(.top, 12)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HourlyStrip(hours: hours, width: 84, showsChance: true, scale: 1.4)
                    }
                    .padding(.top, 16)
                }
                Spacer(minLength: 12)
                HStack {
                    Spacer()
                    WeatherNoteView(note: WeatherNote(report, now: now), size: 52)
                }
                Spacer(minLength: 12)
                HStack(spacing: 18) {
                    WeatherAttributionView(report: report, showsLegalLink: true)
                    Spacer()
                    WeatherAgeMark(age: age, always: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 0) {
                Text("THE WEEK").font(Frame.caps(14)).tracking(1).foregroundColor(Frame.mute)
                    .padding(.bottom, 8)
                if let range = WeatherReport.temperatureRange(days), !days.isEmpty {
                    ForEach(days, id: \.date) { day in
                        Divider().overlay(Frame.hairline)
                        DayBarRow(
                            day: day, range: range, isToday: calendar.isDate(day.date, inSameDayAs: now),
                            size: 18, showsChance: true
                        )
                        .padding(.vertical, 10)
                    }
                } else {
                    Text("No daily forecast from this source.")
                        .font(Frame.serif(20)).foregroundColor(Frame.mute)
                }
            }
            .padding(22)
            .background(Frame.card, in: RoundedRectangle(cornerRadius: 20))
            .frame(width: 390, alignment: .top)
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Weather").font(Frame.serif(60))
            FrameRule()
            if isLoading {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Fetching the weather…").font(Frame.serif(28))
                }
            } else {
                if problems.isEmpty {
                    Text("No weather yet.").font(Frame.serif(28))
                }
                ForEach(problems, id: \.self) { line in
                    Text(line).font(Frame.serif(28))
                }
                Text("Choose where the weather comes from in Settings › Weather.")
                    .font(Frame.text(18, weight: .regular)).foregroundColor(Frame.mute)
            }
            Spacer()
        }
    }

    private func sectionLabel(_ label: String, detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label.uppercased()).font(Frame.caps(15)).tracking(1)
            Text(detail).font(Frame.serif(22)).foregroundColor(Frame.mute)
        }
    }
}

#Preview("Weather") {
    WeatherContent(
        now: .now, report: SampleWeather.report(now: .now), age: .fresh, isLoading: false,
        problems: [], calendar: .autoupdatingCurrent
    )
}
