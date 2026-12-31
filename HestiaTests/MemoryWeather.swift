import HestiaKit
@testable import Hestia

/// The last weather report, in memory.
final class MemoryCache: WeatherCache {
    var kept: WeatherReport?

    init(_ kept: WeatherReport? = nil) { self.kept = kept }

    func load() -> WeatherReport? { kept }
    func save(_ report: WeatherReport) { kept = report }
    func clear() { kept = nil }
}

/// Weather settings in memory: nothing saved by a hand run gets in.
final class MemorySettings: WeatherSettingsStore {
    var kept = WeatherSettings()
    func load() -> WeatherSettings { kept }
    func save(_ settings: WeatherSettings) { kept = settings }
}
