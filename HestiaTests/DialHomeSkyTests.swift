import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// The weather behind Dial's Home as light on dark (#153), over Belgrade after
/// dark, and nothing over the timelines.
@MainActor
@Suite(.serialized)
struct DialHomeSkyTests {
    private static let size = CGSize(width: 1024, height: 768)
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// Midnight in Belgrade, a day from a full Moon: it is up.
    private static let moonlit = Date(timeIntervalSince1970: 1_800_572_400)

    /// Noon by the clock, in the given light by the report's sun times.
    private static func report(
        _ light: HeaderScene.Light, _ condition: WeatherCondition, wind: Double = 12, temperature: Double = 5,
        at now: Date = DialHomeSkyTests.now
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

    private static func home(
        _ report: WeatherReport?, warning: WeatherWarning.Level? = nil, at now: Date = DialHomeSkyTests.now,
        age: WeatherRefresh.Age? = nil
    ) -> some View {
        let calendar = Calendar.current
        return GlanceContent(
            now: now, access: .granted, days: Agenda.days(GlanceSample.events, now: now, count: 1, calendar: calendar),
            calendar: calendar, weather: report, weatherAge: age, warning: warning,
            members: MemberSample.tiles(4),
            countdowns: [Countdown(title: "Summer holiday", day: CountdownDay(now.addingTimeInterval(17 * 86400), calendar: calendar))],
            openWeather: {}
        ).environment(\.pageLook, PageLook(.dial))
    }

    private static func picture(_ view: some View, size: CGSize) throws -> CGImage {
        let renderer = ImageRenderer(content: view.environment(\.headerMotion, .snapshot).frame(width: size.width, height: size.height))
        return try #require(renderer.cgImage)
    }

    // MARK: What is drawn

    /// The same scene decides; only the drawing is Dial's: Belgrade with its
    /// lights on whatever the hour, its trees, smoke and snow.
    @Test(arguments: HeaderScene.Light.allCases)
    func theCityStandsThereWithItsLightsOn(light: HeaderScene.Light) {
        var scene = Self.scene(light, .snow)
        scene.landscape = Landscape(season: .winter, wind: 12, snowLies: true, smoke: 1, flight: Flight(kind: .driftingSnow, strength: 1))
        let parts = scene.dialHomeParts
        #expect(parts.contains(.dialCity(light, .winter, snow: true)))
        #expect(parts.contains(.season(.puff(onDark: true))) && scene.dialTrees.count == SeasonArt.trees)
        #expect(parts.contains(.season(.drift(.dial, onDark: true))))
        #expect(HeaderPalette(onDial: light).isDark && HeaderPalette(onDial: light).lamps > 0)
        // The log counts them.
        let counted = Dictionary(uniqueKeysWithValues: scene.movers(.dial, showsCity: true, strikes: true, width: 1024, height: DialHomeSky.height).map { ($0.kind, $0.layers) })
        #expect(counted["trees"] ?? 0 > 0 && counted["smoke"] ?? 0 > 0)
        // Calm takes the life, not the city.
        let calm = scene.shown(with: .calm)
        #expect(calm.dialTrees.isEmpty && calm.dialPuff == nil && calm.dialHomeParts.contains(.dialCity(light, nil, snow: false)))
    }

    /// Living sky's ring has no ground: there no snow lies or drifts.
    @Test func nothingLiesWhereThereIsNoGround() {
        var scene = Self.scene(.night, .snow)
        scene.landscape = Landscape(season: .winter, wind: 12, snowLies: true, smoke: 1, flight: Flight(kind: .driftingSnow, strength: 1))
        let shown = DialHomeSky.shown(scene)
        #expect(shown.landscape?.snowLies == false && shown.landscape?.flight == nil)
        #expect(shown.fall == scene.fall && shown.clouds == scene.clouds && shown.moon == scene.moon)
        // Leaves still fly.
        scene.landscape = Landscape(season: .autumn, wind: 12, flight: Flight(kind: .leaves, strength: 1))
        #expect(!DialHomeSky.shown(scene).flyerParts(.dial).isEmpty)
    }

    @Test(arguments: HeaderSceneryTests.looks.indices)
    func everyPictureCanBeDrawn(index: Int) {
        let (light, condition) = HeaderSceneryTests.looks[index]
        for part in Self.scene(light, condition).dialHomeParts {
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
    @Test(arguments: HeaderSceneryTests.looks.indices)
    func theWordsStandOutFromTheSky(index: Int) throws {
        let (light, condition) = HeaderSceneryTests.looks[index]
        let scene = Self.scene(light, condition)
        let size = CGSize(width: Self.size.width, height: DialHomeSky.height)
        // The Moon and the bolt stand beside the people, who are on their pills.
        let people = 18 + HomePeople.width(4) + 14
        let picture = try Self.picture(DialHomeSky(scene: scene, moonInset: people), size: size)
        let words = size.width - people - (scene.moon != nil || scene.lightning ? HeaderScenery.moonRoom(height: size.height) : 0)
        for area in [CGRect(x: 18, y: 12, width: 180, height: 80), CGRect(x: 250, y: 12, width: words - 250, height: 94)] {
            let shades = try HeaderSceneryTests.luminances(picture, in: area)
            #expect(HeaderSceneryTests.worst(DialPalette.day.ink, over: shades) >= 4.5, "\(light.rawValue) \(condition) \(area)")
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

    /// "Updated 5 hours ago" makes the header taller; the sky still reaches
    /// the top of the page.
    @Test(arguments: [WeatherRefresh.Age.hours(5), nil])
    func theSkyReachesTheTop(age: WeatherRefresh.Age?) throws {
        let picture = try Self.picture(Self.home(Self.report(.day, .clear), age: age), size: Self.size)
        let top = try HeaderSceneryTests.luminances(picture, in: CGRect(x: 500, y: 0, width: 200, height: 3))
        let page = HeaderSceneryTests.luminance(DialPalette.day.background)
        #expect(top.allSatisfy { $0 > page + 0.005 })
    }

    // MARK: Cost

    /// The pictures of the heaviest scene at 2×, for the PR; a ceiling, so
    /// that nobody adds megabytes unseen.
    @Test func thePicturesFitTheWallIPad() {
        var drawn: [HeaderArt.Part: Int] = [:]
        func bytes(_ part: HeaderArt.Part) -> Int {
            if let known = drawn[part] { return known }
            let size = HeaderArt.draw(part, height: DialHomeSky.height, scale: 2)
                .map { $0.image.bytesPerRow * $0.image.height } ?? 0
            drawn[part] = size
            return size
        }
        var heaviest = (megabytes: 0.0, name: "")
        for (light, condition) in HeaderSceneryTests.looks {
            for flight in [Flight.Kind.leaves, .petals, nil] {
                var scene = Self.scene(light, condition, wind: 15)
                scene.landscape = Landscape(season: .autumn, wind: 15, flight: flight.map { Flight(kind: $0, strength: 1) })
                let parts = Set(scene.dialHomeParts)
                let size = Double(parts.reduce(0) { $0 + bytes($1) }) / 1_048_576
                if size > heaviest.megabytes { heaviest = (size, "\(light) \(condition) \(String(describing: flight))") }
            }
        }
        print("COST dial home: \(heaviest.megabytes) MB, \(heaviest.name)")
        #expect(heaviest.megabytes < 12)
    }

    // MARK: Looked at

    /// The warning's sign (#155) beside the temperature, with the gusts in the
    /// words, and without weather; for the PR.
    @Test func aSheetWithAWarning() throws {
        guard let folder = ProcessInfo.processInfo.environment["HESTIA_SNAPSHOT_DIR"] else { return }
        let chosen = AppLanguage(code: ProcessInfo.processInfo.environment["HESTIA_APP_LANGUAGE"])
        if chosen != .system { AppText.use(chosen) }
        let looks: [(WeatherReport?, WeatherWarning.Level)] = [
            (Self.report(.day, .partlyCloudy), .yellow), (Self.report(.night, .thunderstorm), .red),
            (Self.report(.night, .clear, wind: 3), .orange), (nil, .orange),
        ]
        let moonlit = Self.report(.night, .clear, at: Self.moonlit)
        let sheet = VStack(spacing: 4) {
            Self.home(moonlit, at: Self.moonlit)
                .frame(width: Self.size.width, height: Self.size.height).frame(height: 230, alignment: .top)
                .clipped()
            // Beside the rail.
            Self.home(moonlit, warning: .yellow, at: Self.moonlit)
                .frame(width: 930, height: Self.size.height).frame(height: 230, alignment: .top)
                .clipped()
            ForEach(looks.indices, id: \.self) { index in
                Self.home(looks[index].0, warning: looks[index].1)
                    .frame(width: Self.size.width, height: Self.size.height).frame(height: 230, alignment: .top)
                    .clipped()
            }
        }
        let renderer = ImageRenderer(content: sheet.environment(\.headerMotion, .snapshot).appLanguage(chosen))
        let image = try #require(renderer.uiImage)
        let name = "dial-home-warning-\(chosen == .system ? "en" : chosen.rawValue).png"
        try #require(image.pngData()).write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
    }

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
                            .frame(width: Self.size.width, height: Self.size.height).frame(height: 230, alignment: .top)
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
