import Foundation
import HestiaKit

/// Launch arguments for checking screens in the simulator. Debug builds only:
/// release builds (what the iPad gets) ignore them.
///
/// - `-simulate-person`: a person is seen at launch, so Glance shows (the fake
///   camera, showing a person unless its file says otherwise).
/// - `-fake-camera`: a fake front camera driven by a file (`FakeCamera`).
/// - `-presence-overlay`: shows the latest presence frame in a corner.
/// - `-sample-calendar`: fictional events instead of the iPad's calendars.
/// - `-sample-home-assistant`: a pretend Home Assistant, signed in, serving
///   the same fictional family's calendars through the real HA client.
/// - `-sample-weather`: fictional weather (rain from 18:00) instead of a real source.
struct DebugOptions {
    var simulatePerson = false
    var fakeCamera = false
    var presenceOverlay = false
    var sampleCalendar = false
    var sampleHomeAssistant = false
    var sampleWeather = false

    static let current = DebugOptions(arguments: ProcessInfo.processInfo.arguments)

    init(arguments: [String]) {
        #if DEBUG
        simulatePerson = arguments.contains("-simulate-person")
        fakeCamera = simulatePerson || arguments.contains("-fake-camera")
        presenceOverlay = arguments.contains("-presence-overlay")
        sampleCalendar = arguments.contains("-sample-calendar")
        sampleHomeAssistant = arguments.contains("-sample-home-assistant")
        sampleWeather = arguments.contains("-sample-weather")
        #endif
    }
}

/// Fictional weather for previews and screenshots: a cold, partly cloudy
/// afternoon with rain from 18:00 to 20:00, and a week ahead (`hours` of it
/// by the hour).
struct SampleWeather: WeatherSource {
    func report() async throws -> WeatherReport { Self.report(now: Date(), hours: 150) }

    static func report(now: Date, calendar: Calendar = .autoupdatingCurrent, hours count: Int = 24) -> WeatherReport {
        let today = calendar.startOfDay(for: now)
        let thisHour = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        func at(_ hour: Int, day: Int = 0) -> Date {
            calendar.date(byAdding: .hour, value: day * 24 + hour, to: today)!
        }
        let week: [(Double, Double, WeatherCondition, Double)] = [
            (9, 2, .rain, 0.8), (7, 1, .rain, 0.6), (5, -1, .cloudy, 0.2), (4, -2, .clear, 0),
            (6, 0, .clear, 0), (8, 3, .partlyCloudy, 0.1), (10, 4, .rain, 0.7), (9, 3, .cloudy, 0.3),
            (7, 2, .snow, 0.5), (6, 1, .partlyCloudy, 0.1),
        ]
        let hours = (0..<count).map { offset -> HourForecast in
            let date = calendar.date(byAdding: .hour, value: offset, to: thisHour)!
            let hour = calendar.component(.hour, from: date)
            // Coldest before dawn, warmest at 14:00.
            let temperature = 4.5 - 3.5 * cos(Double(hour - 3) / 24 * 2 * .pi)
            let rain = date >= at(18) && date < at(20)
            let daylight = (8..<17).contains(hour)
            // A day further on follows its own forecast.
            if offset >= 24 {
                let ahead = week[calendar.dateComponents([.day], from: today, to: date).day ?? 0]
                let wet = ahead.2.precipitation != nil && (6..<15).contains(hour)
                let warmth = (temperature - 1) / 7
                return HourForecast(
                    date: date, temperature: ahead.1 + (ahead.0 - ahead.1) * warmth,
                    condition: wet ? ahead.2 : ahead.2.precipitation == nil ? ahead.2 : .cloudy,
                    precipitationChance: ahead.3, isDaylight: daylight,
                    precipitationAmount: wet ? 0.3 + 2 * sin(Double(hour - 5) / 10 * .pi) : 0,
                    feelsLike: ahead.1 + (ahead.0 - ahead.1) * warmth - 3, wind: WeatherWind(speed: 5, gust: Double(8 + hour % 7), direction: 120)
                )
            }
            return HourForecast(
                date: date, temperature: temperature,
                condition: rain ? .rain : (daylight ? (hour < 13 ? .partlyCloudy : .cloudy) : .clear),
                precipitationChance: rain ? 0.8 : 0.1, isDaylight: daylight, precipitationAmount: rain ? 1.2 : 0,
                feelsLike: temperature - 2, cloudCover: rain ? 1 : 0.4, wind: WeatherWind(speed: 4, gust: 7, direction: 120)
            )
        }
        let days = week.enumerated().map { day, entry in
            DayForecast(
                date: at(0, day: day), high: entry.0, low: entry.1, condition: entry.2,
                precipitationChance: entry.3,
                sunrise: calendar.date(byAdding: .minute, value: 7 * 60 + 21, to: at(0, day: day)),
                sunset: calendar.date(byAdding: .minute, value: 16 * 60 + 2, to: at(0, day: day)),
                precipitationAmount: entry.3 >= 0.5 ? entry.3 * 3 : 0
            )
        }
        return WeatherReport(
            now: WeatherNow(
                temperature: 6, condition: .partlyCloudy, feelsLike: 4, isDaylight: true, cloudCover: 0.4,
                wind: WeatherWind(speed: 4, gust: 7, direction: 120)
            ),
            hours: hours, days: days, provider: .sample, fetchedAt: now,
            attribution: WeatherAttribution(text: "Sample weather"),
            location: WeatherLocation(latitude: 51.48, longitude: 0)  // Greenwich
        )
    }
}

extension WeatherModel {
    /// Sample weather only, for previews and `-sample-weather`.
    static var preview: WeatherModel {
        WeatherModel(
            makeSource: { _, _ in SampleWeather() },
            isSignedIn: { false },
            settingsStore: DefaultsWeatherSettings(),
            cache: SampleWeatherCache(),
            plan: { _, _ in [.sample] }
        )
    }
}

/// Starts with sample weather and keeps nothing.
private struct SampleWeatherCache: WeatherCache {
    func load() -> WeatherReport? { SampleWeather.report(now: Date(), hours: 150) }
    func save(_ report: WeatherReport) {}
    func clear() {}
}
