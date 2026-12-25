import Foundation

/// An official warning for one area (#155): what, how bad and when. Kind and
/// level are ours to name; the texts stay as the weather service issued them.
public struct WeatherWarning: Codable, Equatable, Sendable, Identifiable {
    /// MeteoAlarm's levels above green, which means nothing is expected.
    public enum Level: Int, Codable, CaseIterable, Comparable, Sendable {
        case yellow = 2, orange, red

        public static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }

    /// By MeteoAlarm's numbers, its `awareness_type`.
    public enum Kind: Int, Codable, CaseIterable, Sendable {
        case wind = 1, snowIce, thunderstorm, fog, highTemperature, lowTemperature, coast, forestFire, avalanche, rain
        case flood = 12, rainFlood, sea, drought
    }

    /// One language's words, unchanged.
    public struct Text: Codable, Equatable, Sendable {
        /// "en-GB", "sr-Latn".
        public var language: String
        public var headline: String?
        public var description: String?
        public var instruction: String?
        public var sender: String

        public init(language: String, headline: String? = nil, description: String? = nil, instruction: String? = nil, sender: String) {
            (self.language, self.headline, self.description) = (language, headline, description)
            (self.instruction, self.sender) = (instruction, sender)
        }

        public var isSerbian: Bool { language.lowercased().hasPrefix("sr") }
    }

    public var id: String
    public var level: Level
    public var kind: Kind
    public var onset: Date
    public var expires: Date
    public var issued: Date
    /// Never empty.
    public var texts: [Text]

    public init(id: String, level: Level, kind: Kind, onset: Date, expires: Date, issued: Date, texts: [Text]) {
        (self.id, self.level, self.kind) = (id, level, kind)
        (self.onset, self.expires, self.issued, self.texts) = (onset, expires, issued, texts)
    }

    /// The end to show: the service ends a day at 23:59:59, which is midnight.
    public var end: Date { Date(timeIntervalSince1970: (expires.timeIntervalSince1970 / 60).rounded(.up) * 60) }

    /// English in English, Serbian in Latin letters in Russian; else what there is.
    public func text(inRussian: Bool) -> Text? {
        func first(_ prefix: String) -> Text? { texts.first { $0.language.lowercased().hasPrefix(prefix) } }
        return (inRussian ? first("sr-latn") ?? first("en") : first("en") ?? first("sr-latn")) ?? texts.first
    }

    public func isActive(at date: Date) -> Bool { onset <= date && date < end }

    /// The part of `window` it covers; nil for none.
    public func span(in window: DateInterval) -> DateInterval? {
        guard onset < end, let part = DateInterval(start: onset, end: end).intersection(with: window), part.duration > 0 else { return nil }
        return part
    }
}

extension Sequence where Element == WeatherWarning {
    /// Those not over yet, the worst first, then the soonest.
    public func upcoming(at now: Date) -> [WeatherWarning] {
        filter { now < $0.end }.sorted {
            if $0.level != $1.level { return $0.level > $1.level }
            return ($0.onset, $0.end, $0.id) < ($1.onset, $1.end, $1.id)
        }
    }

    /// Home's one sign: the worst that holds now or starts within three hours.
    public func sign(at now: Date) -> WeatherWarning? {
        upcoming(at: now).first { $0.onset <= now.addingTimeInterval(3 * 3600) }
    }

    /// Those that touch what is left of that day, in the same order.
    public func on(_ day: Date, now: Date, calendar: Calendar) -> [WeatherWarning] {
        guard let window = calendar.dateInterval(of: .day, for: day), now < window.end else { return [] }
        let left = DateInterval(start: Swift.max(window.start, now), end: window.end)
        return upcoming(at: now).filter { $0.span(in: left) != nil }
    }
}

/// Which warnings Settings lets through.
public enum WarningChoice: String, Codable, CaseIterable, Sendable {
    case all, orangeAndRed, off

    public func allows(_ level: WeatherWarning.Level) -> Bool {
        switch self {
        case .all: true
        case .orangeAndRed: level >= .orange
        case .off: false
        }
    }
}

/// The areas Serbia's service warns for, by their `EMMA_ID`.
public enum WarningArea: String, Codable, CaseIterable, Sendable {
    case banat = "RS001", backa = "RS002", belgrade = "RS003", east = "RS004", southEast = "RS005", southWest = "RS006"
    case kosovo = "RS007", pomoravlje = "RS008", srem = "RS009", sumadija = "RS010", west = "RS011"
}
