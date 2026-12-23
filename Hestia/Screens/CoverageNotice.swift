import HestiaKit
import SwiftUI

/// What the screens say when the plans they show may not be all there are
/// (#111): whose are missing, or from when they are.
enum CoverageText {
    /// "Some plans may be missing: Mila · Dad as of 14:20"; nil when every
    /// plan is on screen.
    static func line(_ coverage: ScheduleCoverage, now: Date, calendar: Calendar, locale: Locale = .app) -> String? {
        let notices = coverage.notices.map { text($0, now: now, calendar: calendar, locale: locale) }
        return notices.isEmpty ? nil : notices.joined(separator: " · ")
    }

    /// What stands for a day with nothing in it: `free` only when that is
    /// known to be so.
    static func empty(_ coverage: ScheduleCoverage, free: String) -> String {
        if coverage.isConfirmed { return free }
        if coverage.hasNoCalendars { return String(localized: "No calendars to show", bundle: .app, locale: .app) }
        return coverage.isChecking
            ? String(localized: "Not loaded yet", bundle: .app, locale: .app)
            : String(localized: "Plans may be missing", bundle: .app, locale: .app)
    }

    private static func text(_ notice: ScheduleCoverage.Notice, now: Date, calendar: Calendar, locale: Locale) -> String {
        switch notice {
        case .off: return String(localized: "Calendars are off", bundle: .app, locale: locale)
        case .checking: return String(localized: "Checking the calendars…", bundle: .app, locale: locale)
        case .noCalendars: return String(localized: "No calendars to show", bundle: .app, locale: locale)
        case .unavailable: return String(localized: "The calendars can't be read right now", bundle: .app, locale: locale)
        case .missing(let names):
            return names.isEmpty
                ? String(localized: "Some plans may be missing", bundle: .app, locale: locale)
                : String(localized: "Some plans may be missing: \(names.joined(separator: ", "))", bundle: .app, locale: locale)
        case .old(let names, let asOf):
            let who = names.joined(separator: ", ")
            guard let asOf else {
                return names.isEmpty
                    ? String(localized: "Calendars may be out of date", bundle: .app, locale: locale)
                    : String(localized: "May be out of date: \(who)", bundle: .app, locale: locale)
            }
            let when = time(asOf, now: now, calendar: calendar, locale: locale)
            return names.isEmpty
                ? String(localized: "Calendars as of \(when)", bundle: .app, locale: locale)
                : String(localized: "\(who) as of \(when)", bundle: .app, locale: locale)
        }
    }

    /// "14:20" today; with the date on another day.
    private static func time(_ date: Date, now: Date, calendar: Calendar, locale: Locale) -> String {
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        return calendar.isDate(date, inSameDayAs: now)
            ? date.formatted(style.hour().minute())
            : date.formatted(style.day().month(.abbreviated).hour().minute())
    }
}

/// The notice beside the plans it is about; nothing when all are there.
struct CoverageLine: View {
    let coverage: ScheduleCoverage
    let now: Date
    let calendar: Calendar
    let look: FamilyLook
    var size: CGFloat = 14

    var body: some View {
        if let text = CoverageText.line(coverage, now: now, calendar: calendar) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Image(systemName: Self.symbol(coverage)).font(.system(size: size, weight: .semibold))
                Text(text).font(look.text(size, .semibold)).lineLimit(2)
            }
            // Darker than a caption: a gap on the page depends on it.
            .foregroundColor(look.ink.opacity(0.75))
            .accessibilityElement(children: .combine)
        }
    }

    static func symbol(_ coverage: ScheduleCoverage) -> String {
        if coverage.isChecking { return "arrow.triangle.2.circlepath" }
        return coverage.hasNoCalendars ? "calendar" : "exclamationmark.triangle"
    }
}
