import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// The Moon and the windsock (#149): where they are, what a tap on them says,
/// and that nothing is drawn again while they move.
@MainActor
@Suite(.serialized)
struct SkySignTests {
    private static func moon(across: Double, height: Double, elongation: Double = 90) -> HeaderScene.Moon {
        .init(phase: MoonPhase(elongation: elongation), across: across, height: height, strength: 1)
    }

    private static func scene(_ condition: WeatherCondition, from direction: Double?) -> HeaderScene {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        return HeaderScene(WeatherReport(
            now: WeatherNow(
                temperature: 5, condition: condition, isDaylight: true, wind: WeatherWind(speed: 14, gust: 20, direction: direction)
            ),
            hours: [], days: [], provider: .sample, fetchedAt: now
        ), now: now)
    }

    // MARK: The Moon

    @Test(arguments: [192.0, 246])
    func theMoonKeepsToItsRoom(height: CGFloat) {
        let radius = HeaderArt.moonRadius * height / HeaderArt.designHeight
        let room = (1024 - 288 - HeaderScenery.moonRoom(height: height))...(1024 - 288)
        for across in stride(from: 0.0, through: 1, by: 0.25) {
            for up in stride(from: 0.0, through: 1, by: 0.25) {
                let place = HeaderScenery.moonPlace(Self.moon(across: across, height: up), width: 1024, height: height, inset: 288)
                #expect(place.x - radius >= room.lowerBound - 0.01 && place.x + radius <= room.upperBound + 0.01)
                #expect(place.y - radius > 0 && place.y + radius < height * 0.7)
            }
        }
        // Low on the left, high on the right.
        let (low, high) = (Self.moon(across: 0, height: 0), Self.moon(across: 1, height: 0.5))
        #expect(HeaderScenery.moonPlace(low, width: 1024, height: height, inset: 0).x < HeaderScenery.moonPlace(high, width: 1024, height: height, inset: 0).x)
        #expect(HeaderScenery.moonPlace(low, width: 1024, height: height, inset: 0).y > HeaderScenery.moonPlace(high, width: 1024, height: height, inset: 0).y)
    }

    /// The clouds' strips are far wider than the header; the Moon keeps to the
    /// header's own edge, in every theme's sky.
    @Test(.tags(.good), arguments: Theme.allCases)
    func theMoonIsDrawnInItsPlace(theme: Theme) throws {
        // Paper's clouds are solid, and hide it.
        var scene = Self.scene(theme == .paper ? .clear : .partlyCloudy, from: nil)
        scene.light = .night
        scene.moon = Self.moon(across: 0.5, height: 0.6, elongation: 90)
        let width = 600
        func shades(_ scene: HeaderScene) throws -> [Double] {
            let renderer = ImageRenderer(content: HeaderScenery(scene: scene, height: 192, showsCity: false, moonInset: 100, theme: theme)
                .environment(\.headerMotion, .snapshot).frame(width: CGFloat(width), height: 192))
            return try HeaderSceneryTests.luminances(
                #require(renderer.cgImage), in: CGRect(x: 0, y: 0, width: width, height: 192)
            )
        }
        let place = HeaderScenery.moonPlace(try #require(scene.moon), width: CGFloat(width), height: 192, inset: 100)
        let with = try shades(scene)
        scene.moon = nil
        let without = try shades(scene)
        // The first quarter, lit on the right.
        func mean(_ shades: [Double], _ columns: Range<Int>) -> Double {
            let all = (-8..<8).flatMap { row in columns.map { shades[(Int(place.y) + row) * width + Int(place.x) + $0] } }
            return all.reduce(0, +) / Double(all.count)
        }
        // Ink on a light page tells the sides apart less than light on a dark one.
        #expect(mean(with, 3..<13) > mean(with, -13..<(-3)) * 1.15)
        #expect(abs(mean(with, -13..<13) - mean(without, -13..<13)) > 0.02)
    }

    /// A finger goes on while the Moon's first picture is drawn: it then stands
    /// where the finger is, not where it was.
    @Test func theMoonDoesNotStayBehindTheFinger() async throws {
        let size = CGSize(width: 600, height: 192)
        var night = Self.scene(.clear, from: nil)
        night.light = .night
        var (low, high) = (night, night)
        low.moon = Self.moon(across: 0, height: 0.02, elongation: 180)
        high.moon = Self.moon(across: 1, height: 0.7, elongation: 180)
        let store = HeaderArtStore()
        func view(_ scene: HeaderScene) -> some View {
            HeaderScenery(scene: scene, height: size.height, showsCity: false, moonInset: 100, store: store, settle: 0.4)
                .frame(width: size.width, height: size.height).ignoresSafeArea()
        }
        let windowScene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: windowScene)
        window.frame = CGRect(origin: .zero, size: size)
        let host = UIHostingController(rootView: view(night))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        try await Task.sleep(nanoseconds: 1_000_000_000)
        host.rootView = view(low)
        try await Task.sleep(nanoseconds: 150_000_000)
        host.rootView = view(high)
        try await Task.sleep(nanoseconds: 2_500_000_000)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        func light(_ scene: HeaderScene) throws -> Double {
            let place = HeaderScenery.moonPlace(try #require(scene.moon), width: size.width, height: size.height, inset: 100)
            let area = CGRect(x: place.x.rounded() - 5, y: place.y.rounded() - 5, width: 10, height: 10)
            let shades = try HeaderSceneryTests.luminances(#require(picture.cgImage), in: area)
            return shades.reduce(0, +) / Double(shades.count)
        }
        #expect(try light(high) > 0.4)
        #expect(try light(low) < 0.2)
    }

    /// It goes across the sky with one picture; the phase changes it by the
    /// half day.
    @Test func aNightNeedsOneMoon() {
        var (early, late, tomorrow) = (Self.scene(.clear, from: nil), Self.scene(.clear, from: nil), Self.scene(.clear, from: nil))
        early.moon = Self.moon(across: 0.1, height: 0.1, elongation: 90)
        late.moon = Self.moon(across: 0.7, height: 0.6, elongation: 92)
        tomorrow.moon = Self.moon(across: 0.1, height: 0.1, elongation: 102)
        #expect(early.parts == late.parts && early.parts.contains(.moon(step: 15)))
        #expect(early.parts != tomorrow.parts)
    }

    // MARK: The wind's way

    /// A westerly turns the rain round, and draws nothing else for it.
    @Test func theRainLeansWithTheWind() throws {
        let (right, left) = (Self.scene(.rain, from: 90), Self.scene(.rain, from: 270))
        #expect(right.parts == left.parts)
        func lean(_ scene: HeaderScene) throws -> Int {
            let renderer = ImageRenderer(content: HeaderScenery(scene: scene, height: 192, showsCity: false)
                .environment(\.headerMotion, .snapshot).frame(width: 400, height: 192))
            let width = 400, area = CGRect(x: 0, y: 0, width: 400, height: 130)
            let shades = try HeaderSceneryTests.luminances(#require(renderer.cgImage), in: area)
            /// How often a drop goes on three points lower, `x` further.
            func alike(_ x: Int) -> Double {
                var sum = 0.0
                for row in 0..<126 { for column in 4..<(width - 4) {
                    let here = shades[row * width + column] - shades[row * width + column + 1]
                    let there = shades[(row + 3) * width + column + x] - shades[(row + 3) * width + column + x + 1]
                    sum += here * there
                } }
                return sum
            }
            return alike(2) > alike(-2) ? 1 : -1
        }
        #expect(try lean(right) == 1)
        #expect(try lean(left) == -1)
        // Nobody says: as it always went.
        #expect(try lean(Self.scene(.rain, from: nil)) == 1)
    }

    // MARK: The windsock

    private static let ink = WindsockArt.Ink(stripe: .orange, line: .black, isFine: false)

    /// In every frame of every wind the whole sock is inside its box.
    @Test(.tags(.good), arguments: [(0.0, 0.0), (3, 7), (8, 14), (20, 34)])
    func everyFrameIsWhole(speed: Double, gust: Double) throws {
        let sock = try #require(WeatherWind(speed: speed, gust: gust).flatMap(Windsock.init))
        let image = try #require(WindsockArt.sheet(sock, ink: Self.ink, height: 39, scale: 2)).image
        let (wide, high) = (image.width / WindsockArt.columns, image.height / WindsockArt.rows)
        #expect(wide == 80 && high == 78)
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(
                data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        // A blank picture would have nothing cut off.
        #expect(bytes.contains { $0 != 0 })
        var cut = Set<Int>()
        for y in 0..<image.height {
            for x in 0..<image.width where x % wide == 0 || x % wide == wide - 1 || y % high == 0 || y % high == high - 1 {
                if bytes[(y * image.width + x) * 4 + 3] != 0 { cut.insert(y / high * WindsockArt.columns + x / wide) }
            }
        }
        #expect(cut.isEmpty)
    }

    @Test func itMovesOnlyWhileItMayAndIsDrawnOncePerWind() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.isHidden = false
        defer { window.isHidden = true }
        let view = WindsockLayerView(frame: CGRect(x: 0, y: 0, width: 46, height: 32))
        window.addSubview(view)
        func show(_ speed: Double) throws {
            let sock = try #require(WeatherWind(speed: speed, gust: nil).flatMap(Windsock.init))
            view.show(sock, ink: Self.ink, height: 32, scale: 2)
        }
        func settle(_ done: () -> Bool) async throws {
            for _ in 0..<400 where !done() { try await Task.sleep(nanoseconds: 50_000_000) }
        }
        view.moves = true
        try show(5)
        try await settle { view.isMoving }
        #expect(view.isMoving && view.drawn == 1)
        try show(5.1)
        // A finger passes many winds; the one it stays on is drawn.
        for speed in 6...12 { try show(Double(speed)) }
        try await settle { view.drawn == 2 }
        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(view.drawn == 2 && view.isMoving)
        view.moves = false
        #expect(!view.isMoving)
        view.moves = true
        #expect(view.isMoving)
        view.removeFromSuperview()
        #expect(!view.isMoving)
    }

    // MARK: Words

    @Test(.tags(.good)) func aTapSaysWhatIsKnown() throws {
        let whole = SkySignText.wind(try #require(WeatherWind(speed: 4, gust: 7, direction: 225)))
        try #require(whole.count == 3)
        #expect(whole[0].contains(WeatherText.wind(4, locale: .app)))
        #expect(whole[1].contains(WeatherText.wind(7, locale: .app)))
        #expect(whole[2] == String(localized: "From the south-west", bundle: .app, locale: .app))
        // No word about a way nobody told, nor about a calm's.
        #expect(SkySignText.wind(try #require(WeatherWind(speed: 4, gust: nil))).count == 1)
        #expect(SkySignText.wind(try #require(WeatherWind(speed: 0, gust: nil, direction: 90))).count == 1)
        #expect(SkySignText.moon(MoonPhase(elongation: 90))[1].contains("50%"))
    }
}
