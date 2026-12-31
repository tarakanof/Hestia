import Foundation
import HestiaKit
import Testing
@testable import Hestia

/// Answers with a report stamped by the test clock, or fails.
private final class FakeWeather: WeatherSource, @unchecked Sendable {
    let provider: WeatherProvider
    let clock: TestClock
    var error: Error?
    /// The hours from now on, none unless a test sets them.
    var sky: [WeatherCondition] = []
    private(set) var calls = 0

    init(_ provider: WeatherProvider, clock: TestClock) {
        self.provider = provider
        self.clock = clock
    }

    func report() async throws -> WeatherReport {
        calls += 1
        if let error { throw error }
        return WeatherReport(
            now: WeatherNow(temperature: provider == .apple ? 6 : 5, condition: .cloudy),
            hours: sky.enumerated().map {
                HourForecast(date: clock.now.addingTimeInterval(Double($0.offset) * 3600), temperature: 6, condition: $0.element)
            },
            days: [], provider: provider, fetchedAt: clock.now
        )
    }
}

private final class TestClock: @unchecked Sendable {
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    func advance(minutes: Double) { now.addTimeInterval(minutes * 60) }
}

private final class MemoryCache: WeatherCache {
    var kept: WeatherReport?
    func load() -> WeatherReport? { kept }
    func save(_ report: WeatherReport) { kept = report }
    func clear() { kept = nil }
}

private final class SignIn: @unchecked Sendable {
    var on: Bool
    init(_ on: Bool) { self.on = on }
}

private final class MemorySettings: WeatherSettingsStore {
    var kept = WeatherSettings()
    func load() -> WeatherSettings { kept }
    func save(_ settings: WeatherSettings) { kept = settings }
}

@MainActor
private struct Harness {
    let clock = TestClock()
    let apple: FakeWeather
    let homeAssistant: FakeWeather
    let cache = MemoryCache()
    let settings = MemorySettings()
    let signedIn: SignIn

    init(signedIn: Bool = false) {
        apple = FakeWeather(.apple, clock: clock)
        homeAssistant = FakeWeather(.homeAssistant, clock: clock)
        self.signedIn = SignIn(signedIn)
    }

    func model() -> WeatherModel {
        let apple = apple, homeAssistant = homeAssistant, signedIn = signedIn, clock = clock
        return WeatherModel(
            makeSource: { provider, _ in provider == .homeAssistant ? homeAssistant : apple },
            isSignedIn: { signedIn.on },
            settingsStore: settings,
            cache: cache,
            now: { clock.now }
        )
    }
}

@MainActor
struct WeatherModelTests {
    @Test func loadsOnTheFirstTickAndKeepsTheReport() async {
        let harness = Harness()
        let model = harness.model()

        await model.tick()

        #expect(model.report?.provider == .apple)
        #expect(model.report?.fetchedAt == harness.clock.now)
        #expect(harness.cache.kept == model.report)
        #expect(model.problemList.isEmpty)
    }

    @Test func refreshesOnlyWhenDue() async {
        let harness = Harness()
        let model = harness.model()
        await model.tick()

        harness.clock.advance(minutes: 10)
        await model.tick()
        #expect(harness.apple.calls == 1)

        harness.clock.advance(minutes: 10)
        await model.tick()
        #expect(harness.apple.calls == 2)
    }

    @Test func keepsTheLastWeatherWhenOffline() async {
        let harness = Harness()
        let model = harness.model()
        await model.tick()
        let kept = model.report

        harness.apple.error = URLError(.notConnectedToInternet)
        harness.clock.advance(minutes: 45)
        await model.tick()

        #expect(model.report == kept)
        #expect(model.problemList.map(\.provider) == [.apple] && model.problemList.map(\.problem) == [.unreachable])
        #expect(model.age(at: harness.clock.now) == .minutes(45))
    }

    @Test func automaticFallsBackToAppleWeatherWhenHomeAssistantFails() async {
        let harness = Harness(signedIn: true)
        harness.homeAssistant.error = WeatherError.noEntity
        let model = harness.model()

        await model.tick()

        #expect(model.report?.provider == .apple)
        #expect(model.problemList.map(\.provider) == [.homeAssistant] && model.problemList.map(\.problem) == [.noEntity])
    }

    /// The note's sky as the screens get it: from the report to show now.
    private func sky(_ model: WeatherModel, _ harness: Harness) -> WeatherNote.Sky? {
        model.shown(at: harness.clock.now).map { WeatherNote($0, now: harness.clock.now).sky }
    }

    @Test func theAdviceFollowsTheFallbackSource() async {
        let harness = Harness(signedIn: true)
        harness.homeAssistant.sky = Array(repeating: .cloudy, count: 24)
        harness.homeAssistant.error = WeatherError.malformed
        harness.apple.sky = [.cloudy, .rain]
        let model = harness.model()

        await model.tick()

        #expect(sky(model, harness) == .falls(.rain, .from(harness.clock.now.addingTimeInterval(3600))))
    }

    @Test func theAdviceGoesOutOfDateOfflineAndComesBackWithARefresh() async {
        let harness = Harness()
        harness.apple.sky = Array(repeating: .cloudy, count: 24)
        await harness.model().tick()

        // Relaunched with the kept report, and no network.
        let model = harness.model()
        #expect(sky(model, harness) == .dry)
        harness.apple.error = URLError(.notConnectedToInternet)
        harness.clock.advance(minutes: 45)
        await model.tick()
        #expect(sky(model, harness) == .outdated)

        harness.apple.error = nil
        harness.clock.advance(minutes: 5)
        await model.tick()
        #expect(sky(model, harness) == .dry)
    }

    // MARK: The weather screen's form (#148)

    private static func stored(_ json: String?, _ check: (DefaultsWeatherSettings) throws -> Void) throws {
        let scratch = "hestia.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: scratch))
        defer { defaults.removePersistentDomain(forName: scratch) }
        if let json { defaults.set(Data(json.utf8), forKey: DefaultsWeatherSettings.key) }
        try check(DefaultsWeatherSettings(defaults: defaults))
    }

    /// As the build before Columns saved them.
    @Test func settingsFromBeforeColumnsKeepTheirSourceEntityAndCity() throws {
        let old = #"{"choice":"homeAssistant","entity":"weather.home","city":{"name":"Belgrade","location":{"latitude":44.8,"longitude":20.46}}}"#
        try Self.stored(old) { store in
            var settings = store.load()
            #expect(settings.choice == .homeAssistant && settings.entity == "weather.home")
            #expect(settings.city?.name == "Belgrade" && settings.city?.location == WeatherLocation(latitude: 44.8, longitude: 20.46))
            #expect(settings.screen == .dayLine)
            settings.screen = .columns
            store.save(settings)
            #expect(store.load() == settings)
        }
        // Without the optional ones, as most panels have it.
        try Self.stored(#"{"choice":"apple"}"#) { #expect($0.load() == WeatherSettings(choice: .apple)) }
        try Self.stored(nil) { #expect($0.load() == WeatherSettings()) }
    }

    /// A screen or a source of a later build costs only itself.
    @Test func anUnknownValueFallsBackAloneToItsDefault() throws {
        try Self.stored(#"{"choice":"apple","entity":"weather.home","screen":"somethingNew"}"#) {
            #expect($0.load() == WeatherSettings(choice: .apple, entity: "weather.home", screen: .dayLine))
        }
        try Self.stored(#"{"choice":"smoke","entity":5,"city":{"name":"Nowhere"},"screen":"columns"}"#) {
            #expect($0.load() == WeatherSettings(screen: .columns))
        }
    }

    @Test func anotherScreenIsKeptAndFetchesNothing() async {
        let harness = Harness()
        let model = harness.model()
        await model.tick()
        let (calls, report) = (harness.apple.calls, model.report)
        model.show(as: .columns)
        #expect(model.settings.screen == .columns)
        #expect(harness.model().settings.screen == .columns)
        model.show(as: .livingSky)
        #expect(harness.model().settings.screen == .livingSky)
        #expect(harness.apple.calls == calls && model.report == report && !model.isLoading)
    }

    // MARK: Effects and the hours gone by (#151)

    @Test func effectsAreKeptAndFetchNothing() async throws {
        let harness = Harness()
        let model = harness.model()
        #expect(model.settings.effects == .all)
        await model.tick()
        let calls = harness.apple.calls
        for effects in [WeatherEffects.calm, .still, .all] {
            model.show(effects: effects)
            #expect(model.settings.effects == effects && harness.model().settings.effects == effects)
        }
        #expect(harness.apple.calls == calls && !model.isLoading)
        // From before Effects, and from a later build.
        try Self.stored(#"{"choice":"apple","screen":"columns"}"#) {
            #expect($0.load() == WeatherSettings(choice: .apple, screen: .columns, effects: .all))
        }
        try Self.stored(#"{"choice":"apple","effects":"fireworks","screen":"columns"}"#) {
            #expect($0.load() == WeatherSettings(choice: .apple, screen: .columns, effects: .all))
        }
        try Self.stored(#"{"effects":"calm"}"#) { store in
            #expect(store.load() == WeatherSettings(effects: .calm))
            store.save(store.load())
            #expect(store.load().effects == .calm)
        }
    }

    @Test func theHoursGoneByOutliveARefreshAndARestartButNotAnotherPlace() async {
        let harness = Harness()
        harness.apple.sky = Array(repeating: .snow, count: 6)
        await harness.model().tick()
        harness.clock.advance(minutes: 125)
        // Launched again: the kept report tells of the hours since.
        let model = harness.model()
        await model.tick()
        #expect(model.report?.past?.count == 3)
        #expect(harness.cache.kept?.past?.count == 3)

        await model.update { $0.city = WeatherCity(name: "Novi Sad", location: WeatherLocation(latitude: 45.25, longitude: 19.85)!) }
        #expect(model.report != nil && model.report?.past == nil)
    }

    @Test func listsProblemsInTheOrderTheSourcesWereTried() async {
        let harness = Harness(signedIn: true)
        harness.homeAssistant.error = URLError(.timedOut)
        harness.apple.error = WeatherError.noLocation
        let model = harness.model()

        await model.tick()

        #expect(model.problemList.map(\.provider) == [.homeAssistant, .apple])
        #expect(model.problemList.map(\.problem) == [.unreachable, .noLocation])
    }

    @Test func automaticUsesHomeAssistantWhenSignedIn() async {
        let harness = Harness(signedIn: true)
        let model = harness.model()

        await model.tick()

        #expect(model.report?.provider == .homeAssistant)
        #expect(harness.apple.calls == 0)
    }

    @Test func showsKeptWeatherAfterARelaunchUntilItIsADayOld() async {
        let harness = Harness()
        harness.cache.kept = WeatherReport(
            now: WeatherNow(temperature: 3, condition: .rain), hours: [], days: [],
            provider: .apple, fetchedAt: harness.clock.now
        )
        let model = harness.model()

        #expect(model.shown(at: harness.clock.now)?.now.temperature == 3)
        harness.clock.advance(minutes: 24 * 60 + 1)
        #expect(model.shown(at: harness.clock.now) == nil)
    }

    @Test func aChangedSettingIsKeptAndFetchesAgain() async {
        let harness = Harness(signedIn: true)
        let model = harness.model()
        await model.tick()
        #expect(model.report?.provider == .homeAssistant)

        await model.update { $0.choice = .apple }

        #expect(harness.settings.kept.choice == .apple)
        #expect(model.report?.provider == .apple)
    }

    @Test func aNewCityDropsAppleWeatherForTheOldOne() async {
        let harness = Harness()
        let model = harness.model()
        await model.tick()
        harness.apple.error = URLError(.notConnectedToInternet)

        await model.update { $0.city = WeatherCity(name: "Novi Sad", location: WeatherLocation(latitude: 45.25, longitude: 19.85)!) }

        #expect(model.report == nil)
        #expect(harness.cache.kept == nil)
    }

    @Test func aNewEntityDropsHomeAssistantWeatherForTheOldOne() async {
        let harness = Harness(signedIn: true)
        let model = harness.model()
        await model.tick()
        harness.homeAssistant.error = URLError(.notConnectedToInternet)
        harness.apple.error = URLError(.notConnectedToInternet)

        await model.update { $0.entity = "weather.cottage" }

        #expect(model.report == nil)
        #expect(harness.cache.kept == nil)
    }

    @Test func aNewCityKeepsHomeAssistantWeather() async {
        let harness = Harness(signedIn: true)
        let model = harness.model()
        await model.tick()
        harness.homeAssistant.error = URLError(.notConnectedToInternet)
        harness.apple.error = URLError(.notConnectedToInternet)

        await model.update { $0.city = WeatherCity(name: "Novi Sad", location: WeatherLocation(latitude: 45.25, longitude: 19.85)!) }

        #expect(model.report?.provider == .homeAssistant)
    }

    @Test func homeAssistantChosenWhileSignedOutSaysSo() async {
        let harness = Harness()
        harness.settings.kept.choice = .homeAssistant
        let model = harness.model()

        await model.tick()

        #expect(model.report == nil)
        #expect(model.problemList.map(\.provider) == [.homeAssistant] && model.problemList.map(\.problem) == [.signedOut])
        #expect(harness.homeAssistant.calls == 0)
    }

    @Test func dropsWeatherFromASourceNoLongerChosen() async {
        let harness = Harness(signedIn: true)
        let model = harness.model()
        await model.tick()
        harness.apple.error = URLError(.notConnectedToInternet)

        await model.update { $0.choice = .apple }

        // Home Assistant's weather isn't what was asked for any more.
        #expect(model.report == nil)
        #expect(model.problemList.map(\.provider) == [.apple] && model.problemList.map(\.problem) == [.unreachable])
    }

    @Test func aSignInChangeFetchesOnlyWhenItChangesTheSource() async {
        let harness = Harness(signedIn: true)
        let model = harness.model()
        await model.tick()

        // Status updates that don't change the sign-in (the launch's load).
        await model.signInChanged()
        #expect(harness.homeAssistant.calls == 1)

        harness.signedIn.on = false
        await model.signInChanged()
        #expect(model.report?.provider == .apple)
    }
}
