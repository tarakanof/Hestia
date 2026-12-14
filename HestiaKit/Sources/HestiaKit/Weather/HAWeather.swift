import Foundation

/// A `weather.*` entity in Home Assistant, for the Settings picker.
public struct HAWeatherEntity: Equatable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String?

    public init(id: String, name: String?) {
        self.id = id
        self.name = name
    }
}

/// Reads Home Assistant's weather (developers.home-assistant.io: REST API and
/// the weather entity): the entity's state and attributes for now, and the
/// `weather.get_forecasts` action, called with `return_response`, for the hours
/// and days. Strict: anything that doesn't look like weather fails the whole
/// read (fail closed).
public enum HAWeather {
    /// `weather.` and a lowercase object id; nothing that could change the path.
    public static func isEntityID(_ id: String) -> Bool {
        guard id.hasPrefix("weather."), id.count > 8 else { return false }
        return id.dropFirst(8).allSatisfy { ($0.isASCII && ($0.isLowercase || $0.isNumber)) || $0 == "_" }
    }

    /// The weather entities in `GET /api/states`, sorted by id.
    public static func entities(fromStates data: Data) throws -> [HAWeatherEntity] {
        struct State: Decodable {
            var entity_id: String
            var attributes: [String: LooseJSONValue]?
        }
        guard let states = try? JSONDecoder().decode([State].self, from: data) else { throw WeatherError.malformed }
        return states
            .filter { isEntityID($0.entity_id) }
            .map { HAWeatherEntity(id: $0.entity_id, name: $0.attributes?["friendly_name"]?.string) }
            .sorted { $0.id < $1.id }
    }

    /// What `GET /api/states/<entity>` says about the weather now.
    struct Current {
        var now: WeatherNow
        var unit: UnitTemperature
        /// Millimetres in one unit of the forecast's `precipitation`; nil when
        /// the entity names no unit Hestia knows, and amounts are left out.
        var precipitationScale: Double?
        var supportsDaily: Bool
        var supportsHourly: Bool
        var attribution: String?
    }

    static func current(fromState data: Data) throws -> Current {
        struct State: Decodable {
            var state: String
            var attributes: [String: LooseJSONValue]
        }
        guard let entity = try? JSONDecoder().decode(State.self, from: data),
              !["unavailable", "unknown"].contains(entity.state),
              let unit = unit(entity.attributes["temperature_unit"]?.string),
              let temperature = entity.attributes["temperature"]?.number
        else { throw WeatherError.malformed }
        // A bit field: a whole, non-negative number, or the entity is refused.
        guard let features = Int(exactly: entity.attributes["supported_features"]?.number ?? 0), features >= 0
        else { throw WeatherError.malformed }
        return Current(
            now: WeatherNow(
                temperature: celsius(temperature, unit),
                condition: WeatherCondition(homeAssistant: entity.state),
                feelsLike: entity.attributes["apparent_temperature"]?.number.map { celsius($0, unit) },
                isDaylight: entity.state == "clear-night" ? false : nil
            ),
            unit: unit,
            precipitationScale: precipitationScale(entity.attributes["precipitation_unit"]?.string),
            supportsDaily: features & 1 != 0,
            supportsHourly: features & 2 != 0,
            attribution: entity.attributes["attribution"]?.string
        )
    }

    /// One forecast entry, as the action returns it.
    struct Entry {
        var date: Date
        var condition: WeatherCondition
        var temperature: Double
        var low: Double?
        var chance: Double?
        var amount: Double?
        var isDaylight: Bool?
    }

    /// `calendar` reads a date-only `datetime` ("2026-12-09", as some
    /// integrations send for daily forecasts) as the start of that day.
    static func forecast(
        from data: Data, entity: String, unit: UnitTemperature, precipitationScale: Double?,
        calendar: Calendar, daily: Bool
    ) throws -> [Entry] {
        struct Item: Decodable {
            var datetime: String
            var condition: String?
            var temperature: Double
            var templow: Double?
            var precipitation_probability: Double?
            var precipitation: Double?
            var is_daytime: Bool?
        }
        struct Forecast: Decodable { var forecast: [Item] }
        struct Answer: Decodable { var service_response: [String: Forecast] }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data),
              let items = answer.service_response[entity]?.forecast
        else { throw WeatherError.malformed }
        return try items.map { item in
            guard let date = date(item.datetime, dateOnlyIn: daily ? calendar : nil), item.temperature.isFinite else {
                throw WeatherError.malformed
            }
            let chance = try item.precipitation_probability.map { value -> Double in
                guard (0...100).contains(value) else { throw WeatherError.malformed }
                return value / 100
            }
            if let value = item.precipitation, !(value.isFinite && value >= 0) { throw WeatherError.malformed }
            return Entry(
                date: date,
                condition: item.condition.map(WeatherCondition.init(homeAssistant:)) ?? .unknown,
                temperature: celsius(item.temperature, unit),
                low: item.templow.map { celsius($0, unit) },
                chance: chance,
                amount: item.precipitation.flatMap { value in precipitationScale.map { value * $0 } },
                isDaylight: item.condition == "clear-night" ? false : item.is_daytime
            )
        }
    }

    /// The home's coordinates from `GET /api/config`.
    static func location(fromConfig data: Data) throws -> WeatherLocation {
        struct Config: Decodable {
            var latitude: Double
            var longitude: Double
        }
        guard let config = try? JSONDecoder().decode(Config.self, from: data),
              let location = WeatherLocation(latitude: config.latitude, longitude: config.longitude)
        else { throw WeatherError.malformed }
        return location
    }

    private static func unit(_ symbol: String?) -> UnitTemperature? {
        switch symbol {
        case "°C": .celsius
        case "°F": .fahrenheit
        default: nil
        }
    }

    private static func precipitationScale(_ symbol: String?) -> Double? {
        switch symbol {
        case "mm": 1
        case "in": 25.4
        default: nil
        }
    }

    private static func celsius(_ value: Double, _ unit: UnitTemperature) -> Double {
        unit == .celsius ? value : Measurement(value: value, unit: unit).converted(to: .celsius).value
    }

    /// A date-time with its offset; a date alone only when `calendar` is given
    /// (daily forecasts).
    private static func date(_ text: String, dateOnlyIn calendar: Calendar?) -> Date? {
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: text) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: text) { return date }
        // A full date alone: the start of that day in the panel's calendar.
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard let calendar, text.count == 10, parts.count == 3,
              parts.allSatisfy({ $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              let date = calendar.date(from: DateComponents(year: year, month: month, day: day))
        else { return nil }
        // Refuse dates the calendar had to roll over (2026-13-08, 2026-02-30).
        let read = calendar.dateComponents([.year, .month, .day], from: date)
        guard read.year == year, read.month == month, read.day == day else { return nil }
        return date
    }
}

/// Weather from a Home Assistant weather entity, over the signed-in session.
/// Uses the chosen entity, or the first one HA has.
public struct HAWeatherSource: WeatherSource {
    private let session: HASession
    private let entity: String?
    private let calendar: Calendar
    private let now: @Sendable () -> Date

    public init(
        session: HASession, entity: String?, calendar: Calendar = .autoupdatingCurrent,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.session = session
        self.entity = entity
        self.calendar = calendar
        self.now = now
    }

    public func report() async throws -> WeatherReport {
        guard await session.server != nil else { throw WeatherError.signedOut }
        let entity = try await entityID()

        let current = try HAWeather.current(fromState: try await get("/api/states/\(entity)", missing: .noEntity))
        var hours: [HourForecast] = []
        var days: [DayForecast] = []
        if current.supportsHourly {
            hours = try await forecast(entity, type: "hourly", current: current).map {
                HourForecast(
                    date: $0.date, temperature: $0.temperature, condition: $0.condition,
                    precipitationChance: $0.chance, isDaylight: $0.isDaylight, precipitationAmount: $0.amount
                )
            }
        }
        if current.supportsDaily {
            days = try await forecast(entity, type: "daily", current: current).map {
                DayForecast(
                    date: calendar.startOfDay(for: $0.date), high: $0.temperature, low: $0.low,
                    condition: $0.condition, precipitationChance: $0.chance, precipitationAmount: $0.amount
                )
            }
        }
        return WeatherReport(
            now: current.now, hours: hours, days: days, provider: .homeAssistant, fetchedAt: now(),
            attribution: current.attribution.map { WeatherAttribution(text: $0) }
        )
    }

    /// The weather entities HA has, for Settings.
    public func entities() async throws -> [HAWeatherEntity] {
        guard await session.server != nil else { throw WeatherError.signedOut }
        return try HAWeather.entities(fromStates: try await get("/api/states", missing: .malformed))
    }

    /// The home's location as set in Home Assistant, for Apple Weather.
    public func homeLocation() async throws -> WeatherLocation {
        guard await session.server != nil else { throw WeatherError.signedOut }
        return try HAWeather.location(fromConfig: try await get("/api/config", missing: .malformed))
    }

    private func entityID() async throws -> String {
        if let entity {
            guard HAWeather.isEntityID(entity) else { throw WeatherError.noEntity }
            return entity
        }
        guard let first = try await entities().first else { throw WeatherError.noEntity }
        return first.id
    }

    private func forecast(
        _ entity: String, type: String, current: HAWeather.Current
    ) async throws -> [HAWeather.Entry] {
        let body = try JSONSerialization.data(withJSONObject: ["entity_id": entity, "type": type], options: [.sortedKeys])
        let (data, http) = try await session.send(
            path: "/api/services/weather/get_forecasts?return_response", method: "POST", body: body
        )
        try check(http, missing: .noEntity)
        return try HAWeather.forecast(
            from: data, entity: entity, unit: current.unit, precipitationScale: current.precipitationScale,
            calendar: calendar, daily: type == "daily"
        )
    }

    private func get(_ path: String, missing: WeatherError) async throws -> Data {
        let (data, http) = try await session.send(path: path)
        try check(http, missing: missing)
        return data
    }

    private func check(_ http: HTTPURLResponse, missing: WeatherError) throws {
        switch http.statusCode {
        case 200: return
        case 404, 400: throw missing
        case 401, 403: throw WeatherError.signedOut
        default: throw WeatherError.server(http.statusCode)
        }
    }
}

/// Just enough JSON to read loosely typed attributes.
enum LooseJSONValue: Decodable {
    case string(String)
    case number(Double)
    case other

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else {
            self = .other
        }
    }

    var string: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var number: Double? {
        if case .number(let value) = self, value.isFinite { return value }
        return nil
    }
}
