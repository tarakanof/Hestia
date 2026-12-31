import Accelerate
import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// The illustrated header (#115): readable in every light and weather, and
/// still whenever nobody can see it move.
@MainActor
@Suite(.serialized)
struct HeaderSceneryTests {
    private static let size = CGSize(width: 1024, height: 192)

    /// A day whose sun times put `now` in the given light.
    static func day(_ light: HeaderScene.Light, _ condition: WeatherCondition, at now: Date) -> DayForecast {
        let hour = 3600.0
        let (rise, set): (Double, Double) = switch light {
        case .dawn: (0, 9)
        case .day, .unknown: (-4, 5)
        case .dusk: (-9, 0)
        case .night: (-12, -4)
        }
        return DayForecast(
            date: now, high: 8, low: 1, condition: condition,
            sunrise: light == .unknown ? nil : now.addingTimeInterval(rise * hour),
            sunset: light == .unknown ? nil : now.addingTimeInterval(set * hour)
        )
    }

    /// Noon in the given light, by a report whose sun times say so.
    static func scene(_ light: HeaderScene.Light, _ condition: WeatherCondition, wind: Double? = nil) -> HeaderScene {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        return HeaderScene(WeatherReport(
            now: WeatherNow(temperature: 5, condition: condition, wind: WeatherWind(speed: wind, gust: nil)),
            hours: [], days: [day(light, condition, at: now)], provider: .sample, fetchedAt: now
        ), now: now)
    }

    // MARK: Readable

    nonisolated static let looks: [(HeaderScene.Light, WeatherCondition)] = HeaderScene.Light.allCases.flatMap { light in
        WeatherCondition.allCases.map { (light, $0) }
    }

    /// The clock and the weather's small print keep 4.5:1 over whatever is
    /// drawn behind them, the coloured temperature 3:1 (WCAG AA).
    @Test(.tags(.good), arguments: looks)
    func theTextStandsOutFromTheScene(light: HeaderScene.Light, condition: WeatherCondition) throws {
        let scene = Self.scene(light, condition)
        #expect(scene.light == light)
        let renderer = ImageRenderer(content: HeaderScenery(scene: scene, height: Self.size.height)
            .environment(\.headerMotion, .snapshot).frame(width: Self.size.width, height: Self.size.height))
        let picture = try #require(renderer.cgImage)
        for area in [CGRect(x: 18, y: 14, width: 170, height: 86), CGRect(x: 230, y: 10, width: 510, height: 114)] {
            let shades = try Self.luminances(picture, in: area)
            func worst(_ color: Color) -> Double { Self.worst(color, over: shades) }
            #expect(worst(scene.ink.text) >= 4.5, "\(area)")
            #expect(worst(scene.ink.warm) >= 3 && worst(scene.ink.cold) >= 3, "\(area)")
        }
    }

    /// The date in dark ink lies over the header's last points, day and night.
    @Test(arguments: HeaderScene.Light.allCases)
    func thePictureFadesIntoThePaper(light: HeaderScene.Light) throws {
        let renderer = ImageRenderer(content: HeaderScenery(scene: Self.scene(light, .clear), height: Self.size.height)
            .environment(\.headerMotion, .snapshot).frame(width: Self.size.width, height: Self.size.height))
        let shades = try Self.luminances(#require(renderer.cgImage), in: CGRect(x: 0, y: 181, width: 1024, height: 11))
        let paper = Self.luminance(Frame.paper)
        #expect(shades.allSatisfy { abs($0 - paper) < 0.02 })
    }

    // MARK: Moving

    private static func stream(moves: Bool) throws -> (view: TileStreamView, window: UIWindow, tile: HeaderArt.Tile) {
        let tile = try #require(HeaderArt.draw(.fall(.rain, onDark: false, isWindy: false), height: 192, scale: 1))
        let window = try testWindow()
        window.isHidden = false
        let view = TileStreamView(frame: CGRect(origin: .zero, size: size))
        view.show(tile, step: (1, 4), speed: 400, rate: 30)
        view.moves = moves
        window.addSubview(view)
        view.layoutIfNeeded()
        return (view, window, tile)
    }

    @Test func theTilesGlideOnlyWhileTheyMay() throws {
        let (view, window, tile) = try Self.stream(moves: true)
        defer { window.isHidden = true }
        #expect(view.isGliding)
        view.moves = false
        #expect(!view.isGliding)
        view.moves = true
        #expect(view.isGliding)
        // A new wind changes the pace, not the picture.
        let round = view.round
        view.show(tile, step: (1, 4), speed: 200, rate: 30)
        #expect(view.isGliding && abs(view.round - round * 2) < 0.001)
        // Off the screen nothing is left running.
        view.removeFromSuperview()
        #expect(!view.isGliding)
    }

    /// A new wind while something covers Home: the clouds go on from where
    /// they stood.
    @Test func aNewPaceWhileStillKeepsThePlace() async throws {
        let (view, window, tile) = try Self.stream(moves: true)
        defer { window.isHidden = true }
        try await Task.sleep(nanoseconds: 400_000_000)
        view.moves = false
        try await Task.sleep(nanoseconds: 100_000_000)
        let stoodAt = view.phase
        #expect(stoodAt > 0.05)
        view.show(tile, step: (1, 4), speed: 20, rate: 30)
        #expect(!view.isGliding)
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(abs(view.phase - stoodAt) < 0.01)
        view.moves = true
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(view.isGliding && abs(view.phase - stoodAt) < 0.05)
    }

    /// Clouds and gusts blow across the sky once, never again over the river;
    /// rain covers the whole header from the first moment to the last.
    @Test func onlyWhatFallsRepeatsDownwards() throws {
        let (view, window, rain) = try Self.stream(moves: false)
        defer { window.isHidden = true }
        #expect(view.reach >= rain.size.height)
        let gusts = try #require(HeaderArt.draw(.gusts(onDark: true), height: Self.size.height, scale: 1))
        view.show(gusts, step: (1, 0), speed: 90, rate: 24)
        view.layoutIfNeeded()
        #expect(view.reach == gusts.size.height)
        #expect(view.reach < HeaderArt.waterline)
    }

    @Test func reduceMotionAndLowPowerFreezeTheSky() {
        #expect(HeaderScenery.moves(.live, reduceMotion: false, savesPower: false))
        #expect(!HeaderScenery.moves(.live, reduceMotion: true, savesPower: false))
        #expect(!HeaderScenery.moves(.live, reduceMotion: false, savesPower: true))
        #expect(!HeaderScenery.moves(.paused, reduceMotion: false, savesPower: false))
    }

    @Test func theSkyMovesWhileHomeOrTheScreensaverIsVisible() {
        func motion(
            _ state: DisplayState, _ screen: PanelScreen = .today, member: Bool = false, settings: Bool = false, front: Bool = true
        ) -> HeaderMotion {
            Motion.header(state, screen: screen, memberOpen: member, settingsOpen: settings, inFront: front)
        }
        #expect(motion(.glance) == .live)
        #expect(motion(.active) == .live)
        #expect(motion(.ambient) == .live)
        #expect(motion(.ambient, settings: true) == .paused)
        #expect(motion(.ambient, front: false) == .paused)
        #expect(motion(.night) == .paused)
        for screen in [PanelScreen.weather, .calendar, .dashboard] { #expect(motion(.active, screen) == .paused) }
        #expect(motion(.active, member: true) == .paused)
        #expect(motion(.active, settings: true) == .paused)
        #expect(motion(.glance, front: false) == .paused)
    }

    @Test(.tags(.good), arguments: Theme.allCases)
    func screensaverWeatherStartsAndStops(theme: Theme) async throws {
        let window = try testWindow()
        defer { window.isHidden = true }
        let now = Date.now
        var report = SampleWeather.report(now: now)
        report.now.condition = .rain
        func screen(_ motion: HeaderMotion, _ effects: WeatherEffects) -> some View {
            AmbientScreen(theme: theme, now: now, events: [], calendar: .current, report: report, age: .fresh)
                .environment(\.headerMotion, motion)
                .weatherEffects(effects)
        }
        let host = UIHostingController(rootView: screen(.live, .all))
        window.rootViewController = host
        window.isHidden = false

        func moving(_ view: UIView) -> Bool {
            if let stream = view as? TileStreamView { return stream.isGliding }
            return view.subviews.contains(where: moving)
        }
        func reaches(_ expected: Bool) async throws -> Bool {
            for _ in 0..<50 where moving(window) != expected { try await Task.sleep(nanoseconds: 100_000_000) }
            return moving(window) == expected
        }
        try #require(await reaches(true))
        host.rootView = screen(.paused, .all)
        #expect(try await reaches(false))
        host.rootView = screen(.live, .calm)
        #expect(try await reaches(true))
        host.rootView = screen(.live, .still)
        #expect(try await reaches(false))
    }

    /// The new theme draws the same weather, so nothing but its own pictures
    /// tells the header to show them.
    @Test(.tags(.good), arguments: [(Theme.frame, Theme.paper), (.paper, .frame)])
    func aNewThemeShowsItsPicturesAtOnce(old: Theme, new: Theme) async throws {
        let store = HeaderArtStore()
        let scene = Self.scene(.day, .partlyCloudy, wind: 3)
        func header(_ theme: Theme) -> HeaderScenery {
            HeaderScenery(scene: scene, height: Self.size.height, theme: theme, store: store)
        }
        let window = try testWindow(size: Self.size)
        defer { window.isHidden = true }
        let host = UIHostingController(rootView: header(old))
        window.rootViewController = host
        window.isHidden = false

        /// The pictures the moving layers show, by identity.
        func shown(_ view: UIView) -> Set<ObjectIdentifier> {
            let own = view is TileStreamView ? pictures(view.layer) : []
            return view.subviews.reduce(into: own) { $0.formUnion(shown($1)) }
        }
        func pictures(_ layer: CALayer) -> Set<ObjectIdentifier> {
            let own = layer.contents.map { [ObjectIdentifier($0 as AnyObject)] } ?? []
            return (layer.sublayers ?? []).reduce(into: Set(own)) { $0.formUnion(pictures($1)) }
        }
        try #require(await comesTrue { !shown(window).isEmpty })
        let before = shown(window)
        host.rootView = header(new)
        // Not the old theme's, which are still fading out.
        #expect(try await comesTrue(within: 5) { !shown(window).subtracting(before).isEmpty })
    }

    // MARK: Drawing

    /// A minute later, with the sun further and the wind up, nothing is drawn
    /// again; a new light draws its own pictures and lets the old ones go.
    @Test func eachLookIsDrawnOnce() async {
        let store = HeaderArtStore()
        func prepare(_ scene: HeaderScene) async { _ = await store.prepare(scene.parts, height: 192, scale: 1) }
        let day = Self.scene(.day, .partlyCloudy, wind: 3)
        await prepare(day)
        let first = store.drawn
        #expect(first == day.parts.count)
        await prepare(Self.scene(.day, .partlyCloudy, wind: 6))
        #expect(store.drawn == first)

        let dusk = Self.scene(.dusk, .rain), night = Self.scene(.night, .rain)
        await prepare(dusk)
        // Two scenes may share a picture, as day and dusk do their smoke (#151).
        #expect(store.count == Set(day.parts + dusk.parts).count)
        #expect(store.drawn == store.count)
        await prepare(night)
        #expect(store.count == Set(dusk.parts + night.parts).count)
    }

    // MARK: Colours

    private static func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }

    /// `linear` of every byte: a `pow` for each pixel took minutes on CI.
    private static let linearBytes = (0...255).map { linear(Double($0) / 255) }

    private static func luminance(_ red: Double, _ green: Double, _ blue: Double) -> Double {
        0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    static func luminance(_ color: Color) -> Double {
        var (red, green, blue): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: nil)
        return luminance(red, green, blue)
    }

    /// The lowest contrast of `color` over `shades`.
    static func worst(_ color: Color, over shades: [Double]) -> Double {
        let text = luminance(color)
        var ratios = shades.map { (max($0, text) + 0.05) / (min($0, text) + 0.05) }
        // Quick in a debug build too, which `sorted()` isn't.
        vDSP_vsortD(&ratios, vDSP_Length(ratios.count), 1)
        // A star or the edge of a flake here and there does no harm.
        return ratios[ratios.count / 50]
    }

    static func luminances(_ picture: CGImage, in area: CGRect) throws -> [Double] {
        let (width, height) = (Int(area.width), Int(area.height))
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            let cut = try #require(picture.cropping(to: area))
            context.draw(cut, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        let linear = linearBytes
        // In steps: CI's Swift can't type-check it as one expression.
        return stride(from: 0, to: bytes.count, by: 4).map { (pixel: Int) -> Double in
            let red: Double = linear[Int(bytes[pixel])]
            let green: Double = linear[Int(bytes[pixel + 1])]
            let blue: Double = linear[Int(bytes[pixel + 2])]
            return 0.2126 * red + 0.7152 * green + 0.0722 * blue
        }
    }
}
