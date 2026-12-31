import Foundation

/// How lively the header scene and the weather screens' sky are (#151). The
/// raw values are saved.
public enum WeatherEffects: String, Codable, CaseIterable, Sendable {
    case all
    /// Without the landscape's life: trees, smoke, leaves, petals and lying
    /// snow. The app leaves out the bolt and its flash too.
    case calm
    /// Everything there is, as a picture that doesn't move.
    case still
}

/// The year as the landscape shows it, by the month.
public enum Season: String, Sendable, CaseIterable {
    /// March to August: green trees, and petals in the wind.
    case summer
    /// September to November.
    case autumn
    /// December to February.
    case winter

    /// Turned round south of the equator.
    public init(at date: Date, isSouth: Bool, calendar: Calendar) {
        // The months meant are these, whatever calendar the iPad shows.
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let month = (gregorian.component(.month, from: date) + (isSouth ? 5 : 11)) % 12 + 1
        self = switch month {
        case 3...8: .summer
        case 9...11: .autumn
        default: .winter
        }
    }
}

/// What the wind carries across the scene.
public struct Flight: Hashable, Sendable {
    public enum Kind: String, Sendable, CaseIterable {
        case leaves, petals
        /// Low over the ground, never from the sky: it isn't snowfall.
        case driftingSnow
    }

    public var kind: Kind
    /// How much of it, above 0 to 1.
    public var strength: Double

    public init(kind: Kind, strength: Double) { (self.kind, self.strength) = (kind, strength) }
}

/// What the season, the cold and the wind do to the scene (#151): decided
/// here for every theme, which only draws it.
public struct Landscape: Hashable, Sendable {
    public var season: Season
    /// How hard it blows, in whole m/s: a new minute's figure moves nothing.
    public var wind: Double
    public var snowLies: Bool
    /// The chimneys' smoke, 0 (none) to 1.
    public var smoke: Double
    public var flight: Flight?

    public init(season: Season, wind: Double = 0, snowLies: Bool = false, smoke: Double = 0, flight: Flight? = nil) {
        (self.season, self.wind, self.snowLies) = (season, wind, snowLies)
        (self.smoke, self.flight) = (smoke, flight)
    }

    /// Leaves and dust go up from here on (Beaufort 4 begins at 5.5 m/s).
    static let lifts = 5.0
    /// Snow lies from so many millimetres of it, melted, in `snowMemory`.
    static let lyingSnow = 1.0
    static let snowMemory: TimeInterval = 48 * 3600
    /// It thaws above.
    static let thaw = 1.5

    /// How far a tree's top stands from over its foot, in its heights.
    public var lean: Double { min(wind * 0.024, 0.4) }
    /// How far the top swings to either side of that, in its heights.
    public var sway: Double { 0.012 + min(wind, HeaderScene.fastest) * 0.0035 }
    /// 0 straight up to 1 flat along the roofs, which it never quite is.
    public var smokeTilt: Double { wind / (wind + 5) }

    init(
        season: Season, condition: WeatherCondition, temperature: Double?, wind: WeatherWind?, isWindy: Bool, snowfall: Double
    ) {
        // A gust says a wind of a good half of it. A windy sky without figures
        // is as strong as the scene draws it.
        let force = max(wind?.speed ?? 0, (wind?.gust ?? 0) * 0.6)
        let blows = (force == 0 && isWindy ? 8 : min(force, HeaderScene.fastest)).rounded()
        self.init(season: season, wind: blows)
        if let temperature {
            snowLies = snowfall >= Self.lyingSnow - 0.001 && temperature <= Self.thaw
            // In quarters, for the same reason as the wind.
            smoke = (min(max((9 - temperature) / 4, 0), 1) * 4).rounded(.up) / 4
        }
        flight = flight(under: condition)
    }

    /// Lying snow buries the leaves: whatever the month, it is what drifts.
    private func flight(under condition: WeatherCondition) -> Flight? {
        guard wind >= Self.lifts else { return nil }
        let strength = min(max((wind - 3) / 9, 0), 1)
        if snowLies { return Flight(kind: .driftingSnow, strength: strength) }
        let kind: Flight.Kind
        switch season {
        case .summer: kind = .petals
        case .autumn: kind = .leaves
        case .winter: return nil
        }
        switch condition {
        case .snow, .sleet, .hail, .heavyRain, .thunderstorm: return nil
        // Wet ones stay on the ground.
        case .rain, .drizzle: return Flight(kind: kind, strength: strength * 0.5)
        case .clear, .partlyCloudy, .cloudy, .fog, .windy, .lightning, .unknown: return Flight(kind: kind, strength: strength)
        }
    }
}

extension HeaderScene {
    /// The scene as the Effects setting wants it.
    public func shown(with effects: WeatherEffects) -> HeaderScene {
        guard effects == .calm else { return self }
        var calm = self
        calm.landscape = nil
        return calm
    }
}

// MARK: Snow that fell

extension HourForecast {
    /// Millimetres of the hour's precipitation that fall as snow; none where
    /// the source doesn't say how much.
    var snow: Double {
        guard precipitation == .snow, let amount = precipitationAmount, amount.isFinite, amount > 0 else { return 0 }
        return condition == .sleet ? amount / 2 : amount
    }
}

/// An hour gone by, kept from an earlier report for the snow that lies and
/// for Home's strip.
public struct PastHour: Codable, Equatable, Sendable {
    public var date: Date
    /// Millimetres that fell as snow.
    public var snow: Double
    /// The hour as it was told; nil in one kept by an older build.
    public var hour: HourForecast?
    /// How far that hour spoke for in its own report.
    var end: Date?

    init(date: Date, snow: Double, hour: HourForecast? = nil, end: Date? = nil) {
        self.date = date
        self.snow = snow
        self.hour = hour
        self.end = end
    }

    init(_ hour: HourForecast, until end: Date) {
        self.init(date: hour.date, snow: hour.snow, hour: hour, end: end)
    }
}

extension WeatherReport {
    /// Millimetres that fell as snow in the two days before `date`, by the
    /// hours kept from earlier reports and this one's own up to then.
    func snowfall(before date: Date) -> Double {
        let from = date.addingTimeInterval(-Landscape.snowMemory)
        let known = (past ?? []).map { ($0.date, $0.snow) } + hours.map { ($0.date, $0.snow) }
        return known.reduce(0) { sum, hour in
            guard hour.1 > 0, hour.0 >= from, hour.0 < date else { return sum }
            // The hour underway as far as it has come.
            return sum + hour.1 * min(date.timeIntervalSince(hour.0) / 3600, 1)
        }
    }

    /// With the hours gone by that the report before it knew: two days at
    /// most, only of the same place, and none it forecast over a day ahead.
    public func keepingPast(of older: WeatherReport?) -> WeatherReport {
        guard let older, older.fetchedAt <= fetchedAt, isSamePlace(as: older) else { return self }
        let from = fetchedAt.addingTimeInterval(-Landscape.snowMemory)
        // What this report says of an hour wins.
        let until = min(hours.first?.date ?? fetchedAt, fetchedAt)
        let reach = older.fetchedAt.addingTimeInterval(24 * 3600)
        let lately = zip(older.hours, HomeForecastTrack.ends(of: older.hours.map(\.date)))
            .filter { $0.0.date < reach }.map { PastHour($0, until: $1) }
        let start = older.hours.first?.date ?? .distantFuture
        let kept = ((older.past ?? []).filter { $0.date < start } + lately).filter { $0.date >= from && $0.date < until }
        var report = self
        report.past = kept.isEmpty ? nil : kept
        return report
    }

    /// Another source must say it means the same place.
    private func isSamePlace(as other: WeatherReport) -> Bool {
        if let location, let there = other.location { return location == there }
        return provider == other.provider
    }
}
