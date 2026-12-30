import CoreLocation
import Foundation
import HestiaKit
import WeatherKit

/// Weather from Apple's WeatherKit for a fixed location. Needs the WeatherKit
/// capability and App Service on the App ID (Apple developer portal), and the
/// `com.apple.developer.weatherkit` entitlement (`Config/Hestia.entitlements`).
struct AppleWeather: HestiaKit.WeatherSource {
    /// Where the panel is: a city chosen in Settings, or Home Assistant's home.
    let location: @Sendable () async throws -> WeatherLocation
    var now: @Sendable () -> Date = { Date() }

    /// The hours to ask for: the rest of six days, as the weather screen shows
    /// (#146), and the night after the last (#148). Without dates Apple gives
    /// 25 hours; with them up to 240.
    static func hours(from now: Date, calendar: Calendar = .autoupdatingCurrent) -> DateInterval {
        let start = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        let end = calendar.date(byAdding: .day, value: 6, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(6 * 86400)
        // By the wall clock: that night may have five hours, or seven.
        let morning = calendar.date(bySettingHour: 6, minute: 0, second: 0, of: end) ?? end.addingTimeInterval(6 * 3600)
        return DateInterval(start: start, end: morning)
    }

    func report() async throws -> WeatherReport {
        let place = try await location()
        let hours = Self.hours(from: now())
        let service = WeatherService.shared
        let (current, hourly, daily) = try await service.weather(
            for: CLLocation(latitude: place.latitude, longitude: place.longitude),
            including: .current, .hourly(startDate: hours.start, endDate: hours.end), .daily
        )
        let attribution = try? await service.attribution
        return WeatherReport(
            now: WeatherNow(
                temperature: current.temperature.celsius,
                condition: HestiaKit.WeatherCondition(current.condition),
                feelsLike: WeatherAmount.celsius(current.apparentTemperature.celsius),
                isDaylight: current.isDaylight,
                cloudCover: WeatherAmount.share(current.cloudCover),
                wind: HestiaKit.WeatherWind(current.wind)
            ),
            hours: hourly.forecast.map {
                HourForecast(
                    date: $0.date, temperature: $0.temperature.celsius,
                    condition: HestiaKit.WeatherCondition($0.condition),
                    precipitationChance: $0.precipitationChance, isDaylight: $0.isDaylight,
                    precipitationAmount: WeatherAmount.millimetres($0.precipitationAmount.converted(to: .millimeters).value),
                    feelsLike: WeatherAmount.celsius($0.apparentTemperature.celsius),
                    cloudCover: WeatherAmount.share($0.cloudCover),
                    wind: HestiaKit.WeatherWind($0.wind)
                )
            },
            days: daily.forecast.map {
                DayForecast(
                    date: $0.date, high: $0.highTemperature.celsius, low: $0.lowTemperature.celsius,
                    condition: HestiaKit.WeatherCondition($0.condition),
                    precipitationChance: $0.precipitationChance,
                    sunrise: $0.sun.sunrise, sunset: $0.sun.sunset,
                    precipitationAmount: WeatherAmount.millimetres($0.precipitationAmount.converted(to: .millimeters).value)
                )
            },
            provider: .apple,
            fetchedAt: now(),
            attribution: HestiaKit.WeatherAttribution(
                text: attribution?.serviceName ?? "Apple Weather",
                markLight: attribution?.combinedMarkLightURL,
                markDark: attribution?.combinedMarkDarkURL,
                legalPage: attribution?.legalPageURL ?? URL(string: "https://weatherkit.apple.com/legal-attribution.html")
            ),
            location: place
        )
    }
}

/// Why Apple Weather said no, in the kinds Settings explains.
enum AppleWeatherFailure {
    /// The App ID lacks WeatherKit (portal step), or the build isn't signed for it.
    static func isNotAllowed(_ error: Error) -> Bool {
        if let error = error as? WeatherKit.WeatherError, case .permissionDenied = error { return true }
        // Before the App Service is on, WeatherKit's auth daemon fails with
        // WDSJWTAuthenticatorServiceListener errors instead.
        let text = String(describing: error)
        return text.contains("WDSJWTAuthenticator") || text.contains("authenticat")
    }
}

private extension Measurement where UnitType == UnitTemperature {
    var celsius: Double { converted(to: .celsius).value }
}

extension HestiaKit.WeatherWind {
    init?(_ wind: Wind) {
        self.init(
            speed: wind.speed.converted(to: .metersPerSecond).value,
            gust: wind.gust?.converted(to: .metersPerSecond).value,
            // Where it comes from, as Home Assistant's bearing.
            direction: wind.direction.converted(to: .degrees).value
        )
    }
}

extension HestiaKit.WeatherCondition {
    init(_ condition: WeatherKit.WeatherCondition) {
        switch condition {
        case .clear, .mostlyClear, .hot, .frigid: self = .clear
        case .partlyCloudy: self = .partlyCloudy
        case .mostlyCloudy, .cloudy: self = .cloudy
        case .foggy, .haze, .smoky, .blowingDust: self = .fog
        case .windy, .breezy: self = .windy
        case .drizzle, .freezingDrizzle: self = .drizzle
        case .rain, .sunShowers, .freezingRain: self = .rain
        case .heavyRain, .tropicalStorm, .hurricane: self = .heavyRain
        case .thunderstorms, .isolatedThunderstorms, .scatteredThunderstorms, .strongStorms: self = .thunderstorm
        case .snow, .heavySnow, .flurries, .sunFlurries, .blizzard, .blowingSnow: self = .snow
        case .sleet, .wintryMix: self = .sleet
        case .hail: self = .hail
        @unknown default: self = .unknown
        }
    }
}
