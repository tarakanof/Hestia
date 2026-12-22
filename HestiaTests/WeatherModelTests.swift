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
        #expect(model.problems.isEmpty)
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
        #expect(model.problems == [.apple: .unreachable])
        #expect(model.age(at: harness.clock.now) == .minutes(45))
    }

    @Test func automaticFallsBackToAppleWeatherWhenHomeAssistantFails() async {
        let harness = Harness(signedIn: true)
        harness.homeAssistant.error = WeatherError.noEntity
        let model = harness.model()

        await model.tick()

        #expect(model.report?.provider == .apple)
        #expect(model.problems == [.homeAssistant: .noEntity])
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
        #expect(model.problems == [.homeAssistant: .signedOut])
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
        #expect(model.problems == [.apple: .unreachable])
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
