import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// The weather behind Dial's Home as light on dark (#153): no city, no ground,
/// and nothing over the timelines.
@MainActor
@Suite(.serialized)
struct DialHomeSkyTests {
    private static let size = CGSize(width: 1024, height: 768)
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// Noon by the clock, in the given light by the report's sun times.
    private static func report(
        _ light: HeaderScene.Light, _ condition: WeatherCondition, wind: Double = 12, temperature: Double = 5
    ) -> WeatherReport {
        let hour = 3600.0
        let (rise, set): (Double, Double) = switch light {
        case .dawn: (0, 9)
        case .day, .unknown: (-4, 5)
        case .dusk: (-9, 0)
        case .night: (-12, -4)
        }
        let day = DayForecast(
            date: now, high: 8, low: 1, condition: condition,
            sunrise: light == .unknown ? nil : now.addingTimeInterval(rise * hour),
            sunset: light == .unknown ? nil : now.addingTimeInterval(set * hour)
        )
        return WeatherReport(
            now: WeatherNow(
                temperature: temperature, condition: condition,
                wind: WeatherWind(speed: wind, gust: wind * 1.5, direction: 225)
            ),
            hours: [], days: [day], provider: .sample, fetchedAt: now,
            location: WeatherLocation(latitude: 44.8, longitude: 20.5)
        )
    }

    private static func scene(_ light: HeaderScene.Light, _ condition: WeatherCondition, wind: Double = 12) -> HeaderScene {
        HeaderScene(report(light, condition, wind: wind), now: now)
    }

    private static func home(_ report: WeatherReport?) -> some View {
        let calendar = Calendar.current
        return DialGlance(
            now: now, access: .granted, days: Agenda.days(GlanceSample.events, now: now, count: 2, calendar: calendar),
            calendar: calendar, weather: report,
            countdowns: [Countdown(title: "Summer holiday", day: CountdownDay(now.addingTimeInterval(17 * 86400), calendar: calendar))],
            openWeather: {}
        )
    }

    private static func picture(_ view: some View, size: CGSize) throws -> CGImage {
        let renderer = ImageRenderer(content: view.environment(\.headerMotion, .snapshot).frame(width: size.width, height: size.height))
        return try #require(renderer.cgImage)
    }

    // MARK: What is drawn

    /// The same scene decides; only the drawing is Dial's: no city, and no
    /// snow lies or drifts where there is no ground.
    @Test func nothingLiesWhereThereIsNoGround() {
        var scene = Self.scene(.night, .snow)
        scene.landscape = Landscape(season: .winter, wind: 12, snowLies: true, smoke: 1, flight: Flight(kind: .driftingSnow, strength: 1))
        let shown = DialHomeSky.shown(scene)
        #expect(shown.landscape?.snowLies == false && shown.landscape?.flight == nil)
        #expect(shown.fall == scene.fall && shown.clouds == scene.clouds && shown.moon == scene.moon)
        let parts = shown.dialHomeParts
        #expect(!parts.contains { part in
            if case .city = part { return true }
            if case .season(.tree) = part { return true }
            if case .season(.puff) = part { return true }
            if case .season(.drift) = part { return true }
            return false
        })
        // Leaves still fly.
        scene.landscape = Landscape(season: .autumn, wind: 12, flight: Flight(kind: .leaves, strength: 1))
        #expect(!DialHomeSky.shown(scene).flyerParts(.dial).isEmpty)
    }

    @Test(arguments: HeaderSceneryTests.looks.indices)
    func everyPictureCanBeDrawn(index: Int) {
        let (light, condition) = HeaderSceneryTests.looks[index]
        for part in DialHomeSky.shown(Self.scene(light, condition)).dialHomeParts {
            #expect(HeaderArt.draw(part, height: DialHomeSky.height, scale: 2) != nil, "\(part)")
        }
    }

    /// Hail is faint behind the words, which end higher here than on the
    /// weather screen, in the sky's design points.
    @Test func theWordsEndInsideTheSky() {
        #expect(DialHomeSky.words < HeaderArt.designHeight && DialHomeSky.words > HeaderArt.designHeight / 2)
    }

    // MARK: Readable

    /// The clock and the words keep 4.5:1 over everything drawn behind them.
    /// So does the date over the light; over what falls it keeps 3:1.
    @Test(arguments: HeaderSceneryTests.looks.indices)
    func theWordsStandOutFromTheSky(index: Int) throws {
        let (light, condition) = HeaderSceneryTests.looks[index]
        let scene = Self.scene(light, condition)
        let size = CGSize(width: Self.size.width, height: DialHomeSky.height)
        let picture = try Self.picture(DialHomeSky(scene: scene), size: size)
        let muted: Double = scene.fall == nil && !scene.hail ? 4.5 : 3
        for area in [CGRect(x: 36, y: 30, width: 360, height: 80), CGRect(x: 650, y: 30, width: 338, height: 74)] {
            let shades = try HeaderSceneryTests.luminances(picture, in: area)
            #expect(HeaderSceneryTests.worst(DialPalette.day.ink, over: shades) >= 4.5, "\(light.rawValue) \(condition) \(area)")
            #expect(HeaderSceneryTests.worst(DialHomeSky.mute, over: shades) >= muted, "\(light.rawValue) \(condition) \(area)")
        }
    }

    // MARK: The layout

    /// The sky ends where the timelines begin: whatever the weather does, the
    /// page under the header is the same, pixel for pixel. Leaves, hail, rain
    /// and fog are all in it.
    @Test(arguments: [WeatherCondition.thunderstorm, .hail, .snow, .sleet, .fog, .cloudy])
    func nothingFallsOverTheTimelines(condition: WeatherCondition) throws {
        let below = CGRect(x: 0, y: DialHomeSky.height, width: 700, height: Self.size.height - DialHomeSky.height)
        func page(_ condition: WeatherCondition) throws -> [Double] {
            try HeaderSceneryTests.luminances(Self.picture(Self.home(Self.report(.night, condition)), size: Self.size), in: below)
        }
        let clear = try page(.clear)
        let other = try page(condition)
        #expect(clear == other)
        // And the header itself does change.
        let header = CGRect(x: 0, y: 0, width: 1024, height: DialHomeSky.height)
        func sky(_ condition: WeatherCondition) throws -> [Double] {
            try HeaderSceneryTests.luminances(Self.picture(Self.home(Self.report(.night, condition)), size: Self.size), in: header)
        }
        #expect(try sky(.clear) != sky(condition))
    }

    // MARK: Looked at

    /// Every condition by day and by night, for the PR.
    @Test(arguments: [HeaderScene.Light.day, .night])
    func aSheetOfEveryCondition(light: HeaderScene.Light) throws {
        guard let folder = ProcessInfo.processInfo.environment["HESTIA_SNAPSHOT_DIR"] else { return }
        let chosen = AppLanguage(code: ProcessInfo.processInfo.environment["HESTIA_APP_LANGUAGE"])
        if chosen != .system { AppText.use(chosen) }
        let conditions = WeatherCondition.allCases
        let sheet = HStack(alignment: .top, spacing: 4) {
            ForEach(0..<2, id: \.self) { column in
                VStack(spacing: 4) {
                    ForEach(conditions.enumerated().filter { $0.offset % 2 == column }.map(\.element), id: \.self) { condition in
                        Self.home(Self.report(light, condition))
                            .frame(width: Self.size.width, height: 200, alignment: .top)
                            .frame(height: 200, alignment: .top)
                            .clipped()
                    }
                }
            }
        }
        let renderer = ImageRenderer(content: sheet.environment(\.headerMotion, .snapshot).appLanguage(chosen))
        renderer.scale = 1
        let image = try #require(renderer.uiImage)
        let name = "dial-home-sky-\(light.rawValue)-\(chosen == .system ? "en" : chosen.rawValue).png"
        try #require(image.pngData()).write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
    }
}
