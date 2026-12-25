import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// The engraved weather behind Paper's Home (#152).
@MainActor
@Suite(.serialized)
struct PaperHomeSceneTests {
    private static let size = CGSize(width: 1024, height: PaperHomeHeader.height)
    private static let unit = PaperHomeHeader.height / HeaderArt.designHeight
    private static let moment = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 23, hour: 21, minute: 35))!
    nonisolated static let lights: [HeaderScene.Light] = [.dawn, .day, .dusk, .night]

    private static func scene(_ light: HeaderScene.Light, _ condition: WeatherCondition, wind: Double = 9) -> HeaderScene {
        HeaderSceneryTests.scene(light, condition, wind: wind)
    }

    private static func header(
        _ scene: HeaderScene, condition: WeatherCondition = .partlyCloudy, temperature: Double = -12, age: WeatherRefresh.Age? = nil,
        width: CGFloat = size.width, shows: Bool = true
    ) -> some View {
        PaperHomeHeader(
            now: moment, scene: scene,
            weather: WeatherReport(
                now: WeatherNow(temperature: temperature, condition: condition, wind: scene.wind), hours: [], days: [],
                provider: .sample, fetchedAt: moment
            ),
            weatherAge: age, moonInset: PaperHomeHeader.moonInset(width: width, now: moment), showsWords: shows
        )
        .foregroundColor(Paper.ink)
        .background(Paper.paper)
        .environment(\.headerMotion, .snapshot)
        .frame(width: width, height: size.height)
    }

    // MARK: What is drawn

    /// The scene decides: the same sky as Paper's weather screen, and the city.
    @Test func homeIsTheWeatherScreensSkyAndTheCity() {
        var looks = Set<Set<HeaderArt.Part>>()
        for condition in WeatherCondition.allCases {
            for light in HeaderScene.Light.allCases {
                let scene = Self.scene(light, condition)
                let parts = Set(scene.paperHomeParts)
                #expect(parts.isSuperset(of: scene.sketchParts(.paper).map(\.sharp)))
                #expect(parts.contains(scene.paperCity))
                for part in parts { #expect(HeaderArt.draw(part, height: Self.size.height, scale: 1) != nil, "\(part)") }
                if light == .day { looks.insert(parts) }
            }
        }
        // Lightning and thunder, rain and hail, … each its own; only the wind's
        // and the clouds' share a sky.
        #expect(looks.count >= WeatherCondition.allCases.count - 2)
    }

    @Test(arguments: SeasonTests.Look.allCases)
    func theCityLivesWithTheSeasonAndCalmTakesItsLife(look: SeasonTests.Look) {
        let scene = SeasonTests.scene(look)
        #expect(scene.paperTrees.count == PaperHomeArt.trees)
        #expect((scene.paperCurl != nil) == (scene.landscape!.smoke > 0))
        #expect(scene.paperCity == .paperHome(.city(isDark: false, snow: scene.landscape!.snowLies)))
        let calm = scene.shown(with: .calm)
        #expect(calm.paperTrees.isEmpty && calm.paperCurl == nil && calm.flyerParts(.paper).isEmpty && calm.driftPart(.paper) == nil)
        #expect(calm.paperCity == .paperHome(.city(isDark: false, snow: false)))
    }

    /// The log's figures are Paper's own layers, standing on its hairline.
    @Test func paperHasItsOwnTreesAndSmoke() throws {
        let scene = SeasonTests.scene(.winterBare)
        let land = try #require(scene.landscape)
        let bank = SeasonWays.Bank.of(.paper)
        let tiles = scene.paperTrees.compactMap { HeaderArt.draw($0, height: Self.size.height, scale: 2) }
        let curl = try #require(scene.paperCurl.flatMap { HeaderArt.draw($0, height: Self.size.height, scale: 2) })
        let trees = SeasonWays.trees(land, bank: bank, left: false, width: 1024, unit: Self.unit, tiles: tiles)
        let smoke = SeasonWays.smoke(land, bank: bank, left: false, onDark: false, width: 1024, unit: Self.unit, tile: curl)
        let counted = Dictionary(uniqueKeysWithValues: scene.movers(.paper, showsCity: true, strikes: true, width: 1024, height: Self.size.height)
            .map { ($0.kind, $0.layers) })
        #expect(counted["trees"] == trees.count && counted["smoke"] == smoke.count && trees.count > 8 && smoke.count > 8)
        #expect(trees.allSatisfy { abs($0.position.y - PaperHomeArt.bank.foot * Self.unit) < 0.01 })
        #expect(smoke.allSatisfy { $0.position.y > 90 && $0.position.y < Self.size.height })
        // Frame's stay where they were.
        #expect(SeasonWays.Bank.of(.frame).trees.count == SeasonWays.trees.count)
    }

    /// The city reaches the right edge of every iPad.
    @Test func theCityIsWideEnough() {
        #expect(PaperHomeArt.citySize.width * Self.unit >= 1376)
    }

    /// The engraved lines go on from one copy to the next.
    @Test(arguments: [HeaderSketch.Part.lines(dark: 2), .banks(.paper, isNear: true)])
    func theLinesMeetTheirCopy(part: HeaderSketch.Part) throws {
        let image = try #require(HeaderArt.draw(.sketch(part), height: 192, scale: 1)).image
        let (width, height) = (image.width, image.height)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        bytes.withUnsafeMutableBytes { buffer in
            CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        func alpha(_ x: Int) -> [Int] { (0..<height).map { Int(bytes[($0 * width + x) * 4 + 3]) } }
        func apart(_ a: Int, _ b: Int) -> Int { zip(alpha(a), alpha(b)).reduce(0) { $0 + abs($1.0 - $1.1) } }
        // The step over the edge is like any other.
        let usual = stride(from: 20, to: width - 20, by: 7).map { apart($0, $0 + 3) }.max()!
        #expect(apart(width - 2, 1) <= usual, "\(apart(width - 2, 1)) against \(usual)")
    }

    // MARK: Clear paper behind the words

    nonisolated static let looks: [(HeaderScene.Light, WeatherCondition)] = lights.flatMap { light in WeatherCondition.allCases.map { (light, $0) } }

    /// Behind the clock and the date there is paper, whatever the weather: no
    /// line there is darker than a light grey, and hardly any is seen.
    @Test(arguments: looks, [1024.0, 928])
    func thePaperIsClearBehindTheWords(look: (HeaderScene.Light, WeatherCondition), width: Double) throws {
        var scene = Self.scene(look.0, look.1, wind: 15)
        scene.landscape = SeasonTests.scene(.winterSnowfall, look.0, speed: 15).landscape
        let picture = try #require(ImageRenderer(content: Self.header(scene, condition: look.1, width: width, shows: false)).cgImage)
        for area in [CGRect(x: 40, y: 34, width: 160, height: 52), CGRect(x: width - 330, y: 28, width: 290, height: 56)] {
            let shades = try HeaderSceneryTests.luminances(picture, in: area)
            for color in [Paper.ink, WeatherLook(.paper).mute] {
                #expect(HeaderSceneryTests.worst(color, over: shades) >= 4.5, "\(area)")
            }
            let paper = HeaderSceneryTests.luminance(Paper.paper)
            let marked = shades.filter { paper - $0 > 0.12 }.count
            #expect(Double(marked) < Double(shades.count) * 0.01, "\(marked) of \(shades.count) in \(area)")
        }
    }

    /// Hail is full only under the words, and bounces off the hairline.
    @Test func hailKeepsToPapersGround() {
        let unit = Self.unit
        let stones = Hailstone.stones(width: 1024, height: Self.size.height, ground: (PaperHomeArt.ground - 2) * unit, isWindy: true, left: false)
        for stone in stones {
            #expect(stone.landing.y > (PaperHomeArt.ground - 8) * unit && stone.landing.y < Self.size.height + 4)
            for share in stride(from: 0.0, through: 1, by: 0.05) where stone.place(at: share).y < 104 {
                #expect(stone.opacity(at: share, words: PaperHomeArt.words * unit) <= 0.4)
            }
        }
        #expect(PaperHomeArt.words * unit >= 104)
    }

    // MARK: Cost

    /// The heaviest scene at 2×, for the PR, with a ceiling.
    @Test func thePicturesFitTheWallIPad() {
        var drawn: [HeaderArt.Part: Int] = [:]
        func bytes(_ part: HeaderArt.Part) -> Int {
            if let known = drawn[part] { return known }
            let size = HeaderArt.draw(part, height: Self.size.height, scale: 2).map { $0.image.bytesPerRow * $0.image.height } ?? 0
            drawn[part] = size
            return size
        }
        var heaviest: [WeatherEffects: (Double, String)] = [:]
        for look in SeasonTests.Look.allCases {
            for condition in WeatherCondition.allCases {
                for light in [HeaderScene.Light.day, .night] {
                    var scene = Self.scene(light, condition, wind: 15)
                    scene.landscape = SeasonTests.scene(look, light, speed: 15).landscape
                    for effects in WeatherEffects.allCases {
                        let size = Double(Set(scene.shown(with: effects).paperHomeParts).reduce(0) { $0 + bytes($1) }) / 1_048_576
                        if size > heaviest[effects]?.0 ?? 0 { heaviest[effects] = (size, "\(look) \(condition) \(light)") }
                    }
                }
            }
        }
        for (effects, (size, name)) in heaviest { print("COST paper \(effects.rawValue): \(size) MB, \(name)") }
        #expect(heaviest[.all]!.0 < 9)
    }

    // MARK: Moving

    /// Everything that moves does so on screen, and stands once Home is covered.
    @Test func itMovesOnlyWhileItMay() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true }
        func show(_ motion: HeaderMotion, _ effects: WeatherEffects) -> AnyView {
            AnyView(HeaderScenery(scene: SeasonTests.scene(.autumn), height: Self.size.height, moonInset: 600, theme: .paper)
                .environment(\.headerMotion, motion).weatherEffects(effects)
                .frame(width: Self.size.width, height: Self.size.height))
        }
        let host = UIHostingController(rootView: show(.live, .all))
        window.rootViewController = host
        window.isHidden = false
        func views<Kind: UIView>(_ view: UIView, _ kind: Kind.Type) -> [Kind] {
            (view as? Kind).map { [$0] } ?? view.subviews.flatMap { views($0, kind) }
        }
        func settles(_ done: () -> Bool) async throws -> Bool {
            for _ in 0..<60 where !done() { try await Task.sleep(nanoseconds: 100_000_000) }
            return done()
        }
        // Trees, smoke and leaves.
        #expect(try await settles { views(window, SpritesView.self).filter { $0.moving > 0 }.count == 3 })
        // The clouds glide, the engraved lines stand.
        #expect(views(window, TileStreamView.self).filter(\.isGliding).count == 2)
        for (motion, effects) in [(HeaderMotion.paused, WeatherEffects.all), (.live, .still)] {
            host.rootView = show(motion, effects)
            #expect(try await settles {
                views(window, SpritesView.self).allSatisfy { $0.moving == 0 } && views(window, TileStreamView.self).allSatisfy { !$0.isGliding }
            })
            host.rootView = show(.live, .all)
            #expect(try await settles { views(window, SpritesView.self).contains { $0.moving > 0 } })
        }
    }

    // MARK: The page

    /// The family's sample day as it was before the header grew (#80): every
    /// row of Today, and Tomorrow's first three whole.
    private static func page(_ scene: String) -> some View {
        func at(_ hour: Int, _ minute: Int = 0) -> Date { Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: .now)! }
        let now = scene == "night" ? at(21, 40) : at(14, 35)
        var report = SampleWeather.report(now: now)
        report.now.wind = WeatherWind(speed: 9, gust: 16, direction: 280)
        report.now.isDaylight = scene != "night"
        report.now.condition = scene == "night" ? .clear : scene == "warned" ? .thunderstorm : .partlyCloudy
        report.now.cloudCover = scene == "night" ? 0.1 : 0.4
        return PaperGlance(
            now: now, access: .granted, days: days(now), calendar: .current, weather: scene == "warned-only" ? nil : report,
            weatherAge: ["stale", "warned"].contains(scene) ? .hours(5) : nil, warning: scene.hasPrefix("warned") ? .orange : nil,
            members: MemberSample.tiles(4),
            countdowns: [Countdown(title: "Summer holiday", day: CountdownDay(year: 2027, month: 7, day: 1), emoji: "🏖")], openWeather: {}
        ).environment(\.headerMotion, .snapshot)
    }

    private static func days(_ now: Date) -> [AgendaDay] {
        Agenda.days(GlanceSample.events, now: now, count: 2, calendar: .current)
    }

    @Test(arguments: ["day", "night", "stale", "warned", "warned-only"], [1024.0, 928])
    func aPicturePerPage(scene: String, width: Double) throws {
        try Self.write(Self.page(scene).frame(width: width, height: 768), "page-paper-\(scene)-\(Int(width))")
    }

    /// The higher header takes no row: all of Today's, and Tomorrow's first
    /// three, end above the fade at the foot.
    @Test(arguments: ["day", "stale", "warned"], [1024.0, 928])
    func theSampleDaysRowsStillFit(scene: String, width: Double) async throws {
        final class Found { var frames: [String: CGRect] = [:] }
        let found = Found()
        let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
        window.frame = CGRect(x: 0, y: 0, width: width, height: 768)
        window.rootViewController = UIHostingController(
            rootView: Self.page(scene).frame(width: width, height: 768).onPreferenceChange(HomeRowFrames.self) { found.frames = $0 }.ignoresSafeArea()
        )
        window.isHidden = false
        defer { window.isHidden = true }
        for _ in 0..<60 where found.frames.isEmpty { try await Task.sleep(nanoseconds: 100_000_000) }
        let page = try #require(found.frames[HomeRowFrames.page])
        let days = Self.days(Calendar.current.date(bySettingHour: 14, minute: 35, second: 0, of: .now)!).map { day in
            // A long day leaves out what is over.
            let shown = HomeLayout.trimmed(day, limit: 5)
            return shown.allDay.map(\.id) + shown.timed.map(\.event.id)
        }
        #expect(days[0].count == 5 && days[1].count >= 3)
        for id in days[0] + days[1].prefix(3) {
            let row = try #require(found.frames[id], "\(id)")
            #expect(row.maxY <= page.maxY - 36, "\(id)")
        }
    }

    // MARK: Looked at

    private static func write(_ view: some View, _ name: String) throws {
        let chosen = AppLanguage(code: ProcessInfo.processInfo.environment["HESTIA_APP_LANGUAGE"])
        if chosen != .system { AppText.use(chosen) }
        let renderer = ImageRenderer(content: view.appLanguage(chosen))
        renderer.scale = 2
        let folder = ProcessInfo.processInfo.environment["HESTIA_SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0) } ?? FileManager.default.temporaryDirectory
        let language = Locale.current.language.languageCode?.identifier ?? "en"
        try #require(renderer.uiImage?.pngData()).write(to: folder.appendingPathComponent("\(name)-\(language).png"))
    }

    /// Every condition by each light, the wind from either side.
    @Test(arguments: lights)
    func aSheetOfEveryCondition(light: HeaderScene.Light) throws {
        try Self.write(VStack(spacing: 6) {
            ForEach(WeatherCondition.allCases, id: \.self) { condition in
                Self.header(Self.scene(light, condition), condition: condition)
            }
        }, "sheet-paper-\(light.rawValue)")
    }

    /// Every season, and the narrow page beside the rail.
    @Test(arguments: [HeaderScene.Light.day, .night])
    func aSheetOfTheYear(light: HeaderScene.Light) throws {
        try Self.write(VStack(spacing: 6) {
            ForEach(SeasonTests.Look.allCases, id: \.self) { look in
                Self.header(SeasonTests.scene(look, light, west: look == .autumnRain), age: look == .summer ? .hours(5) : nil, width: 928)
            }
        }, "sheet-paper-year-\(light.rawValue)")
    }
}
