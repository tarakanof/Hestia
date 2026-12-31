import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// The engraved weather behind Paper's Home (#152).
@MainActor
@Suite(.serialized)
struct PaperHomeSceneTests {
    /// Down to the hairline the city stands on, half the date row above the
    /// header's end.
    private static let size = CGSize(width: 1024, height: HomeLayout.headerHeight(screen: 768) - HomeDateRow.height / 2)
    private static let unit = size.height / HeaderArt.designHeight
    private static let moment = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 23, hour: 21, minute: 35))!
    nonisolated static let lights: [HeaderScene.Light] = [.dawn, .day, .dusk, .night]

    private static func scene(_ light: HeaderScene.Light, _ condition: WeatherCondition, wind: Double = 9) -> HeaderScene {
        HeaderSceneryTests.scene(light, condition, wind: wind)
    }

    private static func header(
        _ scene: HeaderScene, condition: WeatherCondition = .partlyCloudy, temperature: Double = -12, age: WeatherRefresh.Age? = nil,
        width: CGFloat = size.width, shows: Bool = true
    ) -> some View {
        var report = WeatherReport(
            now: WeatherNow(temperature: temperature, condition: condition, wind: scene.wind), hours: [], days: [],
            provider: .sample, fetchedAt: moment
        )
        report.now.isDaylight = scene.light != .night
        var page = GlanceContent(
            now: moment, access: .granted, days: days(moment), calendar: .current, weather: report, weatherAge: age,
            members: MemberSample.tiles(4)
        )
        page.fixedScene = scene
        page.showsWords = shows
        return page.environment(\.pageLook, PageLook(.paper)).environment(\.headerMotion, .snapshot)
            .frame(width: width, height: 768).frame(height: size.height, alignment: .top).clipped()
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

    /// The sun's rays are clear of the people, from its rise to its setting,
    /// and end inside the room that the words leave.
    @Test(arguments: [0.0, 0.5, 1])
    func theSunKeepsClearOfThePeople(along: Double) {
        let x = HeaderScenery.paperSun(along: along, width: 1024, height: Self.size.height, inset: 288)
        let rays = 40 * Self.unit
        #expect(x + rays <= 1024 - 288)
        #expect(x - rays >= 1024 - 288 - HeaderScenery.moonRoom(height: Self.size.height) - 18)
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
        let bytes = try rgba(image)
        func alpha(_ x: Int) -> [Int] { (0..<height).map { Int(bytes[($0 * width + x) * 4 + 3]) } }
        func apart(_ a: Int, _ b: Int) -> Int { zip(alpha(a), alpha(b)).reduce(0) { $0 + abs($1.0 - $1.1) } }
        // The step over the edge is like any other.
        let usual = stride(from: 20, to: width - 20, by: 7).map { apart($0, $0 + 3) }.max()!
        #expect(apart(width - 2, 1) <= usual, "\(apart(width - 2, 1)) against \(usual)")
    }

    // MARK: Behind the words

    nonisolated static let looks: [(HeaderScene.Light, WeatherCondition)] = lights.flatMap { light in WeatherCondition.allCases.map { (light, $0) } }

    /// The clock and the weather's words are read over the drawing, whatever
    /// the weather: every line there is far paler than the ink.
    @Test(.tags(.good), arguments: looks, [1024.0, 928])
    func theWordsStandOutFromTheDrawing(look: (HeaderScene.Light, WeatherCondition), width: Double) throws {
        var scene = Self.scene(look.0, look.1, wind: 15)
        scene.landscape = SeasonTests.scene(.winterSnowfall, look.0, speed: 15).landscape
        let picture = try #require(ImageRenderer(content: Self.header(scene, condition: look.1, width: width, shows: false)).cgImage)
        // The clock, and the weather's words in the middle, left of the Moon's
        // room and the people.
        let hasRoom = scene.moon != nil || scene.sun != nil || scene.lightning
        let middle = (222 + width - 288 - (hasRoom ? HeaderScenery.moonRoom(height: Self.size.height) : 0)) / 2
        for area in [CGRect(x: 24, y: 18, width: 180, height: 68), CGRect(x: middle - 110, y: 16, width: 220, height: 64)] {
            let shades = try HeaderSceneryTests.luminances(picture, in: area)
            let ink = scene.ink(in: .paper)
            #expect(HeaderSceneryTests.worst(ink.text, over: shades) >= 7, "\(area)")
            #expect(HeaderSceneryTests.worst(ink.warm, over: shades) >= 3 && HeaderSceneryTests.worst(ink.cold, over: shades) >= 3, "\(area)")
        }
    }

    /// Nothing pales the sky behind the clock: a clear patch there looks like a hole.
    @Test(arguments: lights)
    func theSkyGoesOnBehindTheClock(light: HeaderScene.Light) throws {
        let scene = Self.scene(light, .cloudy)
        let area = CGRect(x: 10, y: 6, width: 200, height: 86)
        let home = try #require(ImageRenderer(content: Self.header(scene, condition: .cloudy, shows: false)).cgImage)
        let sky = try #require(ImageRenderer(content: HeaderScenery(scene: scene, height: Self.size.height, theme: .paper)
            .environment(\.headerMotion, .snapshot).frame(width: Self.size.width, height: Self.size.height)).cgImage)
        let (shown, bare) = (try HeaderSceneryTests.luminances(home, in: area), try HeaderSceneryTests.luminances(sky, in: area))
        #expect(zip(shown, bare).allSatisfy { abs($0 - $1) < 0.01 })
    }

    /// The river runs under the bank and is gone where the date's words are.
    @Test(arguments: [HeaderScene.Light.day, .night])
    func theRiverRunsBetweenTheBankAndTheDate(light: HeaderScene.Light) throws {
        let view = HeaderScenery(scene: Self.scene(light, .clear), height: Self.size.height, theme: .paper)
            .environment(\.headerMotion, .snapshot).frame(width: Self.size.width, height: Self.size.height)
            .padding(.bottom, 30).background(Paper.paper)
        let picture = try #require(ImageRenderer(content: view).cgImage)
        let paper = HeaderSceneryTests.luminance(Paper.paper)
        func marked(_ y: CGFloat, _ high: CGFloat) throws -> Int {
            try HeaderSceneryTests.luminances(picture, in: CGRect(x: 0, y: Self.size.height + y, width: 1024, height: high)).filter { paper - $0 > 0.05 }.count
        }
        #expect(try marked(1, 8) > 500)
        #expect(try marked(PaperHomeArt.river, 14) == 0)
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
        var sizes = PartSizes(height: Self.size.height)
        var heaviest: [WeatherEffects: (Double, String)] = [:]
        for look in SeasonTests.Look.allCases {
            for condition in WeatherCondition.allCases {
                for light in [HeaderScene.Light.day, .night] {
                    var scene = Self.scene(light, condition, wind: 15)
                    scene.landscape = SeasonTests.scene(look, light, speed: 15).landscape
                    for effects in WeatherEffects.allCases {
                        let size = sizes.megabytes(scene.shown(with: effects).paperHomeParts)
                        if size > heaviest[effects]?.0 ?? 0 { heaviest[effects] = (size, "\(look) \(condition) \(light)") }
                    }
                }
            }
        }
        for (effects, (size, name)) in heaviest { print("COST paper \(effects.rawValue): \(size) MB, \(name)") }
        #expect(heaviest[.all]!.0 < 12)
    }

    // MARK: Moving

    /// Everything that moves does so on screen, and stands once Home is covered.
    @Test func itMovesOnlyWhileItMay() async throws {
        let window = try testWindow()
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

    private static func days(_ now: Date) -> [AgendaDay] {
        Agenda.days(GlanceSample.events, now: now, count: 1, calendar: .current)
    }

    // MARK: Looked at

    private static func write(_ view: some View, _ name: String) throws {
        let chosen = Pictures.language()
        let renderer = ImageRenderer(content: view.appLanguage(chosen))
        renderer.scale = 2
        let folder = try #require(Pictures.folder)
        let language = Locale.current.language.languageCode?.identifier ?? "en"
        try #require(renderer.uiImage?.pngData()).write(to: folder.appendingPathComponent("\(name)-\(language).png"))
    }

    /// Every condition by each light, the wind from either side.
    @Test(.enabled(if: Pictures.areWanted), arguments: lights)
    func aSheetOfEveryCondition(light: HeaderScene.Light) throws {
        try Self.write(VStack(spacing: 6) {
            ForEach(WeatherCondition.allCases, id: \.self) { condition in
                Self.header(Self.scene(light, condition), condition: condition)
            }
        }, "sheet-paper-\(light.rawValue)")
    }

    /// Every season, and the narrow page beside the rail.
    @Test(.enabled(if: Pictures.areWanted), arguments: [HeaderScene.Light.day, .night])
    func aSheetOfTheYear(light: HeaderScene.Light) throws {
        try Self.write(VStack(spacing: 6) {
            ForEach(SeasonTests.Look.allCases, id: \.self) { look in
                Self.header(SeasonTests.scene(look, light, west: look == .autumnRain), age: look == .summer ? .hours(5) : nil, width: 928)
            }
        }, "sheet-paper-year-\(light.rawValue)")
    }
}
