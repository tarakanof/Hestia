import Foundation
import HestiaKit

/// A city typed in Settings, found by the geocoder.
struct WeatherCity: Codable, Equatable {
    var name: String
    var location: WeatherLocation
}

/// The form of the weather screen (#148). The raw values are saved: another
/// one is a case, its title and its view in `WeatherScreenContent`.
enum WeatherScreenStyle: String, Codable, CaseIterable {
    case dayLine, livingSky, columns

    var title: String {
        switch self {
        case .dayLine: String(localized: "Day line", bundle: .app, locale: .app)
        case .livingSky: String(localized: "Living sky", bundle: .app, locale: .app)
        case .columns: String(localized: "Columns", bundle: .app, locale: .app)
        }
    }
}

extension WeatherEffects {
    var title: String {
        switch self {
        case .all: String(localized: "All", bundle: .app, locale: .app)
        case .calm: String(localized: "Calm", bundle: .app, locale: .app)
        case .still: String(localized: "Still", bundle: .app, locale: .app)
        }
    }
}

/// Weather settings: not secret, kept in UserDefaults.
struct WeatherSettings: Codable, Equatable {
    var choice: WeatherSourceChoice = .automatic
    /// Where Apple Weather looks; nil means Home Assistant's home location.
    var city: WeatherCity?
    /// The Home Assistant entity; nil means the first one HA has.
    var entity: String?
    /// What a tap on the weather opens.
    var screen: WeatherScreenStyle = .dayLine
    /// The official warnings to show, and the area they are for (#155).
    var warnings: WarningChoice = .all
    var area: WarningArea?
    /// How lively the sky is, on Home and on the weather screen.
    var effects: WeatherEffects = .all
}

extension WeatherSettings {
    /// A field an older build didn't save, or a value only a later one knows,
    /// gives its default and leaves the others as they are.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        choice = (try? values.decodeIfPresent(WeatherSourceChoice.self, forKey: .choice)) ?? choice
        city = (try? values.decodeIfPresent(WeatherCity.self, forKey: .city)) ?? nil
        entity = (try? values.decodeIfPresent(String.self, forKey: .entity)) ?? nil
        screen = (try? values.decodeIfPresent(WeatherScreenStyle.self, forKey: .screen)) ?? screen
        warnings = (try? values.decodeIfPresent(WarningChoice.self, forKey: .warnings)) ?? warnings
        area = (try? values.decodeIfPresent(WarningArea.self, forKey: .area)) ?? nil
        effects = (try? values.decodeIfPresent(WeatherEffects.self, forKey: .effects)) ?? effects
    }
}

protocol WeatherSettingsStore {
    func load() -> WeatherSettings
    func save(_ settings: WeatherSettings)
}

/// Keeps the last report across launches.
protocol WeatherCache {
    func load() -> WeatherReport?
    func save(_ report: WeatherReport)
    func clear()
}

/// Why a source gave no weather, as Settings explains it.
enum WeatherProblem: Equatable {
    /// Apple Weather isn't turned on for Hestia's App ID yet.
    case notAllowed
    case noLocation
    case noEntity
    case signedOut
    case unreachable
    case malformed

    var message: String {
        switch self {
        case .notAllowed: String(localized: "Not set up for this build of Hestia yet (WeatherKit is off for its App ID).", bundle: .app, locale: .app)
        case .noLocation: String(localized: "Type a city below, or sign in to Home Assistant, so Apple Weather knows where the panel is.", bundle: .app, locale: .app)
        case .noEntity: String(localized: "Home Assistant has no weather entity. Add a weather integration in Home Assistant.", bundle: .app, locale: .app)
        case .signedOut: String(localized: "Sign in to Home Assistant to use its weather.", bundle: .app, locale: .app)
        case .unreachable: String(localized: "Couldn't reach the weather service.", bundle: .app, locale: .app)
        case .malformed: String(localized: "The weather service answered with something unexpected.", bundle: .app, locale: .app)
        }
    }

    var logName: String { String(describing: self) }
}

extension WeatherProvider {
    var title: String {
        switch self {
        case .apple: "Apple Weather"
        case .homeAssistant: "Home Assistant"
        case .sample: "Sample weather"
        }
    }
}

/// Fetches the weather every 20 minutes from the chosen source, keeps the last
/// report (also across launches) and says what went wrong. Weather is not
/// personal; the location and city are never logged.
@MainActor
final class WeatherModel: ObservableObject {
    @Published private(set) var report: WeatherReport?
    @Published private(set) var settings: WeatherSettings
    @Published private(set) var problems: [WeatherProvider: WeatherProblem] = [:]
    /// The same problems, in the order the sources were tried.
    @Published private(set) var problemList: [(provider: WeatherProvider, problem: WeatherProblem)] = []
    @Published private(set) var isLoading = false

    let policy = WeatherRefresh()
    /// Official warnings, read on their own; their settings are the weather's.
    let warnings: WarningsModel
    private let makeSource: (WeatherProvider, WeatherSettings) -> WeatherSource
    private let isSignedIn: () async -> Bool
    private let plan: (WeatherSourceChoice, Bool) -> [WeatherProvider]
    private let settingsStore: WeatherSettingsStore
    private let cache: WeatherCache
    private let now: () -> Date
    private var lastAttempt: Date?
    /// Whether Home Assistant was signed in when the sources were last chosen.
    private var signedInAtRefresh: Bool?
    /// Only the latest refresh may publish, so a slow old one can't win.
    private var generation = 0

    init(
        makeSource: @escaping (WeatherProvider, WeatherSettings) -> WeatherSource,
        isSignedIn: @escaping () async -> Bool,
        settingsStore: WeatherSettingsStore,
        cache: WeatherCache,
        makeWarnings: @MainActor (WeatherSettings) -> WarningsModel = WarningsModel.sample,
        plan: @escaping (WeatherSourceChoice, Bool) -> [WeatherProvider] = { $0.order(signedIn: $1) },
        now: @escaping () -> Date = { Date() }
    ) {
        self.makeSource = makeSource
        self.isSignedIn = isSignedIn
        self.plan = plan
        self.settingsStore = settingsStore
        self.cache = cache
        self.now = now
        let settings = settingsStore.load()
        self.settings = settings
        warnings = makeWarnings(settings)
        report = cache.load().flatMap { Self.allowed($0, by: settings.choice) ? $0 : nil }
    }

    /// "Home Assistant: Couldn't reach …", one line per failed source, in the
    /// order they were tried.
    var problemLines: [String] {
        problemList.map { "\($0.provider.title): \($0.problem.message)" }
    }

    /// The report to show now: nil when there is none or it's over a day old.
    func shown(at date: Date) -> WeatherReport? {
        guard let report, policy.isUsable(fetchedAt: report.fetchedAt, now: date) else { return nil }
        return report
    }

    func age(at date: Date) -> WeatherRefresh.Age? {
        report.map { policy.age(of: $0.fetchedAt, now: date) }
    }

    /// Called every second; fetches when the policy says it's time.
    func tick() async {
        guard !isLoading,
              policy.isDue(fetchedAt: report?.fetchedAt, lastAttempt: lastAttempt, now: now())
        else { return }
        await refresh()
    }

    /// Tries the sources in order and keeps the first report.
    func refresh() async {
        generation += 1
        let mine = generation
        lastAttempt = now()
        isLoading = true
        defer { if mine == generation { isLoading = false } }

        let settings = settings
        let signedIn = await isSignedIn()
        signedInAtRefresh = signedIn
        let order = plan(settings.choice, signedIn)
        var problems: [(provider: WeatherProvider, problem: WeatherProblem)] = []
        if order.isEmpty { problems.append((.homeAssistant, .signedOut)) }
        for provider in order {
            let started = Date()
            do {
                let answer = try await makeSource(provider, settings).report()
                guard mine == generation else { return }
                // The hours gone by, for the snow that lies (#151).
                let fresh = answer.keepingPast(of: report)
                report = fresh
                publish(problems)
                cache.save(fresh)
                let windy = fresh.hours.filter { $0.wind != nil }.count
                let directed = fresh.hours.filter { $0.wind?.direction != nil }.count
                Log.weather.notice(
                    "loaded from \(provider.rawValue, privacy: .public): \(fresh.hours.count, privacy: .public) hours (\(windy, privacy: .public) with wind, \(directed, privacy: .public) with its direction), \(fresh.days.count, privacy: .public) days, \(fresh.past?.count ?? 0, privacy: .public) hours gone by, \(fresh.location == nil ? "no place for the moon" : "a place for the moon", privacy: .public), in \(Date().timeIntervalSince(started), format: .fixed(precision: 2), privacy: .public) s"
                )
                return
            } catch {
                let problem = Self.problem(for: error)
                problems.append((provider, problem))
                Log.weather.error("\(provider.rawValue, privacy: .public) failed: \(problem.logName, privacy: .public)")
            }
        }
        guard mine == generation else { return }
        // Keep what is on screen; the policy retries in a few minutes.
        publish(problems)
    }

    private func publish(_ list: [(provider: WeatherProvider, problem: WeatherProblem)]) {
        problemList = list
        problems = Dictionary(list, uniquingKeysWith: { _, last in last })
    }

    /// Changes a setting, keeps it, and fetches again from the right source.
    func update(_ change: (inout WeatherSettings) -> Void) async {
        let old = settings
        var changed = old
        change(&changed)
        guard changed != old else { return }
        settings = changed
        settingsStore.save(changed)
        if let report, !Self.stillValid(report, from: old, after: changed) {
            // Weather for another source, place or entity: not what was asked for.
            self.report = nil
            cache.clear()
        }
        Log.weather.notice("settings changed, source \(changed.choice.rawValue, privacy: .public)")
        await refresh()
    }

    /// Another form of the same weather: kept, and nothing is fetched again.
    func show(as screen: WeatherScreenStyle) {
        guard screen != settings.screen else { return }
        settings.screen = screen
        settingsStore.save(settings)
        Log.weather.notice("weather screen \(screen.rawValue, privacy: .public)")
    }

    /// Which warnings, and for which area: the weather itself isn't fetched again.
    func warn(_ choice: WarningChoice, area: WarningArea?) async {
        guard choice != settings.warnings || area != settings.area else { return }
        (settings.warnings, settings.area) = (choice, area)
        settingsStore.save(settings)
        Log.weather.notice("warnings \(choice.rawValue, privacy: .public), \(area == nil ? "no area" : "an area", privacy: .public)")
        await warnings.use(choice, area: area)
    }

    /// The same weather, livelier or calmer: nothing is fetched again.
    func show(effects: WeatherEffects) {
        guard effects != settings.effects else { return }
        settings.effects = effects
        settingsStore.save(settings)
        Log.weather.notice("weather effects \(effects.rawValue, privacy: .public)")
    }

    /// Home Assistant's sign-in status changed: fetch again when that changes
    /// which sources apply.
    func signInChanged() async {
        guard await isSignedIn() != signedInAtRefresh else { return }
        await refresh()
    }

    /// A kept report still answers the changed settings: same kind of source,
    /// and for Apple Weather the same city, for Home Assistant the same entity.
    private static func stillValid(
        _ report: WeatherReport, from old: WeatherSettings, after new: WeatherSettings
    ) -> Bool {
        guard allowed(report, by: new.choice) else { return false }
        switch report.provider {
        case .apple: return old.city == new.city
        case .homeAssistant: return old.entity == new.entity
        case .sample: return true
        }
    }

    private static func allowed(_ report: WeatherReport, by choice: WeatherSourceChoice) -> Bool {
        switch (choice, report.provider) {
        case (.automatic, _), (_, .sample): true
        case (.apple, .apple), (.homeAssistant, .homeAssistant): true
        default: false
        }
    }

    private static func problem(for error: Error) -> WeatherProblem {
        if let error = error as? WeatherError {
            switch error {
            case .noLocation: return .noLocation
            case .noEntity: return .noEntity
            case .signedOut: return .signedOut
            case .malformed: return .malformed
            case .server: return .unreachable
            }
        }
        if let error = error as? HAAuthError, error == .signedOut { return .signedOut }
        if error is URLError { return .unreachable }
        if AppleWeatherFailure.isNotAllowed(error) { return .notAllowed }
        return .unreachable
    }
}

/// Settings in UserDefaults.
struct DefaultsWeatherSettings: WeatherSettingsStore {
    static let key = "weather.settings"
    var defaults = UserDefaults.standard

    func load() -> WeatherSettings {
        defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(WeatherSettings.self, from: $0) } ?? WeatherSettings()
    }

    func save(_ settings: WeatherSettings) {
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: Self.key) }
    }
}

extension JSONFile: WeatherCache where Value == WeatherReport {}
extension JSONFile: WarningsCache where Value == KeptWarnings {}

/// A value kept as a JSON file in Application Support.
struct JSONFile<Value: Codable> {
    let name: String

    private var url: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent(name)
    }

    func load() -> Value? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    func save(_ value: Value) {
        guard let url, let data = try? JSONEncoder().encode(value) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func clear() {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
