import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// Columns (#148): what a tap opens, what it draws again, and its words.
@MainActor
@Suite(.serialized)
struct WeatherColumnsTests {
    private static let size = CGSize(width: 1024, height: 768)
    private static var now: Date { Calendar.current.date(bySettingHour: 14, minute: 35, second: 0, of: .now)! }

    private static func timeline(hours: Int = 150) -> WeatherTimeline {
        WeatherTimeline(SampleWeather.report(now: now, hours: hours), now: now, calendar: .current)
    }

    private static func host(_ view: some View) throws -> (UIWindow, UIView) {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        let host = UIHostingController(rootView: view.frame(width: size.width, height: size.height).ignoresSafeArea())
        window.rootViewController = host
        window.isHidden = false
        return (window, host.view)
    }

    // MARK: Taps

    @Test func aTapOpensADayAndTheNextOneClosesIt() throws {
        let (timeline, choice) = (Self.timeline(), WeatherColumnsChoice())
        #expect(choice.open(in: timeline).index == 0)
        choice.choose(timeline.days[2])
        #expect(choice.open(in: timeline).index == 2)
        let part = try #require(timeline.parts(of: timeline.days[2], calendar: .current).first)
        choice.toggle(part)
        #expect(choice.part == part.id)
        choice.toggle(part)
        #expect(choice.part == nil)
        choice.toggle(part)
        // Another day opens with its parts closed.
        choice.choose(timeline.days[0])
        #expect(choice.part == nil && choice.open(in: timeline).index == 0)
    }

    @Test func theDayOpenStaysTheSameDayPastMidnight() throws {
        let midnight = try #require(Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Self.now)))
        let report = SampleWeather.report(now: Self.now, hours: 150)
        let before = Self.timeline()
        let after = WeatherTimeline(report, now: midnight.addingTimeInterval(60), calendar: .current)
        let choice = WeatherColumnsChoice()
        choice.choose(before.days[2])
        #expect(choice.open(in: after).index == 1 && choice.open(in: after).date == before.days[2].date)
        choice.choose(before.days[0])
        #expect(choice.open(in: after).index == 0)
    }

    /// The wall iPad is ten years old: a tap draws only the day it opens.
    @Test(arguments: Theme.allCases)
    func aTapDrawsNoOtherColumnAndEachSkyOnce(theme: Theme) async throws {
        let (timeline, choice) = (Self.timeline(), WeatherColumnsChoice())
        let (window, _) = try Self.host(
            WeatherColumns(timeline: timeline, age: .fresh, calendar: .current, choice: choice).environment(\.weatherLook, WeatherLook(theme))
        )
        defer { window.isHidden = true }
        /// Until no picture was drawn for a while.
        func settle() async throws {
            var (drawn, quiet) = (-1, 0)
            while quiet < 3 {
                try await Task.sleep(nanoseconds: 100_000_000)
                (drawn, quiet) = (choice.store.drawn, choice.store.drawn == drawn ? quiet + 1 : 0)
            }
        }
        try await settle()
        var columns = 0
        WeatherColumn.draws.seen = { _ in columns += 1 }
        defer { WeatherColumn.draws.seen = nil }

        choice.toggle(try #require(timeline.parts(of: timeline.days[0], calendar: .current).last))
        try await settle()
        for day in [1, 2, 3, 4, 5, 0] {
            choice.choose(timeline.days[day])
            try await settle()
        }
        #expect(columns == 0)
        let drawn = choice.store.drawn
        #expect(drawn > 0)
        for day in [1, 2, 3, 4, 5, 0] {
            choice.choose(timeline.days[day])
            try await settle()
        }
        #expect(choice.store.drawn == drawn)
        #expect(columns == 0)
    }

    // MARK: The setting

/// The wind's figure stands near the close button: its words go under it, on
    /// the page (#149).
    @Test func theWindsWordsGoUnderItsFigure() async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        let screen = WeatherScreenContent(
            now: Self.now, report: SampleWeather.report(now: Self.now, hours: 150), age: .fresh, isLoading: false, problems: [],
            calendar: .current, style: .columns, close: {}
        )
        let (window, view) = try Self.host(screen.environment(\.headerMotion, .snapshot))
        defer { window.isHidden = true }
        try await Task.sleep(nanoseconds: 300_000_000)
        func picture() -> UIImage {
            UIGraphicsImageRenderer(bounds: view.bounds).image { _ in view.drawHierarchy(in: view.bounds, afterScreenUpdates: true) }
        }
        let gusts = String(localized: "Gusts up to \("")", bundle: .app, locale: .app).trimmingCharacters(in: .whitespaces)
        let figure = try #require(AccessibilityTree.elements(in: view).first {
            $0.accessibilityLabel?.contains(gusts) == true && $0.accessibilityTraits.contains(.button)
        })
        let place = view.convert(figure.accessibilityFrame, from: nil)
        let before = picture()
        #expect(figure.accessibilityActivate())
        try await Task.sleep(nanoseconds: 300_000_000)
        let after = picture()
        if let folder = ProcessInfo.processInfo.environment["HESTIA_SNAPSHOT_DIR"] {
            try after.pngData()?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("columns-wind-\(Locale.app.identifier).png"))
        }
        func shades(_ image: UIImage, _ area: CGRect) throws -> [Double] {
            try HeaderSceneryTests.luminances(#require(image.cgImage?.cropping(to: area.applying(.init(scaleX: image.scale, y: image.scale)))),
                                              in: CGRect(origin: .zero, size: CGSize(width: area.width * image.scale, height: area.height * image.scale)))
        }
        func changes(_ area: CGRect) throws -> Bool {
            try zip(shades(before, area), shades(after, area)).contains { abs($0 - $1) > 0.05 }
        }
        #expect(try changes(CGRect(x: place.midX.rounded(), y: place.maxY.rounded() + 12, width: 60, height: 40)))
        // Neither at the close button nor cut by the page's edge.
        #expect(try !changes(CGRect(x: 944, y: 0, width: 80, height: 200)))
    }

        @Test func theChosenScreenShowsAtOnce() async throws {
        let scratch = "hestia.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: scratch))
        defer { defaults.removePersistentDomain(forName: scratch) }
        let weather = WeatherModel(
            makeSource: { _, _ in SampleWeather() }, isSignedIn: { false },
            settingsStore: DefaultsWeatherSettings(defaults: defaults), cache: OneReport(), plan: { _, _ in [.sample] }
        )
        var columns = 0
        WeatherColumn.draws.seen = { _ in columns += 1 }
        defer { WeatherColumn.draws.seen = nil }
        let (window, _) = try Self.host(ThemedWeather(theme: .frame, weather: weather, fixedNow: Self.now, close: {}))
        defer { window.isHidden = true }
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(columns == 0)
        weather.show(as: .columns)
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(columns >= 6)
    }

    // MARK: Layout

    @Test(arguments: [CGFloat(980), 1150, 1322], [CGFloat(0), 8])
    func theColumnsFillThePageWhicheverIsOpen(width: CGFloat, gap: CGFloat) {
        let days = Self.timeline().days
        let layouts = days.map { WeatherColumnsLayout(size: CGSize(width: width, height: 650), days: days, open: $0.index, gap: gap) }
        for layout in layouts {
            let last = layout.x(5) + (layout.open == 5 ? layout.wide : layout.closed)
            #expect(layout.x(0) == 0 && abs(last - width) < 0.5)
            #expect(layout.closed >= 88 && layout.wide >= 460)
            // One scale, whichever is open: the bars don't move.
            #expect(layout.scale == layouts[0].scale)
        }
        let scale = layouts[0].scale
        #expect(scale.y(9) < scale.y(-2) && scale.y(-2) <= 650 - WeatherColumnsLayout.Scale.bottom)
    }

    // MARK: Words

    private static func forecast(_ falls: [WeatherPeriod.Fall], _ condition: WeatherCondition, wind: WeatherPeriod.StrongWind? = nil) throws -> WeatherPeriod.Forecast {
        let timeline = Self.timeline()
        var forecast = try #require(timeline.parts(of: timeline.days[0], calendar: .current).first?.forecast)
        (forecast.falls, forecast.condition, forecast.wind) = (falls, condition, wind)
        return forecast
    }

    @Test func aPartSaysWhenAndHowMuchAndOnlyStrongWind() throws {
        let (six, nine) = (Self.now, Self.now.addingTimeInterval(3 * 3600))
        func rain(_ start: Date?, _ end: Date?, _ amount: Double? = nil, _ chance: Double? = nil) -> WeatherPeriod.Fall {
            .init(kind: .rain, start: start, end: end, amount: amount, chance: chance)
        }
        let (rainy, storm, cloudy) = (WeatherCondition.rain.title, WeatherCondition.thunderstorm.title, WeatherCondition.cloudy.title)
        #expect(WeatherColumnsText.sky(try Self.forecast([], .cloudy)) == "\(cloudy).")
        #expect(WeatherColumnsText.sky(try Self.forecast([rain(nil, nil, nil, 0.8)], .rain)) == "\(rainy), 80%.")
        let spell = WeatherColumnsText.sky(try Self.forecast([rain(six, nine, 2)], .thunderstorm, wind: .gusts(17)))
        #expect(spell.hasPrefix("\(storm) \(hourText(six))–\(hourText(nine)), "))
        #expect(spell.contains(WeatherText.wind(17, locale: .app).replacingOccurrences(of: " ", with: "\u{A0}")))
        #expect(WeatherColumnsText.sky(try Self.forecast([rain(nil, nil, 2)], .rain), hasFigures: false) == "\(rainy).")
        let both = WeatherColumnsText.sky(try Self.forecast([rain(nil, six), .init(kind: .snow, start: six, end: nil)], .snow))
        #expect(both.contains(rainy) && both.contains(WeatherCondition.snow.title))
        #expect(both.components(separatedBy: hourText(six)).count == 3)
        #expect(WeatherColumnsText.sky(try Self.forecast([], .windy, wind: .unmeasured)) == "\(WeatherCondition.windy.title).")
    }

    /// The day's name keeps 4.5:1 over every sky of every theme.
    @Test(arguments: Theme.allCases, HeaderSceneryTests.looks.indices)
    func theDaysNameStandsOutFromItsSky(theme: Theme, index: Int) throws {
        let (light, condition) = HeaderSceneryTests.looks[index]
        let scene = HeaderSceneryTests.scene(light, condition, wind: 12)
        let look = WeatherLook(theme)
        let renderer = ImageRenderer(content: HeaderScenery(scene: scene, height: 150, showsCity: false, theme: theme, isOnCard: true)
            .environment(\.headerMotion, .snapshot).frame(width: 630, height: 150))
        let shades = try HeaderSceneryTests.luminances(#require(renderer.cgImage), in: CGRect(x: 150, y: 18, width: 230, height: 68))
        let ink = theme == .frame ? scene.ink.text : look.ink
        #expect(HeaderSceneryTests.worst(ink, over: shades) >= 4.5, "\(light.rawValue) \(condition)")
    }
}

private struct OneReport: WeatherCache {
    func load() -> WeatherReport? { SampleWeather.report(now: Date(), hours: 150) }
    func save(_ report: WeatherReport) {}
    func clear() {}
}
