import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// Lightning, hail, sleet and fog in the header (#150).
@MainActor
@Suite(.serialized)
struct WeatherStrikesTests {
    private static func scene(_ condition: WeatherCondition, _ light: HeaderScene.Light = .day) -> HeaderScene {
        HeaderSceneryTests.scene(light, condition, wind: 3)
    }

    // MARK: Told apart

    /// Each kind has pictures of its own in every theme.
    @Test(arguments: Theme.allCases)
    func everyKindIsDrawnItsOwnWay(theme: Theme) {
        let kinds: [WeatherCondition] = [.cloudy, .fog, .lightning, .drizzle, .rain, .heavyRain, .thunderstorm, .snow, .sleet, .hail]
        let looks = kinds.map { condition -> [HeaderArt.Part] in
            let scene = Self.scene(condition)
            return theme == .frame ? scene.skyParts : scene.sketchParts(theme)
        }
        #expect(Set(looks.map { Set($0) }).count == kinds.count)
    }

    @Test(arguments: Theme.allCases)
    func everyPictureCanBeDrawn(theme: Theme) {
        for condition in WeatherCondition.allCases {
            for light in HeaderScene.Light.allCases {
                let scene = Self.scene(condition, light)
                for part in theme == .frame ? scene.parts : scene.sketchParts(theme) {
                    #expect(HeaderArt.draw(part, height: 192, scale: 1) != nil, "\(part)")
                }
            }
        }
    }

    // MARK: Lightning

    /// Irregular, no more than once in eight seconds, and each flash one rise
    /// and one fade of at most a fifth.
    @Test func theFlashIsOneSoftFadeNowAndThen() {
        let strikes = Lightning.strikes
        let gaps = zip(strikes, strikes.dropFirst() + [strikes[0] + Lightning.round]).map { $1 - $0 }
        #expect(Lightning.round / Double(strikes.count) >= 8)
        #expect(Set(gaps).count > 2 && gaps.allSatisfy { $0 >= 5 })
        #expect(Lightning.flash <= 0.2)
        let curve = Lightning.curve(strikes, peak: Lightning.flash, hold: 0)
        let times = curve.times.map(\.doubleValue)
        #expect(times.count == curve.values.count && times == times.sorted() && times.first == 0 && times.last == 1)
        #expect(curve.values.max() == Lightning.flash)
        let rises = zip(curve.values, curve.values.dropFirst()).filter { $1 > $0 }.count
        #expect(rises == strikes.count)
    }

    @Test func itStrikesOnlyWhileHomeIsInSightAndMayMove() {
        #expect(Lightning.show(.live, reduceMotion: false, savesPower: false) == .striking)
        #expect(Lightning.show(.live, reduceMotion: true, savesPower: false) == .standing)
        #expect(Lightning.show(.live, reduceMotion: false, savesPower: true) == .standing)
        #expect(Lightning.show(.paused, reduceMotion: false, savesPower: false) == .hidden)
    }

    private static func window() throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.isHidden = false
        return window
    }

    @Test func aStillBoltStandsWithoutAFlash() throws {
        let window = try Self.window()
        defer { window.isHidden = true }
        let view = StrikeView(frame: CGRect(x: 0, y: 0, width: 1024, height: 192))
        window.addSubview(view)
        view.show = .striking
        #expect(view.isStriking)
        view.show = .standing
        #expect(!view.isStriking && view.flash.opacity == 0 && view.bolts[0].opacity == 1)
        #expect(view.flash.animationKeys() == nil && view.bolts.allSatisfy { $0.animationKeys() == nil })
        view.show = .hidden
        #expect(view.flash.opacity == 0 && view.bolts.allSatisfy { $0.opacity == 0 })
        view.show = .striking
        view.removeFromSuperview()
        #expect(!view.isStriking)
    }

    private static func picture(
        _ scene: HeaderScene, _ theme: Theme, size: CGSize, inset: CGFloat, strikes: Bool
    ) throws -> [UInt8] {
        let renderer = ImageRenderer(content: HeaderScenery(scene: scene, height: size.height, moonInset: inset, theme: theme)
            .environment(\.headerMotion, .snapshot).environment(\.headerStrikes, strikes)
            .frame(width: size.width, height: size.height))
        let image = try #require(renderer.cgImage)
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(
                data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return bytes
    }

    /// The bolt shows, only in the Moon's room, between the words and whatever
    /// is by the right edge; and it can be switched off from outside.
    @Test(arguments: Theme.allCases, [(192.0, 300.0), (246.0, 92.0)])
    func theBoltKeepsToItsRoom(theme: Theme, header: (height: Double, inset: Double)) throws {
        let size = CGSize(width: 1024, height: header.height)
        let scene = Self.scene(.thunderstorm, .night)
        let with = try Self.picture(scene, theme, size: size, inset: header.inset, strikes: true)
        let without = try Self.picture(scene, theme, size: size, inset: header.inset, strikes: false)
        let width = Int(size.width)
        let columns = stride(from: 0, to: with.count, by: 4).filter { at in
            (0..<3).contains { abs(Int(with[at + $0]) - Int(without[at + $0])) > 8 }
        }.map { $0 / 4 % width }
        #expect(columns.count > 100)
        let right = size.width - header.inset
        #expect(Double(columns.min() ?? 0) >= right - HeaderScenery.moonRoom(height: size.height) - 2)
        #expect(Double(columns.max() ?? 0) <= right + 2)
    }

    // MARK: Hail

    /// It falls, comes up once and falls again; Dial has no ground.
    @Test func aStoneBouncesOnceOffTheGround() throws {
        let stones = Hailstone.stones(width: 1024, height: 192, ground: 154, isWindy: true, left: false)
        #expect(stones.count > 20)
        for stone in stones {
            let way = (0...200).map { stone.place(at: Double($0) / 200).y }
            let turns = zip(zip(way, way.dropFirst()), way.dropFirst(2))
            #expect(turns.filter { $0.0.0 < $0.0.1 && $0.1 < $0.0.1 }.count == 1, "lands")
            #expect(turns.filter { $0.0.0 > $0.0.1 && $0.1 > $0.0.1 }.count == 1, "peaks")
            #expect(way.max()! <= 160 && stone.bounce > 0)
        }
        #expect(Theme.dial.hailGround == nil && Theme.frame.hailGround != nil && Theme.paper.hailGround != nil)
        for stone in Hailstone.stones(width: 1024, height: 192, ground: nil, isWindy: false, left: true) {
            #expect(stone.bounce == 0 && stone.landing.y > 192 && stone.landing.x < stone.start.x)
        }
    }

    /// Faint wherever words stand, Home's and the lower ones of the weather
    /// screen, and full only under them; with a ground or without.
    @Test(arguments: [true, false], [154.0, 152, nil])
    func faintBehindTheWordsAndFullBelowThem(showsCity: Bool, ground: Double?) {
        let words = Hailstone.words(showsCity: showsCity)
        // Home's words end by 124 of 192 and the Day line's by 140.
        #expect(words >= (showsCity ? 124 : 140))
        var full = 0
        for stone in Hailstone.stones(width: 1024, height: 192, ground: ground.map { CGFloat($0) }, isWindy: false, left: false) {
            for share in (0...200).map({ Double($0) / 200 }) {
                let opacity = stone.opacity(at: share, words: words)
                if stone.place(at: share).y <= words { #expect(opacity <= 0.4) }
                if opacity > 0.8 { full += 1 }
            }
            #expect(stone.opacity(at: 1, words: words) == 0)
        }
        #expect(full > 0)
    }

    @Test func theStonesFallOnlyWhileTheyMay() throws {
        let window = try Self.window()
        defer { window.isHidden = true }
        let tile = try #require(HeaderArt.draw(.hailstone, height: 192, scale: 2))
        let view = HailView(frame: CGRect(x: 0, y: 0, width: 1024, height: 192))
        view.show(tile, ground: 154, words: 124, isWindy: false, left: false)
        window.addSubview(view)
        view.layoutIfNeeded()
        #expect(!view.stones.isEmpty && !view.isFalling)
        view.moves = true
        #expect(view.isFalling)
        view.moves = false
        #expect(!view.isFalling)
        view.moves = true
        #expect(view.isFalling)
    }

    /// What Core Animation shows follows the stone's way all through it.
    @Test func theShownStoneKeepsToItsWay() async throws {
        let window = try Self.window()
        defer { window.isHidden = true }
        let tile = try #require(HeaderArt.draw(.hailstone, height: 192, scale: 2))
        let view = HailView(frame: CGRect(x: 0, y: 0, width: 1024, height: 192))
        view.show(tile, ground: 154, words: 126, isWindy: false, left: false)
        window.addSubview(view)
        view.layoutIfNeeded()
        view.moves = true
        let stone = try #require(view.stones.first)
        let layer = try #require(view.layer.sublayers?.first?.sublayers?.first)
        var shown: [CGFloat] = []
        for _ in 0..<12 {
            try await Task.sleep(nanoseconds: 110_000_000)
            shown.append(try #require(layer.presentation()).position.y)
        }
        // Falling for most of its way, so most samples differ and lie in the air.
        #expect(Set(shown.map { Int($0.rounded()) }).count >= 7, "\(shown)")
        #expect(shown.contains { $0 < stone.landing.y / 2 } && shown.contains { $0 > stone.landing.y / 2 }, "\(shown)")
    }

    // MARK: Looked at

    /// Every condition by day and by night, on Frame's Home and, in Paper and
    /// Dial, on the Day line's sky.
    @Test(arguments: Theme.allCases, [HeaderScene.Light.day, .night])
    func aSheetOfEveryCondition(theme: Theme, light: HeaderScene.Light) throws {
        let height: CGFloat = theme == .frame ? 192 : 246
        let sheet = VStack(spacing: 4) {
            ForEach(WeatherCondition.allCases, id: \.self) { condition in
                HeaderScenery(
                    scene: Self.scene(condition, light), height: height, showsCity: theme == .frame,
                    moonInset: theme == .frame ? 260 : 92, theme: theme
                )
                .overlay(alignment: .topLeading) {
                    Text(verbatim: "\(condition.rawValue) · 14:35  7°")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundColor(theme == .frame ? Self.scene(condition, light).ink.text : WeatherLook(theme).ink)
                        .padding(24)
                }
                .frame(width: 1024, height: height)
            }
        }
        .environment(\.headerMotion, .snapshot)
        let renderer = ImageRenderer(content: sheet)
        let png = try #require(renderer.uiImage?.pngData())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sky-\(theme.rawValue)-\(light.rawValue).png")
        try png.write(to: url)
        print("SHEET \(url.path)")
    }

    /// Columns' open day: the sky on a card, its words on the left (#148).
    @Test(arguments: Theme.allCases, [HeaderScene.Light.day, .night])
    func aSheetOfColumnsSkies(theme: Theme, light: HeaderScene.Light) throws {
        let sheet = VStack(spacing: 4) {
            ForEach([WeatherCondition.fog, .lightning, .thunderstorm, .sleet, .hail], id: \.self) { condition in
                HeaderScenery(
                    scene: Self.scene(condition, light), height: 150, showsCity: false, moonInset: 20, theme: theme,
                    isOnCard: true
                )
                .overlay(alignment: .topLeading) {
                    Text(verbatim: "Сегодня\n\(condition.rawValue), 25 декабря")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundColor(theme == .frame ? Self.scene(condition, light).ink.text : WeatherLook(theme).ink)
                        .padding(18)
                }
                .frame(width: 620, height: 150)
            }
        }
        .environment(\.headerMotion, .snapshot)
        let renderer = ImageRenderer(content: sheet)
        let png = try #require(renderer.uiImage?.pngData())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sky-columns-\(theme.rawValue)-\(light.rawValue).png")
        try png.write(to: url)
        print("SHEET \(url.path)")
    }
}
