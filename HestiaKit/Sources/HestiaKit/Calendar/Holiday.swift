import Foundation

/// A picture for the local civil day, independent of the language and work calendar.
public enum Holiday: String, CaseIterable, Sendable {
    case tree = "new-year-tree"
    case fireworks = "new-year"

    case saintSava = "saint-sava"
    case womensDay = "womens-day"
    case mayDay = "may-day"
    case russiaDay = "russia-day"
    case easter, maslenitsa, birthday
    case valentine, sretenje, defender, victory, vidovdan, halloween, unity, armistice

    public static func at(_ now: Date, timeZone: TimeZone, events: [CalendarEvent]) -> Holiday? {
        if events.contains(where: { $0.isBirthday == true && $0.isOn(at: now) }) { return .birthday }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let day = calendar.dateComponents([.year, .month, .day, .hour], from: now)
        guard let year = day.year, let today = calendar.ordinality(of: .day, in: .year, for: now) else { return nil }
        let untilEaster = orthodoxEasterDay(year) - today
        if untilEaster == 0 { return .easter }

        switch (day.month, day.day) {
        case (12, 31): return .tree
        case (1, 13) where (day.hour ?? 0) >= 18: return .tree
        case (1, 1), (1, 2), (1, 14): return .fireworks
        case (1, 27): return .saintSava
        case (2, 14): return .valentine
        case (2, 15), (2, 16): return .sretenje
        case (2, 23): return .defender
        case (3, 8): return .womensDay
        case (5, 1), (5, 2): return .mayDay
        case (5, 9): return .victory
        case (6, 12): return .russiaDay
        case (6, 28): return .vidovdan
        case (10, 31): return .halloween
        case (11, 4): return .unity
        case (11, 11): return .armistice
        default: return (49...50).contains(untilEaster) ? .maslenitsa : nil
        }
    }

    /// Julian computus. Count from March 22, then add the Julian-to-Gregorian
    /// difference for this century. The result is a 1-based Gregorian day of year.
    private static func orthodoxEasterDay(_ year: Int) -> Int {
        let moon = (19 * (year % 19) + 15) % 30
        let sunday = (2 * (year % 4) + 4 * (year % 7) - moon + 34) % 7
        let offset = year / 100 - year / 400 - 2
        let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
        return (leap ? 82 : 81) + moon + sunday + offset
    }
}
