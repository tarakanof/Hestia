import Foundation
import HestiaKit

/// The last reading, kept across launches so a restart doesn't hide a warning.
struct KeptWarnings: Codable, Equatable {
    var area: WarningArea
    /// The last reading that had every file.
    var readAt: Date?
    var messages: [URL: MeteoAlarmMessage]
}

protocol WarningsCache {
    func load() -> KeptWarnings?
    func save(_ kept: KeptWarnings)
    func clear()
}

/// Why the warnings may not be all there are, as Settings explains it.
enum WarningsProblem: Equatable {
    case unreachable, malformed
    /// Some of the entries, not the feed.
    case incomplete

    var message: String {
        switch self {
        case .unreachable: String(localized: "Couldn't reach MeteoAlarm.", bundle: .app, locale: .app)
        case .malformed: String(localized: "MeteoAlarm answered with something unexpected.", bundle: .app, locale: .app)
        case .incomplete: String(localized: "Some warnings couldn't be read.", bundle: .app, locale: .app)
        }
    }
}

/// Reads the chosen area's official warnings from MeteoAlarm (#155), in the
/// weather's rhythm. Nothing is asked without an area or with warnings off.
///
/// `warnings` isn't published: Home and the weather screens look at it when
/// they are drawn, every minute, so a reading never draws them by itself.
@MainActor
final class WarningsModel: ObservableObject {
    typealias Reader = @Sendable (WarningArea, [URL: MeteoAlarmMessage]) async throws -> MeteoAlarmReading

    /// Of the chosen levels; those over are left out by who shows them.
    private(set) var warnings: [WeatherWarning] = []
    @Published private(set) var readAt: Date?
    @Published private(set) var problem: WarningsProblem?
    @Published private(set) var isLoading = false

    private let read: Reader
    private let cache: WarningsCache
    private let now: () -> Date
    private var choice: WarningChoice
    private var area: WarningArea?
    private var messages: [URL: MeteoAlarmMessage] = [:]
    private var lastAttempt: Date?
    private var failures = 0
    /// Only the latest reading may publish: the area may have changed.
    private var generation = 0

    init(choice: WarningChoice, area: WarningArea?, read: @escaping Reader, cache: WarningsCache, now: @escaping () -> Date = { Date() }) {
        (self.choice, self.area, self.read, self.cache, self.now) = (choice, area, read, cache, now)
        if choice != .off, let kept = cache.load(), kept.area == area {
            (messages, readAt) = (kept.messages, kept.readAt)
            select()
        }
    }

    /// Settings changed. Other levels are only chosen anew; another area, or
    /// Off, lets go of what was read.
    func use(_ choice: WarningChoice, area: WarningArea?) async {
        guard choice != self.choice || area != self.area else { return }
        let isSame = area == self.area && (choice == .off) == (self.choice == .off)
        (self.choice, self.area) = (choice, area)
        guard !isSame else { return select() }
        generation += 1
        (messages, readAt, problem, lastAttempt, failures, isLoading) = ([:], nil, nil, nil, 0, false)
        cache.clear()
        select()
        await tick()
    }

    /// Called every second; reads when it's time.
    func tick() async {
        let policy = WeatherRefresh().backingOff(after: failures)
        guard choice != .off, let area, !isLoading, policy.isDue(fetchedAt: readAt, lastAttempt: lastAttempt, now: now()) else { return }
        generation += 1
        let mine = generation
        let started = now()
        lastAttempt = started
        isLoading = true
        do {
            let reading = try await read(area, messages)
            guard mine == generation else { return }
            // Kept ones pile up while a file can't be had: let go of old ones that
            // say nothing any more.
            messages = reading.messages.filter { _, message in
                message.sent > started.addingTimeInterval(-14 * 86400) || message.warnings.contains { $0.end > started }
            }
            select()
            failures = reading.missed > 0 ? failures + 1 : 0
            if reading.missed == 0 { readAt = started }
            finish(with: reading.missed + reading.dropped > 0 ? .incomplete : nil)
            cache.save(KeptWarnings(area: area, readAt: readAt, messages: messages))
            let current = MeteoAlarm.warnings(in: messages.values).upcoming(at: started)
            let levels = WeatherWarning.Level.allCases.map { level in current.filter { $0.level == level }.count }
            Log.weather.notice(
                "warnings read: \(levels[0], privacy: .public) yellow, \(levels[1], privacy: .public) orange, \(levels[2], privacy: .public) red, \(reading.dropped, privacy: .public) dropped, \(reading.missed, privacy: .public) missed, in \(self.now().timeIntervalSince(started), format: .fixed(precision: 2), privacy: .public) s"
            )
        } catch {
            guard mine == generation else { return }
            failures += 1
            let isAnswer = switch error as? MeteoAlarmError {
            case .malformed, .tooLarge: true
            case .server, nil: false
            }
            finish(with: isAnswer ? .malformed : .unreachable)
            Log.weather.error("warnings failed: \(isAnswer ? "malformed" : "unreachable", privacy: .public), \(self.failures, privacy: .public) in a row")
        }
    }

    private func finish(with problem: WarningsProblem?) {
        if problem != self.problem { self.problem = problem }
        isLoading = false
    }

    private func select() { warnings = MeteoAlarm.warnings(in: messages.values).filter { choice.allows($0.level) } }
}

extension WarningsModel {
    /// MeteoAlarm over the network; `-sample-weather` has made-up warnings.
    static func live(_ settings: WeatherSettings) -> WarningsModel {
        let fetch = MeteoAlarmFetch()
        let source = MeteoAlarm { try await fetch.data(from: $0, limit: $1) }
        return WarningsModel(
            choice: settings.warnings, area: settings.area, read: { try await source.read($0, kept: $1) }, cache: FileWarningsCache()
        )
    }

    static func sample(_ settings: WeatherSettings) -> WarningsModel {
        WarningsModel(choice: settings.warnings, area: settings.area, read: { _, _ in
            MeteoAlarmReading(messages: Dictionary(uniqueKeysWithValues: SampleWarnings.warnings(now: Date()).map {
                (URL(fileURLWithPath: $0.id), MeteoAlarmMessage(id: $0.id, sent: $0.issued, warnings: [$0]))
            }))
        }, cache: NoWarningsCache())
    }
}

struct NoWarningsCache: WarningsCache {
    func load() -> KeptWarnings? { nil }
    func save(_ kept: KeptWarnings) {}
    func clear() {}
}

/// A JSON file in Application Support, beside the weather's.
struct FileWarningsCache: WarningsCache {
    private var url: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("warnings.json")
    }

    func load() -> KeptWarnings? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(KeptWarnings.self, from: data)
    }

    func save(_ kept: KeptWarnings) {
        guard let url, let data = try? JSONEncoder().encode(kept) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func clear() {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

/// Made-up warnings for previews, pictures and `-sample-weather`: a windy
/// evening today, and two days on.
enum SampleWarnings {
    static func warnings(now: Date, calendar: Calendar = .autoupdatingCurrent) -> [WeatherWarning] {
        let today = calendar.startOfDay(for: now)
        func at(_ hour: Int, day: Int = 0) -> Date { calendar.date(byAdding: .hour, value: day * 24 + hour, to: today)! }
        return [
            warning("wind", .yellow, .wind, at(17), at(23), issued: at(-15)),
            warning("snow", .orange, .snowIce, at(17, day: 2), at(18, day: 3), issued: at(9)),
        ]
    }

    static func warning(
        _ id: String, _ level: WeatherWarning.Level, _ kind: WeatherWarning.Kind, _ onset: Date, _ expires: Date, issued: Date, isLong: Bool = false
    ) -> WeatherWarning {
        let more = isLong ? 4 : 1
        func text(_ language: String, _ sender: String, _ headline: String, _ expect: String, _ act: String) -> WeatherWarning.Text {
            .init(
                language: language, headline: headline, description: expect,
                instruction: Array(repeating: act, count: more).joined(separator: " "), sender: sender
            )
        }
        return WeatherWarning(id: id, level: level, kind: kind, onset: onset, expires: expires, issued: issued, texts: [
            text("en-GB", "Sample weather service", "Sample warning, \(level)", "Gusts up to 22 m/s, stronger in places.",
                 "Clear the balcony and tie down what the wind can carry. Keep away from trees and scaffolding."),
            text("sr-Latn", "Primer meteorološke službe", "Primer upozorenja, \(level)", "Udari vetra do 22 m/s, mestimično i jači.",
                 "Sklonite stvari sa balkona i pričvrstite sve što vetar može da ponese. Držite se dalje od drveća i skela."),
        ])
    }
}
