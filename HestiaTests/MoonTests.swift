import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// The Moon on Frame (#117): the forecast's night hours. The times are US Naval
/// Observatory phases of December 2026.
@MainActor
@Suite(.serialized)
struct MoonTests {
    private static func utc(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text + ":00Z")!
    }

    private static var zone: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// The pixels of a symbol by kind: the Moon's silver and the sun's gold.
    private static func colours(
        _ condition: WeatherCondition, daylight: Bool?, on date: Date
    ) throws -> (silverLeft: Int, silverRight: Int, gold: Int) {
        let renderer = ImageRenderer(content: ForecastSymbol(condition: condition, isDaylight: daylight, date: date, size: 40)
            .frame(width: 80, height: 80))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(CGContext(
            data: &data, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        var counts = (silverLeft: 0, silverRight: 0, gold: 0)
        for index in 0..<(image.width * image.height) {
            let (red, green, blue) = (Int(data[index * 4]), Int(data[index * 4 + 1]), Int(data[index * 4 + 2]))
            if abs(red - 214) < 8, abs(green - 222) < 8, abs(blue - 234) < 8 {
                if index % image.width < image.width / 2 { counts.silverLeft += 1 } else { counts.silverRight += 1 }
            }
            if red > 200, green > 120, green < 180, blue < 60 { counts.gold += 1 }
        }
        return counts
    }

    /// Each night hour has the phase of its own date: nothing lit at the new
    /// moon, the right side while it grows, the left while it shrinks.
    @Test func aNightHourHasTheMoonOfItsDate() throws {
        let new = try Self.colours(.clear, daylight: false, on: Self.utc("2026-12-09T00:52"))
        #expect(new.silverLeft + new.silverRight < 10 && new.gold == 0)
        let waxing = try Self.colours(.clear, daylight: false, on: Self.utc("2026-12-17T05:42"))
        #expect(waxing.silverRight > 250 && waxing.silverLeft < 40)
        let waning = try Self.colours(.clear, daylight: false, on: Self.utc("2026-12-30T18:59"))
        #expect(waning.silverLeft > 250 && waning.silverRight < 40)
        let full = try Self.colours(.clear, daylight: false, on: Self.utc("2026-12-24T01:28"))
        #expect(full.silverLeft > 250 && full.silverRight > 250)
    }

    @Test(arguments: [WeatherCondition.partlyCloudy, .cloudy, .rain, .snow])
    func cloudsAndRainLieOverTheNightsMoon(condition: WeatherCondition) throws {
        let full = Self.utc("2026-12-24T01:28")
        let covered = try Self.colours(condition, daylight: false, on: full)
        let clear = try Self.colours(.clear, daylight: false, on: full)
        let lit = covered.silverLeft + covered.silverRight
        #expect(lit > 50 && lit < clear.silverLeft + clear.silverRight)
        #expect(covered.gold == 0)
    }

    @Test(arguments: [true, nil] as [Bool?])
    func aDayHourKeepsItsGoldSunAndNoMoon(daylight: Bool?) throws {
        let day = try Self.colours(.clear, daylight: daylight, on: Self.utc("2026-12-24T01:28"))
        #expect(day.gold > 200 && day.silverLeft + day.silverRight == 0)
    }

    /// The Moon is in the forecast's night hours only: the header has no
    /// control of its own for it, with or without weather.
    @Test(arguments: [true, false])
    func theHeaderHasNoMoon(hasWeather: Bool) async throws {
        let now = Self.utc("2026-12-12T12:00")
        let report = SampleWeather.report(now: now, calendar: Self.zone)
        let home = GlanceContent(
            now: now, access: .granted, days: [], calendar: Self.zone, weather: hasWeather ? report : nil
        )
        let tree = try AccessibilityTree()
        defer { tree.close() }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1024, height: 768)
        window.rootViewController = UIHostingController(rootView: home.frame(width: 1024, height: 768).ignoresSafeArea())
        window.isHidden = false
        defer { window.isHidden = true }
        try await Task.sleep(nanoseconds: 500_000_000)
        let elements = AccessibilityTree.elements(in: window)
        #expect(!elements.isEmpty)
        // Nothing opens the weather here, so the header has no button at all.
        let header = HomeLayout.headerHeight(screen: 768) - HomeDateRow.height / 2
        let buttons = elements.filter {
            $0.accessibilityTraits.contains(.button) && $0.accessibilityFrame.midY < header
        }
        #expect(buttons.isEmpty, "\(buttons.compactMap(\.accessibilityLabel))")
    }
}
