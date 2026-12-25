import Foundation
import HestiaKit
import Testing
@testable import Hestia

private final class MemoryWarnings: WarningsCache {
    var kept: KeptWarnings?
    func load() -> KeptWarnings? { kept }
    func save(_ kept: KeptWarnings) { self.kept = kept }
    func clear() { kept = nil }
}

private final class MemorySettings: WeatherSettingsStore {
    var kept = WeatherSettings()
    func load() -> WeatherSettings { kept }
    func save(_ settings: WeatherSettings) { kept = settings }
}

/// The feed's side: what it answers, and which areas were asked for.
private actor Feed {
    private(set) var asked: [WarningArea] = []
    private var answer: Result<MeteoAlarmReading, Error> = .success(MeteoAlarmReading(messages: [:]))
    /// Until it is let go, a reading takes its time.
    private var gate: CheckedContinuation<Void, Never>?
    private var isSlow = false

    func set(_ answer: Result<MeteoAlarmReading, Error>) { self.answer = answer }
    func slowDown() { isSlow = true }
    func letGo() {
        gate?.resume()
        gate = nil
    }

    func read(_ area: WarningArea) async throws -> MeteoAlarmReading {
        asked.append(area)
        let answer = answer
        if isSlow {
            isSlow = false
            await withCheckedContinuation { gate = $0 }
        }
        return try answer.get()
    }

    func waits() async {
        while gate == nil { await Task.yield() }
    }
}

@MainActor
private final class Harness {
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    let cache = MemoryWarnings()
    let feed = Feed()

    func model(_ choice: WarningChoice = .all, area: WarningArea? = .west) -> WarningsModel {
        WarningsModel(choice: choice, area: area, read: { [feed] area, _ in try await feed.read(area) }, cache: cache, now: { [unowned self] in now })
    }

    func reading(_ levels: [WeatherWarning.Level], dropped: Int = 0, missed: Int = 0) -> MeteoAlarmReading {
        MeteoAlarmReading(messages: Dictionary(uniqueKeysWithValues: levels.map { level in
            let warning = SampleWarnings.warning("\(level)", level, .wind, now, now.addingTimeInterval(7200), issued: now)
            return (URL(string: "https://example.com/\(level)")!, MeteoAlarmMessage(id: "\(level)", sent: now, warnings: [warning]))
        }), dropped: dropped, missed: missed)
    }
}

@MainActor
struct WarningsModelTests {
    @Test func nothingIsAskedWithoutAnAreaOrWithWarningsOff() async {
        let harness = Harness()
        await harness.model(area: nil).tick()
        await harness.model(.off).tick()
        #expect(await harness.feed.asked.isEmpty)
    }

    @Test func readsInTheWeathersRhythmAndKeepsWhatItRead() async {
        let harness = Harness()
        await harness.feed.set(.success(harness.reading([.yellow, .red])))
        let model = harness.model()
        await model.tick()
        #expect(Set(model.warnings.map(\.level)) == [.yellow, .red])
        #expect(model.readAt == harness.now && model.problem == nil)
        harness.now += 19 * 60
        await model.tick()
        #expect(await harness.feed.asked.count == 1)
        harness.now += 60
        await model.tick()
        #expect(await harness.feed.asked.count == 2)
        // A restart shows them before it reads.
        let again = harness.model()
        #expect(again.warnings.count == 2 && again.readAt == harness.now)
        #expect(harness.model(area: .srem).warnings.isEmpty)
        #expect(harness.model(.off).warnings.isEmpty)
    }

    @Test func aFeedThatCantBeReadKeepsTheWarningsAndWaitsLongerEachTime() async {
        let harness = Harness()
        await harness.feed.set(.success(harness.reading([.orange])))
        let model = harness.model()
        await model.tick()
        let read = harness.now
        await harness.feed.set(.failure(URLError(.notConnectedToInternet)))
        harness.now += 20 * 60
        await model.tick()
        #expect(model.problem == .unreachable && model.readAt == read && model.warnings.count == 1)
        for (minutes, asked) in [(4, 2), (1, 3), (9, 3), (1, 4), (19, 4), (1, 5)] {
            harness.now += Double(minutes) * 60
            await model.tick()
            #expect(await harness.feed.asked.count == asked)
        }
        await harness.feed.set(.failure(MeteoAlarmError.malformed))
        harness.now += 20 * 60
        await model.tick()
        #expect(model.problem == .malformed && model.warnings.count == 1)
        await harness.feed.set(.success(harness.reading([])))
        harness.now += 20 * 60
        await model.tick()
        #expect(model.problem == nil && model.warnings.isEmpty && model.readAt == harness.now)
    }

    @Test func aReadingWithoutSomeFilesIsSaidAndTriedAgainSooner() async {
        let harness = Harness()
        await harness.feed.set(.success(harness.reading([.yellow], missed: 1)))
        let model = harness.model()
        await model.tick()
        #expect(model.warnings.count == 1 && model.problem == .incomplete && model.readAt == nil)
        // What can't be understood won't be better in five minutes.
        await harness.feed.set(.success(harness.reading([.yellow], dropped: 1)))
        harness.now += 60
        await model.tick()
        #expect(model.problem == .incomplete && model.readAt == harness.now)
    }

    @Test func oldMessagesThatSayNothingAnyMoreAreLetGo() async {
        let harness = Harness()
        let old = harness.now.addingTimeInterval(-15 * 86400)
        func message(_ id: String, until end: Date) -> (URL, MeteoAlarmMessage) {
            let warning = SampleWarnings.warning(id, .yellow, .wind, old, end, issued: old)
            return (URL(string: "https://example.com/\(id)")!, MeteoAlarmMessage(id: id, sent: old, warnings: [warning]))
        }
        let messages = Dictionary(uniqueKeysWithValues: [message("over", until: old + 3600), message("long", until: harness.now + 3600)])
        await harness.feed.set(.success(MeteoAlarmReading(messages: messages)))
        await harness.model().tick()
        #expect(harness.cache.kept?.messages.values.map(\.id) == ["long"])
    }

    @Test func theLevelsAreChosenWithoutReadingAgain() async {
        let harness = Harness()
        await harness.feed.set(.success(harness.reading([.yellow, .orange])))
        let model = harness.model()
        await model.tick()
        await model.use(.orangeAndRed, area: .west)
        #expect(model.warnings.map(\.level) == [.orange])
        await model.use(.all, area: .west)
        #expect(model.warnings.count == 2)
        #expect(await harness.feed.asked.count == 1)
        await model.use(.off, area: .west)
        #expect(model.warnings.isEmpty && model.readAt == nil && harness.cache.kept == nil)
    }

    @Test func anotherAreaIsReadAtOnceAndTheOldOnesAnswerIsDropped() async {
        let harness = Harness()
        await harness.feed.set(.success(harness.reading([.red])))
        await harness.feed.slowDown()
        let model = harness.model()
        let slow = Task { await model.tick() }
        await harness.feed.waits()
        await harness.feed.set(.success(harness.reading([.yellow])))
        await model.use(.all, area: .srem)
        await harness.feed.letGo()
        await slow.value
        #expect(await harness.feed.asked == [.west, .srem])
        #expect(model.warnings.map(\.level) == [.yellow] && harness.cache.kept?.area == .srem && !model.isLoading)
    }

    @Test func theSettingsAreTheWeathersAndFetchNoWeather() async {
        let (harness, settings) = (Harness(), MemorySettings())
        settings.kept.city = WeatherCity(name: "Somewhere", location: WeatherLocation(latitude: 1, longitude: 2)!)
        var made = 0
        let weather = WeatherModel(
            makeSource: { _, _ in
                made += 1
                return SampleWeather()
            },
            isSignedIn: { false }, settingsStore: settings, cache: NoWeather(),
            makeWarnings: { harness.model($0.warnings, area: $0.area) }
        )
        #expect(weather.settings.warnings == .all && weather.settings.area == nil)
        await weather.warn(.orangeAndRed, area: .east)
        #expect(settings.kept.warnings == .orangeAndRed && settings.kept.area == .east && settings.kept.city != nil)
        #expect(await harness.feed.asked == [.east])
        #expect(made == 0)
    }

    /// Saved before #155, or by a build that knows another area.
    @Test func olderSettingsStillLoad() throws {
        let old = try JSONDecoder().decode(WeatherSettings.self, from: Data(#"{"choice":"apple","screen":"columns"}"#.utf8))
        #expect(old.choice == .apple && old.screen == .columns && old.warnings == .all && old.area == nil)
        let odd = try JSONDecoder().decode(WeatherSettings.self, from: Data(#"{"choice":"apple","warnings":"some","area":"XX001"}"#.utf8))
        #expect(odd.choice == .apple && odd.warnings == .all && odd.area == nil)
    }
}

private struct NoWeather: WeatherCache {
    func load() -> WeatherReport? { nil }
    func save(_ report: WeatherReport) {}
    func clear() {}
}

// MARK: The network

/// Answers by the address's path, without a network.
private final class FakeNet: URLProtocol, @unchecked Sendable {
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        func answer(_ status: Int, _ headers: [String: String] = [:]) -> HTTPURLResponse {
            HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!
        }
        switch url.lastPathComponent {
        case "headers":
            client?.urlProtocol(self, didReceive: answer(200), cacheStoragePolicy: .notAllowed)
            let headers = (request.allHTTPHeaderFields ?? [:]).map { "\($0.key): \($0.value)" }.sorted().joined(separator: "\n")
            client?.urlProtocol(self, didLoad: Data(headers.utf8))
        case "long":
            client?.urlProtocol(self, didReceive: answer(200), cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(count: 5000))
        case "said": client?.urlProtocol(self, didReceive: answer(200, ["Content-Length": "5000"]), cacheStoragePolicy: .notAllowed)
        case "away":
            let new = URLRequest(url: URL(string: "https://example.com/headers")!)
            client?.urlProtocol(self, wasRedirectedTo: new, redirectResponse: answer(302, ["Location": new.url!.absoluteString]))
        default: client?.urlProtocol(self, didReceive: answer(503), cacheStoragePolicy: .notAllowed)
        }
        client?.urlProtocolDidFinishLoading(self)
    }
}

struct MeteoAlarmFetchTests {
    private func get(_ path: String, limit: Int = 4000) async throws -> Data {
        try await MeteoAlarmFetch(protocols: [FakeNet.self]).data(from: URL(string: "https://feeds.example.com/\(path)")!, limit: limit)
    }

    @Test func theRequestSaysNothingAboutTheHousehold() async throws {
        let headers = String(decoding: try await get("headers"), as: UTF8.self)
        #expect(headers.contains("User-Agent: Hestia") && headers.contains("Accept-Language: en"))
        #expect(!headers.contains("Cookie") && !headers.contains("Authorization"))
    }

    @Test(arguments: ["long", "said"])
    func anOversizedAnswerIsCutOff(path: String) async throws {
        await #expect(throws: MeteoAlarmError.tooLarge) { try await get(path) }
    }

    @Test func anAnswerFromElsewhereOrAnErrorIsNoAnswer() async throws {
        await #expect(throws: (any Error).self) { try await get("away") }
        await #expect(throws: MeteoAlarmError.server(503)) { try await get("down") }
    }
}
