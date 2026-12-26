import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// Trees, smoke, leaves, petals and lying snow in the scene, and the Effects
/// setting (#151). What is decided is tested in HestiaKit's `LandscapeTests`.
@MainActor
@Suite(.serialized)
struct SeasonTests {
    enum Look: String, CaseIterable {
        case summer, summerCalm, autumn, autumnRain, winterBare, winterSnow, winterSnowfall
    }

    /// A look of the year with a wind of `speed`, from the east, or the west.
    static func scene(_ look: Look, _ light: HeaderScene.Light = .day, speed: Double = 9, west: Bool = false) -> HeaderScene {
        let condition: WeatherCondition = switch look {
        case .autumnRain: .rain
        case .winterSnowfall: .snow
        default: .partlyCloudy
        }
        var scene = HeaderSceneryTests.scene(light, condition, wind: look == .summerCalm ? 0 : speed)
        scene.blowsLeft = west
        let wind = look == .summerCalm ? 0 : speed
        let strength = min(max((wind - 3) / 9, 0), 1)
        scene.landscape = switch look {
        case .summer: Landscape(season: .summer, wind: wind, flight: Flight(kind: .petals, strength: strength))
        case .summerCalm: Landscape(season: .summer)
        case .autumn: Landscape(season: .autumn, wind: wind, smoke: 0.5, flight: Flight(kind: .leaves, strength: strength))
        case .autumnRain: Landscape(season: .autumn, wind: wind, smoke: 1, flight: Flight(kind: .leaves, strength: strength / 2))
        case .winterBare: Landscape(season: .winter, wind: wind, smoke: 1)
        case .winterSnow, .winterSnowfall:
            Landscape(season: .winter, wind: wind, snowLies: true, smoke: 1, flight: Flight(kind: .driftingSnow, strength: strength))
        }
        return scene
    }

    // MARK: What is drawn

    @Test(arguments: Look.allCases, HeaderScene.Light.allCases)
    func everyPictureCanBeDrawn(look: Look, light: HeaderScene.Light) {
        let scene = Self.scene(look, light)
        for part in scene.parts + scene.sketchParts(.paper) + scene.sketchParts(.dial) {
            #expect(HeaderArt.draw(part, height: 192, scale: 1) != nil, "\(part)")
        }
    }

    /// The bank's life is Home's; what flies is every sky's.
    @Test(arguments: Look.allCases)
    func theWeatherScreensHaveOnlyWhatFlies(look: Look) {
        let scene = Self.scene(look)
        func kinds(_ parts: [HeaderArt.Part]) -> Set<String> {
            Set(parts.compactMap { part in
                switch part {
                case .season(.tree): "tree"
                case .season(.puff): "smoke"
                case .season(.flyer): "flyer"
                case .season(.drift): "drift"
                case .city: "city"
                default: nil
                }
            })
        }
        let flying = kinds(scene.skyParts)
        #expect(flying.isSubset(of: ["flyer", "drift"]))
        #expect(kinds(scene.sketchParts(.paper)) == flying && kinds(scene.sketchParts(.dial)) == flying)
        #expect(kinds(scene.parts) == flying.union(["tree", "city"]).union(scene.landscape!.smoke > 0 ? ["smoke"] : []))
        #expect(flying.contains("drift") == (scene.landscape!.snowLies))
        // Calm goes back to the scene as it was before.
        #expect(kinds(scene.shown(with: .calm).parts) == ["city"])
    }

    /// A stronger wind in the same weather draws nothing new.
    @Test func anotherWindNeedsNoNewPicture() {
        #expect(Self.scene(.autumn, speed: 6).parts == Self.scene(.autumn, speed: 9).parts)
    }

    // MARK: What moves

    private static let width: CGFloat = 1024

    private static func tiles(_ parts: [HeaderArt.Part]) -> [HeaderArt.Tile] {
        parts.compactMap { HeaderArt.draw($0, height: 192, scale: 2) }
    }

    private static func sprites(_ look: Look, speed: Double = 9, left: Bool = false) throws -> (trees: [Sprite], smoke: [Sprite], flyers: [Sprite]) {
        let scene = scene(look, speed: speed)
        let land = try #require(scene.landscape)
        return (
            SeasonWays.trees(land, left: left, width: width, unit: 1, tiles: tiles(scene.treeParts)),
            tiles([scene.puffPart].compactMap { $0 }).first.map {
                SeasonWays.smoke(land, left: left, onDark: false, width: width, unit: 1, tile: $0)
            } ?? [],
            land.flight.map { SeasonWays.flyers(land, flight: $0, words: 126, width: width, unit: 1, tiles: tiles(scene.flyerParts(.frame))) } ?? []
        )
    }

    /// The log's figures are the layers there are.
    @Test(arguments: Look.allCases)
    func theCountedLayersAreTheMovingOnes(look: Look) throws {
        let scene = Self.scene(look)
        let made = try Self.sprites(look)
        let counted = Dictionary(uniqueKeysWithValues: scene.movers(.frame, showsCity: true, strikes: true, width: Self.width, height: 192).map { ($0.kind, $0.layers) })
        #expect(counted["trees"] == made.trees.count && made.trees.count > 8)
        #expect(counted["smoke"] ?? 0 == made.smoke.count)
        #expect((counted["leaves"] ?? 0) + (counted["petals"] ?? 0) == made.flyers.count)
        #expect(made.flyers.count <= SeasonWays.mostFlyers)
        let sky = scene.movers(.dial, showsCity: false, strikes: true, width: Self.width, height: 192).map(\.kind)
        #expect(!sky.contains("trees") && !sky.contains("smoke"))
        #expect(scene.shown(with: .calm).movers(.frame, showsCity: true, strikes: false, width: Self.width, height: 192).map(\.kind)
            .allSatisfy { ["clouds", "falling", "gusts", "fog", "hail"].contains($0) })
    }

    @Test func treesAndSmokeLeanWithTheWindFromTheirOwnPlaces() throws {
        for left in [false, true] {
            let made = try Self.sprites(.winterBare, left: left)
            for tree in made.trees {
                // Its top, one height up.
                let top = CGPoint(x: 0, y: -1).applying(tree.transform)
                #expect(left ? top.x < -0.1 : top.x > 0.1)
                #expect(CGPoint.zero.applying(tree.transform) == .zero)
            }
            #expect(made.trees.map(\.position) == (try Self.sprites(.summerCalm).trees.map(\.position)))
            for puff in made.smoke {
                let chimney = try #require(SeasonWays.chimneys.min { abs($0.x - puff.position.x) < abs($1.x - puff.position.x) })
                if puff.phase > 0.3 { #expect(left ? puff.position.x < chimney.x : puff.position.x > chimney.x) }
                #expect(puff.position.y < chimney.y && puff.position.y > 85)
            }
        }
    }

    /// In both drawings (#174).
    @Test func treesAndChimneysStandClearOfTheWaterfront() {
        for (bank, waterfront) in [(SeasonWays.Bank.frame, HeaderArt.waterfront), (PaperHomeArt.bank, PaperHomeArt.waterfront)] {
            for tree in bank.trees { #expect(!waterfront.contains(tree.x - 6) && !waterfront.contains(tree.x + 6), "\(tree.x)") }
            for chimney in bank.chimneys { #expect(!waterfront.contains(chimney.x), "\(chimney.x)") }
        }
        #expect(HeaderArt.waterfront.contains(HeaderArt.towerX) && PaperHomeArt.waterfront.contains(PaperHomeArt.towerX))
        #expect(PaperHomeArt.towerHeight < PaperHomeArt.citySize.height)
    }

    /// Nor does a storm lay the smoke over it, from either side.
    @Test(arguments: [false, true])
    func smokeStaysClearOfTheWaterfront(left: Bool) throws {
        let land = Landscape(season: .winter, wind: 20, smoke: 1)
        let tile = try #require(Self.tiles([Self.scene(.winterBare).puffPart].compactMap { $0 }).first)
        for (bank, waterfront) in [(SeasonWays.Bank.frame, HeaderArt.waterfront), (PaperHomeArt.bank, PaperHomeArt.waterfront)] {
            let puffs = SeasonWays.smoke(land, bank: bank, left: left, onDark: false, width: 1780, unit: 1, tile: tile)
            #expect(puffs.count == bank.chimneys.count * SeasonWays.puffs)
            for puff in puffs {
                func values(_ key: String) -> [Any] { puff.motions.first { $0.keyPath == key }?.values ?? [] }
                let way = values("position").compactMap { ($0 as? NSValue)?.cgPointValue.x }
                let (sizes, shades) = (values("transform.scale").compactMap { $0 as? Double }, values("opacity").compactMap { $0 as? Double })
                #expect(way.count > 5 && sizes.count == way.count && shades.count == way.count)
                // A puff is soft: half its picture is to be seen, till it fades.
                for ((x, size), shade) in zip(zip(way, sizes), shades) where shade > 0.1 {
                    #expect(!waterfront.overlaps((x - 4 * size)...(x + 4 * size)), "\(x)")
                }
            }
        }
    }

    /// The tower is higher than the clock's foot: it stands beside the widest
    /// time, and under a 12-hour one, which is wider and lower (#174).
    @Test(arguments: [Theme.frame, .dial])
    func theTowerStandsBetweenTheClockAndTheWeather(theme: Theme) {
        let look = PageLook(theme)
        func size(_ view: some View) -> CGSize {
            UIHostingController(rootView: view.environment(\.pageLook, look)).sizeThatFits(in: CGSize(width: 900, height: 900))
        }
        let short = size(FrameClock(time: "00:00", size: 74).fixedSize())
        let long = size(FrameClock(time: "12:00 PM", size: 56).fixedSize())
        for height in [192.0, 208, 246] {
            let unit = height / HeaderArt.designHeight
            // The last figure's own margin is two points and more.
            #expect((HeaderArt.towerX - HeaderArt.towerHalf) * unit >= GlanceContent.margin + short.width - 2.5)
            for time in ["11:11", "00:00", "9:41 PM", "12:00 PM"] {
                let weather = GlanceContent.margin + size(GlanceContent.clock(time, height: height, look: look)).width + GlanceContent.spacing
                #expect(weather >= (HeaderArt.towerX + HeaderArt.towerHalf) * unit, "\(time) \(height)")
            }
            // Its figures stand on Oswald's baseline, under four fifths of the line.
            #expect(8 + long.height * 0.81 <= (HeaderArt.waterline - 2 - HeaderArt.towerHeight) * unit, "\(height)")
        }
    }

    /// Faint behind Home's words; and nothing rises or falls like snow.
    @Test func leavesGoAcrossAndAreFaintBehindTheWords() throws {
        for flyer in try Self.sprites(.autumn, speed: 15).flyers {
            let way = try #require(flyer.motions.first { $0.keyPath == "position" }?.values as? [NSValue]).map(\.cgPointValue)
            let shade = try #require(flyer.motions.first { $0.keyPath == "opacity" }?.values as? [NSNumber]).map(\.doubleValue)
            #expect(way.first!.x < 0 && way.last!.x > Self.width && zip(way, way.dropFirst()).allSatisfy { $0.x < $1.x })
            for (place, opacity) in zip(way, shade) where place.y < 122 { #expect(opacity <= 0.5) }
            #expect(way.allSatisfy { $0.y > -2 && $0.y < 156 })
        }
    }

    @Test func theSpritesMoveOnlyWhileTheyMay() throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.isHidden = false
        defer { window.isHidden = true }
        let view = SpritesView(frame: CGRect(x: 0, y: 0, width: Self.width, height: 192))
        let trees = try Self.sprites(.autumn).trees
        view.show("one", rate: 15) { trees }
        window.addSubview(view)
        #expect(view.moving == 0)
        view.moves = true
        #expect(view.moving == trees.count)
        // The same look isn't made again.
        view.show("one", rate: 15) { Issue.record("made again"); return [] }
        view.moves = false
        #expect(view.moving == 0)
        view.moves = true
        #expect(view.moving == trees.count)
        view.show("none", rate: 15) { [] }
        #expect(view.sprites.isEmpty && view.moving == 0)
    }

    @Test func stillStopsEverythingAndCalmOnlyTheFlashes() {
        #expect(!HeaderScenery.moves(.live, reduceMotion: false, savesPower: false, effects: .still))
        #expect(HeaderScenery.moves(.live, reduceMotion: false, savesPower: false, effects: .calm))
        #expect(HeaderScenery.moves(.live, reduceMotion: false, savesPower: false, effects: .all))
    }

    // MARK: Seen

    private static func header(_ scene: HeaderScene, effects: WeatherEffects = .all, theme: Theme = .frame, city: Bool = true, height: CGFloat = 192) -> some View {
        HeaderScenery(scene: scene, height: height, showsCity: city, moonInset: 260, theme: theme)
            .environment(\.headerMotion, .snapshot).weatherEffects(effects)
            .frame(width: width, height: height)
    }

    /// The clock and the small print stay readable over all of it.
    @Test(arguments: Look.allCases, [HeaderScene.Light.dawn, .day, .dusk, .night])
    func theTextStandsOut(look: Look, light: HeaderScene.Light) throws {
        let scene = Self.scene(look, light, speed: 15)
        let picture = try #require(ImageRenderer(content: Self.header(scene)).cgImage)
        for area in [CGRect(x: 18, y: 14, width: 170, height: 86), CGRect(x: 230, y: 10, width: 510, height: 114)] {
            let shades = try HeaderSceneryTests.luminances(picture, in: area)
            #expect(HeaderSceneryTests.worst(scene.ink.text, over: shades) >= 4.5)
        }
    }

    @Test func calmIsTheSceneWithoutItsLife() throws {
        func bytes(_ scene: HeaderScene, _ effects: WeatherEffects) throws -> [Double] {
            try HeaderSceneryTests.luminances(
                #require(ImageRenderer(content: Self.header(scene, effects: effects)).cgImage), in: CGRect(x: 0, y: 0, width: Self.width, height: 192)
            )
        }
        let scene = Self.scene(.winterSnow)
        var bare = scene
        bare.landscape = nil
        #expect(try bytes(scene, .calm) == bytes(bare, .all))
        #expect(try bytes(scene, .still) == bytes(scene, .all))
        #expect(try bytes(scene, .all) != bytes(bare, .all))
    }

    private static func write(_ view: some View, _ name: String) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).png")
        try #require(renderer.uiImage?.pngData()).write(to: url)
        print("SHEET \(url.path)")
    }

    /// Looked at: every season on Frame's Home by each light.
    @Test(arguments: [HeaderScene.Light.day, .dusk, .night])
    func aSheetOfTheYear(light: HeaderScene.Light) throws {
        try Self.write(VStack(spacing: 4) {
            ForEach(Look.allCases, id: \.self) { look in
                Self.header(Self.scene(look, light, west: look == .autumnRain)).overlay(alignment: .topLeading) {
                    Text(verbatim: "14:35  7°  Облачно, \(look.rawValue)").font(.system(size: 34, weight: .bold))
                        .foregroundColor(Self.scene(look, light).ink.text).padding(24)
                }
            }
        }, "year-\(light.rawValue)")
    }

    /// Looked at: what flies on Paper's and Dial's weather screens.
    @Test(arguments: Theme.allCases)
    func aSheetOfWhatFlies(theme: Theme) throws {
        try Self.write(VStack(spacing: 4) {
            ForEach([Look.summer, .autumn, .winterSnow], id: \.self) { look in
                Self.header(Self.scene(look, theme == .dial ? .night : .day), theme: theme, city: false, height: 246)
            }
        }, "flies-\(theme.rawValue)")
    }

    /// The layers Core Animation moves, a moment into their ways, where the
    /// drawn picture has them.
    @Test func aSheetOfTheMovingScene() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let looks: [Look] = [.summer, .autumn, .winterSnow]
        window.rootViewController = UIHostingController(rootView: VStack(spacing: 4) {
            ForEach(looks, id: \.self) { look in
                HeaderScenery(scene: Self.scene(look, west: look == .autumn), height: 192, moonInset: 260)
                    .frame(width: Self.width, height: 192)
            }
        })
        window.isHidden = false
        defer { window.isHidden = true }
        func views(_ view: UIView) -> [SpritesView] { (view as? SpritesView).map { [$0] } ?? view.subviews.flatMap(views) }
        var found: [SpritesView] = []
        for _ in 0..<60 where found.count < 7 {
            try await Task.sleep(nanoseconds: 100_000_000)
            found = views(window)
        }
        // Trees everywhere, smoke in the cold, leaves and petals.
        #expect(found.count == 7 && found.allSatisfy { $0.moving == $0.sprites.count && $0.moving > 0 })
        func places() -> [CGPoint] {
            found.flatMap { ($0.layer.sublayers?.first?.sublayers ?? []).compactMap { $0.presentation()?.position } }
        }
        let before = places()
        try await Task.sleep(nanoseconds: 1_200_000_000)
        #expect(before != places())
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: false) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("live.png")
        try #require(image.pngData()).write(to: url)
        print("SHEET \(url.path)")
    }

    // MARK: Cost

    /// The pictures of the heaviest scenes at 2×, for the PR; a ceiling, so
    /// that nobody adds megabytes unseen.
    @Test func thePicturesFitTheWallIPad() {
        // Each picture is drawn once: many scenes share them.
        var drawn: [HeaderArt.Part: Int] = [:]
        func bytes(_ part: HeaderArt.Part) -> Int {
            if let known = drawn[part] { return known }
            let size = HeaderArt.draw(part, height: 192, scale: 2).map { $0.image.bytesPerRow * $0.image.height } ?? 0
            drawn[part] = size
            return size
        }
        func megabytes(_ parts: [HeaderArt.Part]) -> Double {
            Double(Set(parts).reduce(0) { $0 + bytes($1) }) / 1_048_576
        }
        var heaviest: [WeatherEffects: (Double, String)] = [:]
        for look in Look.allCases {
            for condition in WeatherCondition.allCases {
                for light in [HeaderScene.Light.day, .night] {
                    var scene = HeaderSceneryTests.scene(light, condition, wind: 15)
                    scene.landscape = Self.scene(look, light, speed: 15).landscape
                    for effects in WeatherEffects.allCases {
                        let size = megabytes(scene.shown(with: effects).parts)
                        if size > heaviest[effects]?.0 ?? 0 { heaviest[effects] = (size, "\(look) \(condition) \(light)") }
                    }
                }
            }
        }
        for (effects, (size, name)) in heaviest { print("COST \(effects.rawValue): \(size) MB, \(name)") }
        let (all, calm) = (heaviest[.all]!.0, heaviest[.calm]!.0)
        #expect(all - calm < 1 && all < 16)
    }
}
