import Foundation

/// The sky, in the few kinds Hestia draws. Every source maps onto these.
public enum WeatherCondition: String, Codable, Equatable, Sendable, CaseIterable {
    case clear, partlyCloudy, cloudy, fog, windy
    /// Lightning without rain.
    case lightning
    case drizzle, rain, heavyRain, thunderstorm
    case snow, sleet, hail
    case unknown

    /// What falls, if anything: rain (wet) or snow (white).
    public var precipitation: Precipitation? {
        switch self {
        case .drizzle, .rain, .heavyRain, .thunderstorm, .hail: .rain
        case .snow, .sleet: .snow
        case .clear, .partlyCloudy, .cloudy, .fog, .windy, .lightning, .unknown: nil
        }
    }

    /// Home Assistant's weather conditions
    /// (developers.home-assistant.io/docs/core/entity/weather). An unknown one
    /// is kept as `.unknown`, not refused: HA adds conditions over time.
    public init(homeAssistant value: String) {
        switch value {
        case "sunny", "clear-night": self = .clear
        case "partlycloudy": self = .partlyCloudy
        case "cloudy": self = .cloudy
        case "fog": self = .fog
        case "windy", "windy-variant": self = .windy
        case "rainy": self = .rain
        case "pouring": self = .heavyRain
        case "lightning": self = .lightning
        case "lightning-rainy": self = .thunderstorm
        case "snowy": self = .snow
        case "snowy-rainy": self = .sleet
        case "hail": self = .hail
        default: self = .unknown
        }
    }
}

public enum Precipitation: String, Codable, Equatable, Sendable {
    case rain, snow
}

/// The wind, in metres per second. At least one of the two is known.
public struct WeatherWind: Codable, Equatable, Sendable {
    public var speed: Double?
    public var gust: Double?
    /// Where it comes from, in degrees from north through east, 0 to 360; nil
    /// when the source doesn't say.
    public var direction: Double?

    /// Leaves out a reading that can't be a wind (negative, not a number, or
    /// beyond the strongest gust ever measured, 113 m/s) and a gust slower
    /// than the wind; nil when nothing is left. A direction that can't be one
    /// is left out, and without a speed or a gust it isn't a wind.
    public init?(speed: Double?, gust: Double?, direction: Double? = nil) {
        func possible(_ value: Double) -> Bool { value.isFinite && (0...120).contains(value) }
        self.speed = speed.flatMap { possible($0) ? $0 : nil }
        self.gust = gust.flatMap { possible($0) ? $0 : nil }
        if let speed = self.speed, let gust = self.gust, gust < speed { self.gust = nil }
        if self.speed == nil, self.gust == nil { return nil }
        self.direction = direction.flatMap { (0...360).contains($0) ? $0 : nil }
    }

    public enum Compass: Int, CaseIterable, Sendable {
        case north, northEast, east, southEast, south, southWest, west, northWest
    }

    /// The nearest of eight points it comes from.
    public var compass: Compass? {
        direction.flatMap { Compass(rawValue: Int(($0 / 45).rounded()) % 8) }
    }

    /// Which way it blows across a sky seen looking south, as the sun crosses
    /// it from the left: an easterly to the right, a westerly to the left. Nil
    /// when nobody says, or when it blows nearly along the view.
    public var blowsLeft: Bool? {
        direction.flatMap { direction in
            let right = sin(direction * .pi / 180)
            return abs(right) < 0.1 ? nil : right < 0
        }
    }
}

/// The weather now. Temperatures are in degrees Celsius throughout HestiaKit;
/// views convert them to the region's unit (`WeatherText`).
public struct WeatherNow: Codable, Equatable, Sendable {
    public var temperature: Double
    public var condition: WeatherCondition
    public var feelsLike: Double?
    /// Nil when the source doesn't say; views then assume daylight.
    public var isDaylight: Bool?
    /// 0 (none) to 1, when the source gives it.
    public var cloudCover: Double?
    /// Nil when the source doesn't say: not the same as calm.
    public var wind: WeatherWind?

    public init(
        temperature: Double, condition: WeatherCondition, feelsLike: Double? = nil, isDaylight: Bool? = nil,
        cloudCover: Double? = nil, wind: WeatherWind? = nil
    ) {
        self.temperature = temperature
        self.condition = condition
        self.feelsLike = feelsLike
        self.isDaylight = isDaylight
        self.cloudCover = cloudCover
        self.wind = wind
    }
}

/// One hour of forecast, starting at `date`.
public struct HourForecast: Codable, Equatable, Sendable {
    public var date: Date
    public var temperature: Double
    public var condition: WeatherCondition
    /// 0 to 1, when the source gives it.
    public var precipitationChance: Double?
    public var isDaylight: Bool?
    /// Millimetres expected in the hour, when the source gives it.
    public var precipitationAmount: Double?
    public var feelsLike: Double?
    /// 0 (none) to 1, when the source gives it.
    public var cloudCover: Double?
    /// Nil when the source doesn't say: not the same as calm.
    public var wind: WeatherWind?

    public init(
        date: Date, temperature: Double, condition: WeatherCondition,
        precipitationChance: Double? = nil, isDaylight: Bool? = nil, precipitationAmount: Double? = nil,
        feelsLike: Double? = nil, cloudCover: Double? = nil, wind: WeatherWind? = nil
    ) {
        self.date = date
        self.temperature = temperature
        self.condition = condition
        self.precipitationChance = precipitationChance
        self.isDaylight = isDaylight
        self.precipitationAmount = precipitationAmount
        self.feelsLike = feelsLike
        self.cloudCover = cloudCover
        self.wind = wind
    }

    /// Rain or snow is expected: the sky says so, or the chance is at least even
    /// under a sky that isn't clear (a clear sky wins over the chance).
    public var precipitation: Precipitation? {
        if let kind = condition.precipitation { return kind }
        guard condition != .clear, let chance = precipitationChance, chance >= 0.5 else { return nil }
        return temperature <= 0 ? .snow : .rain
    }
}

/// One day of forecast; `date` is the start of that day.
public struct DayForecast: Codable, Equatable, Sendable {
    public var date: Date
    public var high: Double
    /// Some Home Assistant integrations give no low.
    public var low: Double?
    public var condition: WeatherCondition
    public var precipitationChance: Double?
    public var sunrise: Date?
    public var sunset: Date?
    /// Millimetres expected in the day, when the source gives it.
    public var precipitationAmount: Double?

    public init(
        date: Date, high: Double, low: Double?, condition: WeatherCondition,
        precipitationChance: Double? = nil, sunrise: Date? = nil, sunset: Date? = nil,
        precipitationAmount: Double? = nil
    ) {
        self.date = date
        self.high = high
        self.low = low
        self.condition = condition
        self.precipitationChance = precipitationChance
        self.sunrise = sunrise
        self.sunset = sunset
        self.precipitationAmount = precipitationAmount
    }
}

/// The next sunrise and sunset after a report was fetched, from a source that
/// knows the sun apart from its days (Home Assistant). At least one is known.
public struct WeatherSun: Codable, Equatable, Sendable {
    public var nextSunrise: Date?
    public var nextSunset: Date?

    public init(nextSunrise: Date?, nextSunset: Date?) {
        self.nextSunrise = nextSunrise
        self.nextSunset = nextSunset
    }
}

/// Where the weather came from.
public enum WeatherProvider: String, Codable, Equatable, Sendable {
    case apple, homeAssistant, sample
}

/// What a source asks to be credited with. Apple Weather needs its mark and a
/// link to its legal page wherever its data shows; Home Assistant integrations
/// carry a line of text.
public struct WeatherAttribution: Codable, Equatable, Sendable {
    public var text: String?
    public var markLight: URL?
    public var markDark: URL?
    public var legalPage: URL?

    public init(text: String? = nil, markLight: URL? = nil, markDark: URL? = nil, legalPage: URL? = nil) {
        self.text = text
        self.markLight = markLight
        self.markDark = markDark
        self.legalPage = legalPage
    }
}

/// One answer from a weather source, kept as a whole with the time it was
/// fetched, so the panel can show it (with its age) while offline.
public struct WeatherReport: Codable, Equatable, Sendable {
    public var now: WeatherNow
    public var hours: [HourForecast]
    public var days: [DayForecast]
    public var provider: WeatherProvider
    public var fetchedAt: Date
    public var attribution: WeatherAttribution?
    /// Nil when the days say it, or nobody does.
    public var sun: WeatherSun?
    /// Roughly where the weather is, for the Moon's place in the sky; nil when
    /// nobody knows. The report is kept in a file, so it has whole degrees only,
    /// never the home's own place. Still never logged.
    public private(set) var location: WeatherLocation?
    /// Hours gone by, two days of them at most, for the snow that lies (#151);
    /// nil when no earlier report told of any. See `keepingPast`.
    public internal(set) var past: [PastHour]?

    public init(
        now: WeatherNow, hours: [HourForecast], days: [DayForecast],
        provider: WeatherProvider, fetchedAt: Date, attribution: WeatherAttribution? = nil, sun: WeatherSun? = nil,
        location: WeatherLocation? = nil
    ) {
        self.now = now
        self.hours = hours.sorted { $0.date < $1.date }
        self.days = days.sorted { $0.date < $1.date }
        self.provider = provider
        self.fetchedAt = fetchedAt
        self.attribution = attribution
        self.sun = sun
        self.location = location?.rough
    }

    /// Up to `count` hours, from the one underway at `now`.
    public func hours(from now: Date, count: Int) -> [HourForecast] {
        Array(hours.filter { $0.date.addingTimeInterval(3600) > now }.prefix(count))
    }

    /// The days from today on.
    public func days(from now: Date, calendar: Calendar) -> [DayForecast] {
        let today = calendar.startOfDay(for: now)
        return days.filter { calendar.startOfDay(for: $0.date) >= today }
    }

    public func today(_ now: Date, calendar: Calendar) -> DayForecast? {
        days.first { calendar.isDate($0.date, inSameDayAs: now) }
    }

    /// The lowest low and highest high, for drawing every day's bar on one scale.
    public static func temperatureRange(_ days: [DayForecast]) -> ClosedRange<Double>? {
        let values = days.flatMap { [$0.high] + ($0.low.map { [$0] } ?? []) }
        guard let low = values.min(), let high = values.max() else { return nil }
        return low...high
    }
}

/// Coordinates for a weather source that needs them (Apple Weather).
public struct WeatherLocation: Codable, Equatable, Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double

    /// Nil unless the coordinates are on Earth.
    public init?(latitude: Double, longitude: Double) {
        guard latitude.isFinite, longitude.isFinite,
              (-90...90).contains(latitude), (-180...180).contains(longitude)
        else { return nil }
        self.latitude = latitude
        self.longitude = longitude
    }

    /// To the whole degree, some 100 km: the Moon rises within minutes of its time.
    var rough: WeatherLocation? {
        WeatherLocation(latitude: latitude.rounded(), longitude: longitude.rounded())
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let latitude = try container.decode(Double.self, forKey: .latitude)
        let longitude = try container.decode(Double.self, forKey: .longitude)
        guard let valid = WeatherLocation(latitude: latitude, longitude: longitude) else {
            throw DecodingError.dataCorruptedError(forKey: .latitude, in: container, debugDescription: "Not on Earth")
        }
        self = valid
    }
}

/// Fetches a fresh report. Apple Weather and Home Assistant in the app, fakes
/// in tests.
public protocol WeatherSource: Sendable {
    func report() async throws -> WeatherReport
}

/// Why a source gave no weather. Logged by kind; carries no data.
public enum WeatherError: Error, Equatable, Sendable {
    /// No location for a source that needs one.
    case noLocation
    /// Home Assistant has no `weather.*` entity, or not the chosen one.
    case noEntity
    /// The answer didn't look like weather (fail closed).
    case malformed
    /// The service answered with an error status.
    case server(Int)
    /// Home Assistant isn't signed in.
    case signedOut
}
