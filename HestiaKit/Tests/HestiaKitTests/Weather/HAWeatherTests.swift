import Foundation
import Testing
@testable import HestiaKit

/// Answers by path (query included) from a queue, and records what was sent.
private final class WeatherTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [String: [(Data, HTTPURLResponse)]] = [:]
    private(set) var sent: [URLRequest] = []

    func answer(_ path: String, _ json: String, status: Int = 200) {
        lock.withLock { answers[path, default: []].append(response(status, json)) }
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try lock.withLock {
            sent.append(request)
            let url = request.url!
            let key = url.path + (url.query.map { "?" + $0 } ?? "")
            guard var queue = answers[key], !queue.isEmpty else { throw URLError(.badServerResponse) }
            let first = queue.removeFirst()
            answers[key] = queue
            return first
        }
    }
}

private final class KeptCredentials: HACredentialStore, @unchecked Sendable {
    var saved: HACredentials?
    init(_ saved: HACredentials?) { self.saved = saved }
    func load() throws -> HACredentials? { saved }
    func save(_ credentials: HACredentials) throws { saved = credentials }
    func clear() throws { saved = nil }
}

private let signedInCredentials = HACredentials(
    server: testServer, refreshToken: "r1", accessToken: "a1",
    expiresAt: Date(timeIntervalSinceNow: 3600)
)

private func source(
    _ transport: WeatherTransport, entity: String? = nil, signedIn: Bool = true
) -> HAWeatherSource {
    let session = HASession(
        store: KeptCredentials(signedIn ? signedInCredentials : nil), transport: transport, config: testConfig
    )
    return HAWeatherSource(session: session, entity: entity, calendar: utc, now: { at(14, 30) })
}

private let forecasts = "/api/services/weather/get_forecasts?return_response"

private let state = """
    {"entity_id":"weather.forecast_home","state":"partlycloudy","attributes":{
      "temperature":5.3,"apparent_temperature":3.1,"temperature_unit":"°C",
      "attribution":"Weather forecast from met.no","supported_features":3}}
    """

private let hourly = """
    {"changed_states":[],"service_response":{"weather.forecast_home":{"forecast":[
      {"datetime":"2026-12-08T14:00:00+00:00","condition":"cloudy","temperature":6.0,"precipitation_probability":10},
      {"datetime":"2026-12-08T15:00:00.000000+00:00","condition":"rainy","temperature":5.0,"precipitation_probability":80}
    ]}}}
    """

private let daily = """
    {"changed_states":[],"service_response":{"weather.forecast_home":{"forecast":[
      {"datetime":"2026-12-08T11:00:00+00:00","condition":"rainy","temperature":9.0,"templow":2.0},
      {"datetime":"2026-12-09T11:00:00+00:00","condition":"sunny","temperature":7.0}
    ]}}}
    """

struct HAWeatherSourceTests {
    @Test func readsTheStateAndBothForecasts() async throws {
        let transport = WeatherTransport()
        transport.answer("/api/states/weather.forecast_home", state)
        transport.answer(forecasts, hourly)
        transport.answer(forecasts, daily)

        let weather = try await source(transport, entity: "weather.forecast_home").report()

        #expect(weather.provider == .homeAssistant)
        #expect(weather.fetchedAt == at(14, 30))
        #expect(weather.now == WeatherNow(temperature: 5.3, condition: .partlyCloudy, feelsLike: 3.1))
        #expect(weather.hours == [
            HourForecast(date: at(14), temperature: 6, condition: .cloudy, precipitationChance: 0.1),
            HourForecast(date: at(15), temperature: 5, condition: .rain, precipitationChance: 0.8),
        ])
        #expect(weather.days == [
            DayForecast(date: at(0), high: 9, low: 2, condition: .rain),
            DayForecast(date: at(0, day: 1), high: 7, low: nil, condition: .clear),
        ])
        #expect(weather.attribution?.text == "Weather forecast from met.no")
    }

    @Test func asksForEachForecastWithItsTypeAndTheBearerToken() async throws {
        let transport = WeatherTransport()
        transport.answer("/api/states/weather.forecast_home", state)
        transport.answer(forecasts, hourly)
        transport.answer(forecasts, daily)

        _ = try await source(transport, entity: "weather.forecast_home").report()

        let calls = transport.sent.filter { $0.url?.path == "/api/services/weather/get_forecasts" }
        let bodies = try calls.map { try JSONSerialization.jsonObject(with: $0.httpBody ?? Data()) as? [String: String] }
        #expect(calls.allSatisfy { $0.httpMethod == "POST" })
        #expect(calls.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer a1" })
        #expect(bodies == [
            ["entity_id": "weather.forecast_home", "type": "hourly"],
            ["entity_id": "weather.forecast_home", "type": "daily"],
        ])
    }

    @Test func asksOnlyForTheForecastsTheEntitySupports() async throws {
        let transport = WeatherTransport()
        let dailyOnly = state.replacingOccurrences(of: #""supported_features":3"#, with: #""supported_features":1"#)
        transport.answer("/api/states/weather.forecast_home", dailyOnly)
        transport.answer(forecasts, daily)

        let weather = try await source(transport, entity: "weather.forecast_home").report()

        #expect(weather.hours.isEmpty)
        #expect(weather.days.count == 2)
    }

    @Test func readsDateOnlyDailyEntriesAsThatDay() async throws {
        let transport = WeatherTransport()
        transport.answer("/api/states/weather.forecast_home", state.replacingOccurrences(of: #""supported_features":3"#, with: #""supported_features":1"#))
        transport.answer(forecasts, """
            {"service_response":{"weather.forecast_home":{"forecast":[
              {"datetime":"2026-12-08","condition":"rainy","temperature":9.0,"templow":2.0},
              {"datetime":"2026-12-09","condition":"sunny","temperature":7.0}
            ]}}}
            """)

        let weather = try await source(transport, entity: "weather.forecast_home").report()

        #expect(weather.days.map(\.date) == [at(0), at(0, day: 1)])
    }

    /// ISO dates are Gregorian whatever calendar the iPad shows.
    @Test func readsDateOnlyEntriesOnAnIPadWithAnotherCalendar() async throws {
        let transport = WeatherTransport()
        transport.answer("/api/states/weather.forecast_home", state.replacingOccurrences(of: #""supported_features":3"#, with: #""supported_features":1"#))
        transport.answer(forecasts, """
            {"service_response":{"weather.forecast_home":{"forecast":[
              {"datetime":"2026-12-08","condition":"rainy","temperature":9.0}
            ]}}}
            """)
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = utc.timeZone
        let session = HASession(store: KeptCredentials(signedInCredentials), transport: transport, config: testConfig)

        let weather = try await HAWeatherSource(
            session: session, entity: "weather.forecast_home", calendar: buddhist, now: { at(14, 30) }
        ).report()

        #expect(weather.days.map(\.date) == [at(0)])
    }

    @Test(arguments: ["1e100", "-1", "1.5"])
    func failsClosedOnAFeatureFlagThatIsNotOne(_ features: String) async {
        let transport = WeatherTransport()
        transport.answer("/api/states/weather.home", """
            {"entity_id":"weather.home","state":"sunny","attributes":{"temperature":5,"temperature_unit":"°C","supported_features":\(features)}}
            """)

        await #expect(throws: WeatherError.malformed) { try await source(transport, entity: "weather.home").report() }
    }

    @Test func refusesDateOnlyHours() async {
        let transport = WeatherTransport()
        transport.answer("/api/states/weather.forecast_home", state.replacingOccurrences(of: #""supported_features":3"#, with: #""supported_features":2"#))
        transport.answer(forecasts, """
            {"service_response":{"weather.forecast_home":{"forecast":[{"datetime":"2026-12-08","temperature":6}]}}}
            """)

        await #expect(throws: WeatherError.malformed) {
            try await source(transport, entity: "weather.forecast_home").report()
        }
    }

    @Test(arguments: [
        "2026-13-08", "2026-02-30", "2026-00-08", "0000-12-08", "2026-+1-08", "2026-12-8", "2026-12-08 ", "2026-12-08T10:00:00",
        "2026-12- 8", "٢٠٢٦-١٢-٠٨", "2026/12/08",
    ])
    func refusesADailyDateThatIsNotOne(_ date: String) async {
        let transport = WeatherTransport()
        transport.answer("/api/states/weather.forecast_home", state.replacingOccurrences(of: #""supported_features":3"#, with: #""supported_features":1"#))
        transport.answer(forecasts, """
            {"service_response":{"weather.forecast_home":{"forecast":[{"datetime":"\(date)","temperature":6}]}}}
            """)

        await #expect(throws: WeatherError.malformed) {
            try await source(transport, entity: "weather.forecast_home").report()
        }
    }

    @Test func convertsFahrenheitToCelsius() async throws {
        let transport = WeatherTransport()
        transport.answer("/api/states/weather.home", """
            {"entity_id":"weather.home","state":"sunny","attributes":{"temperature":50,"temperature_unit":"°F","supported_features":0}}
            """)

        let weather = try await source(transport, entity: "weather.home").report()

        #expect(abs(weather.now.temperature - 10) < 0.001)
    }

    @Test func findsTheFirstWeatherEntityWhenNoneIsChosen() async throws {
        let transport = WeatherTransport()
        transport.answer("/api/states", """
            [{"entity_id":"sun.sun","state":"below_horizon","attributes":{}},
             {"entity_id":"weather.zz_other","state":"sunny","attributes":{}},
             {"entity_id":"weather.forecast_home","state":"cloudy","attributes":{}}]
            """)
        transport.answer("/api/states/weather.forecast_home", state.replacingOccurrences(of: #""supported_features":3"#, with: #""supported_features":0"#))

        let weather = try await source(transport).report()

        #expect(weather.now.condition == .partlyCloudy)
    }

    @Test func listsWeatherEntities() throws {
        let states = Data("""
            [{"entity_id":"weather.b","state":"sunny","attributes":{"friendly_name":"Cottage"}},
             {"entity_id":"light.kitchen","state":"on","attributes":{}},
             {"entity_id":"weather.a","state":"cloudy","attributes":{}}]
            """.utf8)

        let entities = try HAWeather.entities(fromStates: states)

        #expect(entities == [HAWeatherEntity(id: "weather.a", name: nil), HAWeatherEntity(id: "weather.b", name: "Cottage")])
    }

    @Test func failsWithoutAWeatherEntity() async {
        let transport = WeatherTransport()
        transport.answer("/api/states", #"[{"entity_id":"sun.sun","state":"above_horizon","attributes":{}}]"#)

        await #expect(throws: WeatherError.noEntity) { try await source(transport).report() }
    }

    @Test func failsWhenTheChosenEntityIsGone() async {
        let transport = WeatherTransport()
        transport.answer("/api/states/weather.gone", #"{"message":"Entity not found."}"#, status: 404)

        await #expect(throws: WeatherError.noEntity) { try await source(transport, entity: "weather.gone").report() }
    }

    @Test func failsClosedOnAnUnavailableEntity() async {
        let transport = WeatherTransport()
        transport.answer("/api/states/weather.home", #"{"entity_id":"weather.home","state":"unavailable","attributes":{}}"#)

        await #expect(throws: WeatherError.malformed) { try await source(transport, entity: "weather.home").report() }
    }

    @Test func failsClosedOnAMalformedForecast() async {
        let transport = WeatherTransport()
        transport.answer("/api/states/weather.forecast_home", state)
        transport.answer(forecasts, """
            {"service_response":{"weather.forecast_home":{"forecast":[{"datetime":"yesterday","temperature":6}]}}}
            """)

        await #expect(throws: WeatherError.malformed) {
            try await source(transport, entity: "weather.forecast_home").report()
        }
    }

    @Test func failsClosedOnAnUnknownUnit() async {
        let transport = WeatherTransport()
        transport.answer("/api/states/weather.home", """
            {"entity_id":"weather.home","state":"sunny","attributes":{"temperature":280,"temperature_unit":"K","supported_features":0}}
            """)

        await #expect(throws: WeatherError.malformed) { try await source(transport, entity: "weather.home").report() }
    }

    @Test(arguments: [
        "weather.home/../../config", "weather.", "weather.Home", "weather.home.x", "weather.home?x", "weather.home\n",
        "weather.hôme", "weather.١", "sensor.home", "home",
    ])
    func refusesAnEntityIDThatIsNotAWeatherEntity(_ id: String) async {
        let transport = WeatherTransport()

        await #expect(throws: WeatherError.noEntity) {
            try await source(transport, entity: id).report()
        }
        #expect(transport.sent.isEmpty)
    }

    @Test func needsASignIn() async {
        await #expect(throws: WeatherError.signedOut) {
            try await source(WeatherTransport(), signedIn: false).report()
        }
    }

    @Test func readsTheHomeLocationFromTheConfig() async throws {
        let transport = WeatherTransport()
        transport.answer("/api/config", #"{"latitude":44.8,"longitude":20.46,"location_name":"Home","time_zone":"Europe/Belgrade"}"#)

        let location = try await source(transport).homeLocation()

        #expect(location == WeatherLocation(latitude: 44.8, longitude: 20.46))
    }

    @Test func refusesAHomeLocationOffTheMap() async {
        let transport = WeatherTransport()
        transport.answer("/api/config", #"{"latitude":144.8,"longitude":20.46}"#)

        await #expect(throws: WeatherError.malformed) { try await source(transport).homeLocation() }
    }
}

/// How much falls, from the forecast's `precipitation` in the entity's
/// `precipitation_unit`.
struct HAWeatherAmountTests {
    private func report(unit: String?, amount: String) async throws -> WeatherReport {
        let transport = WeatherTransport()
        let unit = unit.map { #""precipitation_unit":"\#($0)","# } ?? ""
        transport.answer("/api/states/weather.home", """
            {"entity_id":"weather.home","state":"rainy","attributes":{"temperature":5,"temperature_unit":"°C",\(unit)"supported_features":1}}
            """)
        transport.answer(forecasts, """
            {"service_response":{"weather.home":{"forecast":[{"datetime":"2026-12-08","temperature":6,"precipitation":\(amount)}]}}}
            """)
        return try await source(transport, entity: "weather.home").report()
    }

    @Test func readsMillimetres() async throws {
        #expect(try await report(unit: "mm", amount: "2.4").days.first?.precipitationAmount == 2.4)
    }

    @Test func convertsInches() async throws {
        let amount = try await report(unit: "in", amount: "1").days.first?.precipitationAmount

        #expect(abs(try #require(amount) - 25.4) < 0.001)
    }

    @Test(arguments: [nil, "furlong"])
    func leavesOutAnAmountInNoKnownUnit(_ unit: String?) async throws {
        #expect(try await report(unit: unit, amount: "2.4").days.first?.precipitationAmount == nil)
    }

    @Test func failsClosedOnANegativeAmount() async {
        await #expect(throws: WeatherError.malformed) { try await report(unit: "mm", amount: "-1") }
    }
}

/// Wind, clouds and feels-like: optional, so an impossible or unreadable one is
/// left out and the rest of the weather stays (#114).
struct HAWeatherOptionalFieldTests {
    private func report(state: String = "rainy", now: String = "", hour: String = "", condition: String = "rainy") async throws -> WeatherReport {
        let transport = WeatherTransport()
        transport.answer("/api/states/weather.home", """
            {"entity_id":"weather.home","state":"\(state)","attributes":{\(now)"temperature":5,"temperature_unit":"°C","supported_features":2}}
            """)
        transport.answer(forecasts, """
            {"service_response":{"weather.home":{"forecast":[
              {\(hour)"datetime":"2026-12-08T14:00:00+00:00","condition":"\(condition)","temperature":6}
            ]}}}
            """)
        return try await source(transport, entity: "weather.home").report()
    }

    @Test func readsWindCloudsAndFeelsLikeNowAndByTheHour() async throws {
        let weather = try await report(
            now: #""wind_speed":5,"wind_gust_speed":12,"wind_speed_unit":"m/s","cloud_coverage":75,"#,
            hour: #""wind_speed":6,"wind_gust_speed":14,"cloud_coverage":100,"apparent_temperature":2.5,"#
        )

        #expect(weather.now.wind == WeatherWind(speed: 5, gust: 12))
        #expect(weather.now.cloudCover == 0.75)
        #expect(weather.hours.first?.wind == WeatherWind(speed: 6, gust: 14))
        #expect(weather.hours.first?.cloudCover == 1)
        #expect(weather.hours.first?.feelsLike == 2.5)
    }

    @Test(arguments: [
        ("m/s", 10, 10), ("km/h", 36, 10), ("mph", 10, 4.4704), ("kn", 10, 5.1444), ("ft/s", 10, 3.048),
        // Beaufort 6 is a strong breeze, about 12 m/s in its middle.
        ("Beaufort", 6, 12.29),
    ])
    func convertsEveryWindUnitHomeAssistantHas(unit: String, value: Double, metresPerSecond: Double) async throws {
        let weather = try await report(
            now: #""wind_speed":\#(value),"wind_speed_unit":"\#(unit)","#, hour: #""wind_speed":\#(value),"#
        )

        #expect(abs(try #require(weather.now.wind?.speed) - metresPerSecond) < 0.01)
        #expect(abs(try #require(weather.hours.first?.wind?.speed) - metresPerSecond) < 0.01)
    }

    @Test func readsWhereTheWindComesFrom() async throws {
        let weather = try await report(
            now: #""wind_speed":5,"wind_bearing":240.5,"wind_speed_unit":"m/s","#, hour: #""wind_speed":6,"wind_bearing":250,"#
        )
        #expect(weather.now.wind == WeatherWind(speed: 5, gust: nil, direction: 240.5))
        #expect(weather.hours.first?.wind == WeatherWind(speed: 6, gust: nil, direction: 250))
        // Home Assistant's place wasn't there to read, and the weather is.
        #expect(weather.location == nil)
    }

    /// Roughly: the report is kept in a file.
    @Test func knowsTheHomesPlaceForTheMoon() async throws {
        let transport = WeatherTransport()
        transport.answer("/api/states/weather.home", """
            {"entity_id":"weather.home","state":"cloudy","attributes":{"temperature":5,"temperature_unit":"°C"}}
            """)
        transport.answer("/api/config", #"{"latitude":51.48,"longitude":0}"#)
        let weather = try await source(transport, entity: "weather.home").report()
        #expect(weather.location == WeatherLocation(latitude: 51, longitude: 0))
    }

    @Test(arguments: ["-10", "400", #""SW""#, "null", "true"])
    func leavesOutABearingThatIsNone(_ value: String) async throws {
        let weather = try await report(
            now: #""wind_speed":5,"wind_bearing":\#(value),"wind_speed_unit":"m/s","#, hour: #""wind_speed":6,"wind_bearing":\#(value),"#
        )
        #expect(weather.now.wind == WeatherWind(speed: 5, gust: nil))
        #expect(weather.hours.first?.wind == WeatherWind(speed: 6, gust: nil))
    }

    @Test(arguments: ["", #""wind_speed_unit":"furlongs","#])
    func leavesOutWindInNoKnownUnit(_ unit: String) async throws {
        let weather = try await report(now: #""wind_speed":5,"# + unit, hour: #""wind_speed":6,"#)

        #expect(weather.now.wind == nil)
        #expect(weather.hours.first?.wind == nil)
        #expect(weather.hours.first?.condition == .rain)
    }

    @Test(arguments: ["-3", "9000", #""strong""#, "null", "true"])
    func leavesOutAnImpossibleReadingAndKeepsTheRest(_ value: String) async throws {
        let weather = try await report(
            now: #""wind_speed":\#(value),"wind_gust_speed":12,"wind_speed_unit":"m/s","cloud_coverage":\#(value),"apparent_temperature":\#(value == "-3" ? "-300" : value),"#,
            hour: #""wind_speed":\#(value),"wind_gust_speed":12,"cloud_coverage":\#(value),"apparent_temperature":\#(value == "-3" ? "-300" : value),"#
        )

        #expect(weather.now.temperature == 5)
        #expect(weather.now.wind == WeatherWind(speed: nil, gust: 12))
        #expect(weather.now.cloudCover == nil)
        #expect(weather.now.feelsLike == nil)
        #expect(weather.hours.first?.temperature == 6)
        #expect(weather.hours.first?.wind == WeatherWind(speed: nil, gust: 12))
        #expect(weather.hours.first?.cloudCover == nil)
        #expect(weather.hours.first?.feelsLike == nil)
    }

    @Test func takesDaylightFromTheSkyOrTheHourUnderway() async throws {
        #expect(try await report(state: "sunny").now.isDaylight == true)
        #expect(try await report(state: "clear-night").now.isDaylight == false)
        // A cloudy sky doesn't say; the forecast's hour underway may.
        #expect(try await report(state: "cloudy", condition: "clear-night").now.isDaylight == false)
        #expect(try await report(state: "cloudy", hour: #""is_daytime":true,"#).now.isDaylight == true)
        #expect(try await report(state: "cloudy").now.isDaylight == nil)
    }

    // MARK: Sunrise and sunset (#115)

    private func reportWithSun(_ sun: String?, state: String = "cloudy") async throws -> WeatherReport {
        let transport = WeatherTransport()
        transport.answer("/api/states/weather.home", """
            {"entity_id":"weather.home","state":"\(state)","attributes":{"temperature":5,"temperature_unit":"°C","supported_features":0}}
            """)
        if let sun { transport.answer("/api/states/sun.sun", sun) }
        return try await source(transport, entity: "weather.home").report()
    }

    private func sun(rising: String, setting: String, state: String = "above_horizon") -> String {
        #"{"entity_id":"sun.sun","state":"\#(state)","attributes":{"next_rising":"\#(rising)","next_setting":"\#(setting)","elevation":12.5}}"#
    }

    @Test func readsTheNextSunriseAndSunsetOfTheHome() async throws {
        let now = try await reportWithSun(nil).fetchedAt
        let format = ISO8601DateFormatter()
        let (rise, set) = (now.addingTimeInterval(20 * 3600), now.addingTimeInterval(5 * 3600))
        let weather = try await reportWithSun(sun(rising: format.string(from: rise), setting: format.string(from: set)))

        #expect(abs(try #require(weather.sun?.nextSunrise).timeIntervalSince(rise)) < 1)
        #expect(abs(try #require(weather.sun?.nextSunset).timeIntervalSince(set)) < 1)
        // A cloudy sky doesn't say whether it is day; the sun does.
        #expect(weather.now.isDaylight == true)
    }

    /// The sun is up exactly when it sets before it next rises. Times that say
    /// otherwise, or have no state to check them by, are left out.
    @Test(arguments: [("above_horizon", 5.0, 20.0, true), ("below_horizon", 20, 5, false), ("unknown", 20, 5, nil)] as [(String, Double, Double, Bool?)])
    func sunTimesAgainstTheStateAreLeftOut(state: String, rising: Double, setting: Double, isUp: Bool?) async throws {
        let now = try await reportWithSun(nil).fetchedAt
        func text(_ hours: Double) -> String { ISO8601DateFormatter().string(from: now.addingTimeInterval(hours * 3600)) }
        let weather = try await reportWithSun(sun(rising: text(rising), setting: text(setting), state: state))
        #expect(weather.sun == nil)
        #expect(weather.now.isDaylight == isUp)
    }

    @Test func theSkysOwnWordOnDaylightComesFirst() async throws {
        let sun = #"{"entity_id":"sun.sun","state":"above_horizon","attributes":{}}"#
        #expect(try await reportWithSun(sun, state: "clear-night").now.isDaylight == false)
    }

    /// The sun is extra: without it, or with one that can't be, the weather stays.
    @Test(arguments: [
        nil, "[]", "not json", #"{"state":"unavailable","attributes":{}}"#,
        #"{"state":"5","attributes":{"next_rising":7,"next_setting":"tomorrow"}}"#,
        #"{"state":"unknown","attributes":{"next_rising":"1970-01-01T07:00:00+00:00","next_setting":"2199-01-01T07:00:00+00:00"}}"#,
    ] as [String?])
    func anUnreadableSunIsLeftOut(_ sun: String?) async throws {
        let weather = try await reportWithSun(sun)
        #expect(weather.sun == nil)
        #expect(weather.now.isDaylight == nil)
        #expect(weather.now.temperature == 5)
    }

    @Test func failsClosedOnATemperatureThatCannotBe() async {
        let transport = WeatherTransport()
        transport.answer("/api/states/weather.home", """
            {"entity_id":"weather.home","state":"sunny","attributes":{"temperature":4000,"temperature_unit":"°C","supported_features":0}}
            """)

        await #expect(throws: WeatherError.malformed) { try await source(transport, entity: "weather.home").report() }
    }
}
