import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// The warnings on Home and the weather screens (#155), in pictures and words.
/// Shown in a window: the sheet scrolls, which `ImageRenderer` can't draw. The
/// pictures are written as in `ThemeSnapshotTests`.
@MainActor
@Suite(.serialized)
struct WarningViewsTests {
    private static var now: Date { Calendar.current.date(bySettingHour: 14, minute: 35, second: 0, of: .now)! }
    private static func at(_ hour: Int, _ day: Int = 0, minute: Int = 0) -> Date {
        let calendar = Calendar.current
        return calendar.date(byAdding: .minute, value: (day * 24 + hour) * 60 + minute, to: calendar.startOfDay(for: now))!
    }

    nonisolated static let states = ["dayline", "dayline-one", "dayline-day", "columns", "columns-many", "columns-part", "columns-later", "sheet", "sheet-long", "no-weather", "home", "home-crowded"]
    nonisolated static let names = Theme.allCases.flatMap { theme in states.map { "\(theme.rawValue)-warnings-\($0)" } }

    /// A worst case for every place: many at once, long names and long texts.
    private static var many: [WeatherWarning] {
        [
            SampleWarnings.warning("a", .red, .rainFlood, at(9), at(47), issued: at(7), isLong: true),
            SampleWarnings.warning("b", .orange, .snowIce, at(20), at(30), issued: at(7), isLong: true),
            SampleWarnings.warning("c", .yellow, .highTemperature, at(0, 1), at(0, 2), issued: at(7), isLong: true),
            SampleWarnings.warning("d", .yellow, .wind, at(6, 4), at(20, 4), issued: at(7), isLong: true),
        ]
    }

    private static func screen(_ theme: Theme, _ state: String) -> AnyView {
        let isMany = ["dayline", "columns-many", "columns-part", "sheet-long"].contains(state)
        let samples = SampleWarnings.warnings(now: now)
        let warnings = (isMany ? many : state == "dayline-one" ? [samples[0]] : state == "columns-later" ? [samples[1]] : samples).upcoming(at: now)
        let report = SampleWeather.report(now: now, hours: 150)
        if state.hasPrefix("home") {
            let tiles = MemberSample.tiles(state == "home" ? 4 : 8)
            let days = Agenda.days(GlanceSample.events, now: now, count: 2, calendar: .current)
            let level: WeatherWarning.Level = state == "home" ? .yellow : .red
            switch theme {
            case .frame:
                return AnyView(GlanceContent(
                    now: now, access: .granted, days: Array(days.prefix(1)), calendar: .current, weather: report,
                    weatherAge: state == "home" ? .fresh : .hours(5), warning: level, members: tiles, openWeather: {}
                ))
            case .paper: return AnyView(PaperGlance(now: now, access: .granted, days: days, weather: report, weatherAge: .hours(5), warning: level, members: tiles, openWeather: {}))
            case .dial: return AnyView(DialGlance(now: now, access: .granted, days: days, calendar: .current, weather: state == "home" ? report : nil, warning: level, members: tiles, openWeather: {}))
            }
        }
        return AnyView(
            WeatherScreenContent(
                now: now, report: state == "no-weather" ? nil : report, age: .fresh, isLoading: false, problems: [], calendar: .current,
                style: state.hasPrefix("columns") ? .columns : .dayLine, opensAt: .init(day: state == "dayline-day" ? 2 : 0),
                columnsOpenAt: .init(part: state == "columns-part" ? 0 : nil), warnings: warnings, showsWarnings: state.hasPrefix("sheet"), close: {}
            )
            .environment(\.weatherLook, WeatherLook(theme))
            .environment(\.colorScheme, theme == .dial ? .dark : .light)
        )
    }

    @Test(arguments: names)
    func draws(name: String) async throws {
        let parts = name.split(separator: "-", maxSplits: 2).map(String.init)
        let chosen = AppLanguage(code: ProcessInfo.processInfo.environment["HESTIA_APP_LANGUAGE"])
        if chosen != .system { AppText.use(chosen) }
        let (window, _) = try Self.host(Self.screen(try #require(Theme(rawValue: parts[0])), parts[2]).appLanguage(chosen))
        defer { window.isHidden = true }
        try await Task.sleep(nanoseconds: 400_000_000)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.5
        let image = UIGraphicsImageRenderer(size: Self.size, format: format).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        #expect(image.size == Self.size)
        if let folder = ProcessInfo.processInfo.environment["HESTIA_SNAPSHOT_DIR"] {
            let language = chosen == .system ? Locale.current.language.languageCode?.identifier ?? "en" : "app-\(chosen.rawValue)"
            try #require(image.pngData()).write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name)-\(language).png"))
        }
    }

    private static let size = CGSize(width: 1024, height: 768)

    private static func host(_ view: some View) throws -> (UIWindow, UIView) {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        let host = UIHostingController(rootView: view.environment(\.headerMotion, .snapshot).frame(width: size.width, height: size.height).ignoresSafeArea())
        window.rootViewController = host
        window.isHidden = false
        return (window, host.view)
    }

    /// A tap on the strip opens the sheet, and × puts it away.
    @Test(arguments: WeatherScreenStyle.allCases)
    func theStripOpensTheSheet(style: WeatherScreenStyle) async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        let (window, view) = try Self.host(WeatherScreenContent(
            now: Self.now, report: SampleWeather.report(now: Self.now, hours: 150), age: .fresh, isLoading: false, problems: [],
            calendar: .current, style: style, warnings: SampleWarnings.warnings(now: Self.now).upcoming(at: Self.now), close: {}
        ))
        defer { window.isHidden = true }
        func labels() -> [NSObject] { AccessibilityTree.elements(in: view) }
        let kind = WarningText.kind(.wind)
        // Whose own words only the sheet has.
        let words = "MeteoAlarm"
        try await Task.sleep(nanoseconds: 400_000_000)
        #expect(!labels().contains { $0.accessibilityLabel?.contains(words) == true })
        // Day line opens at the worst, which is not today's.
        let strip = try #require(labels().first {
            $0.accessibilityTraits.contains(.button) && $0.accessibilityLabel?.contains(kind) == true
        })
        #expect(strip.accessibilityActivate())
        try await Task.sleep(nanoseconds: 500_000_000)
        #expect(labels().contains { $0.accessibilityLabel?.contains(words) == true })
    }

    /// The wall iPad: the minute's redraw leaves graph and columns alone, a
    /// warning that ends draws only what it was on.
    @Test func onlyADayWhoseWarningChangesIsDrawnAgain() throws {
        let timeline = WeatherTimeline(SampleWeather.report(now: Self.now, hours: 150), now: Self.now, calendar: .current)
        let scale = WeatherColumnsLayout(size: Self.size, days: timeline.days, open: 0, gap: 8).scale
        func column(_ level: WeatherWarning.Level?) -> WeatherColumn {
            WeatherColumn(look: WeatherLook(.frame), day: timeline.days[1], warning: level, layout: scale, today: timeline.days[0].date, calendar: .current) {}
        }
        #expect(column(.yellow) == column(.yellow) && column(.yellow) != column(.red) && column(nil) != column(.yellow))
    }

    // MARK: Where they fall

    @Test func daysHaveTheirWorstSignAndTheGraphItsHours() {
        let timeline = WeatherTimeline(SampleWeather.report(now: Self.now, hours: 150), now: Self.now, calendar: .current)
        let warnings = Self.many.upcoming(at: Self.now)
        #expect(WarningDays.levels(warnings, timeline: timeline, calendar: .current) == [0: .red, 1: .red, 4: .yellow])
        let bands = WarningDays.bands(warnings, in: timeline.days[0].window)
        // Cut off at the window's ends; the red one hides those under it.
        #expect(bands == [.init(hours: timeline.days[0].window, level: .red)])
        let evening = SampleWarnings.warning("e", .yellow, .fog, Self.at(17), Self.at(35), issued: Self.at(0))
        #expect(WarningDays.bands([Self.many[1], evening], in: timeline.days[0].window) == [
            .init(hours: DateInterval(start: Self.at(17), end: Self.at(20)), level: .yellow),
            .init(hours: DateInterval(start: Self.at(20), end: Self.at(30)), level: .orange),
            .init(hours: DateInterval(start: Self.at(30), end: Self.at(35)), level: .yellow),
        ])
    }

    /// Late in the evening Home already shows tomorrow's: Columns, open at today,
    /// must say it too, and count those on days it has no column for.
    @Test func columnsStripSaysAWarningOfAnotherDay() throws {
        func strip(_ warnings: [WeatherWarning], _ day: Int = 0) -> WarningDays.Strip? {
            WarningDays.Strip(warnings.upcoming(at: Self.now), on: Self.at(0, day), now: Self.now, calendar: .current)
        }
        let night = SampleWarnings.warning("night", .red, .rain, Self.at(1, 1), Self.at(12, 1), issued: Self.at(0))
        let evening = SampleWarnings.warning("evening", .yellow, .wind, Self.at(17), Self.at(23), issued: Self.at(0))
        #expect(strip([]) == nil)
        let other = try #require(strip([night]))
        #expect(other.warning == night && other.others.isEmpty && other.when == WarningText.when(night, now: Self.now, calendar: .current))
        let today = try #require(strip([night, evening]))
        #expect(today.warning == evening && today.others == [night])
        #expect(today.when == WarningText.hours(evening, on: Self.at(0), now: Self.now, calendar: .current))
        // Under tomorrow's name, one of today says that it is.
        for (end, words) in [
            (Self.at(23), String(localized: "Today, until \(hourText(Self.at(23)))", bundle: .app, locale: .app)),
            (Self.at(0, 1).addingTimeInterval(-1), String(localized: "Today, until midnight", bundle: .app, locale: .app)),
        ] {
            let holds = SampleWarnings.warning("holds", .yellow, .wind, Self.at(9), end, issued: Self.at(0))
            #expect(strip([holds], 1)?.when == words && strip([holds])?.when != words)
        }
        #expect(strip([night, evening], 1)?.warning == night && strip([night, evening], 9)?.warning == night)
    }

    // MARK: Words

    @Test func theHoursInWords() {
        func when(_ from: Date, _ to: Date) -> String {
            WarningText.when(SampleWarnings.warning("a", .yellow, .wind, from, to, issued: Self.at(0)), now: Self.now, calendar: .current)
        }
        func text(_ date: Date) -> String { hourText(date) }
        func day(_ date: Date) -> String { date.formatted(.appDateTime.day().month(.wide)) }
        let (today, tomorrow) = (DayLineText.day(Self.now, now: Self.now, calendar: .current), DayLineText.day(Self.at(0, 1), now: Self.now, calendar: .current))
        #expect(when(Self.at(17), Self.at(23)) == "\(today), \(text(Self.at(17)))–\(text(Self.at(23)))")
        // As the service writes a day's end.
        #expect(when(Self.at(0, 1), Self.at(0, 2).addingTimeInterval(-1)) == String(localized: "\(tomorrow), all day", bundle: .app, locale: .app))
        #expect(when(Self.at(9), Self.at(0, 1).addingTimeInterval(-1)) == String(localized: "Until midnight", bundle: .app, locale: .app))
        #expect(when(Self.at(9), Self.at(0, 3).addingTimeInterval(-1)) == String(localized: "Until the end of \(day(Self.at(0, 2)))", bundle: .app, locale: .app))
        #expect(when(Self.at(9), Self.at(18, 2)) == String(localized: "Until \(day(Self.at(0, 2))), \(text(Self.at(18)))", bundle: .app, locale: .app))
        #expect(when(Self.at(17), Self.at(18, 2)) == "\(today), \(text(Self.at(17))) – \(day(Self.at(0, 2))), \(text(Self.at(18)))")
    }

    @Test func theHoursOfOneDay() {
        let warning = SampleWarnings.warning("a", .yellow, .wind, Self.at(17), Self.at(18, 2), issued: Self.at(0))
        func hours(_ day: Int) -> String { WarningText.hours(warning, on: Self.at(0, day), now: Self.now, calendar: .current) }
        #expect(hours(0) == String(localized: "From \(hourText(Self.at(17)))", bundle: .app, locale: .app))
        #expect(hours(1) == String(localized: "All day", bundle: .app, locale: .app))
        #expect(hours(2) == String(localized: "Until \(hourText(Self.at(18)))", bundle: .app, locale: .app))
    }
}
