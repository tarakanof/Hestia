import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// The Moon on Frame (#117): the header's button, the forecast's night hours
/// and the phases window. The times are US Naval Observatory phases of
/// December 2026.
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

    /// The window as it is read out: the phase now, the next four in order
    /// with their local dates, and a way to close it.
    @Test(arguments: ["UTC", "America/Sao_Paulo"])
    func theWindowListsTheNextFourPhases(zone: String) async throws {
        var calendar = Self.zone
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        let now = Self.utc("2026-12-12T12:00")
        let spoken = try await Self.spoken(MoonWindowContent(now: now, calendar: calendar, close: {}))
        let next = MoonPhase.principals(4, after: now)
        #expect(next.map(\.kind) == [.firstQuarter, .full, .lastQuarter, .new])
        for phase in next {
            #expect(spoken.contains {
                $0.contains(MoonText.name(phase.kind)) && $0.contains(MoonText.day(phase.date, calendar: calendar))
            }, "\(phase.kind): \(spoken)")
        }
        #expect(spoken.contains { $0.contains(MoonText.name(.waxingCrescent)) })
        #expect(spoken.contains(String(localized: "Close", bundle: .app, locale: .app)))
    }

    /// The full moon of 24 December 01:28 UT is on the 23rd two hours west.
    @Test func theDateIsTheLocalOne() throws {
        var west = Self.zone
        west.timeZone = try #require(TimeZone(secondsFromGMT: -2 * 3600))
        let full = Self.utc("2026-12-24T01:28")
        #expect(MoonText.day(full, calendar: west) != MoonText.day(full, calendar: Self.zone))
        #expect(MoonText.day(full, calendar: west).contains("23"))
    }

    /// Belgrade's clocks go forward on 28 March 2027, between now and the
    /// first quarter of 13 April 22:59 UT: it falls after midnight by the
    /// summer time, a date later than by the winter one.
    @Test func theDateFollowsTheClocksOfItsOwnDay() async throws {
        var belgrade = Self.zone
        belgrade.timeZone = try #require(TimeZone(identifier: "Europe/Belgrade"))
        let now = Self.utc("2027-03-24T12:00")
        let quarter = try #require(MoonPhase.principals(4, after: now).first { $0.kind == .firstQuarter })
        let expected = MoonText.day(Self.utc("2027-04-14T12:00"), calendar: belgrade)
        #expect(MoonText.day(quarter.date, calendar: belgrade) == expected)
        let spoken = try await Self.spoken(MoonWindowContent(now: now, calendar: belgrade, close: {}))
        #expect(spoken.contains { $0.contains(MoonText.name(quarter.kind)) && $0.contains(expected) }, "\(spoken)")
    }

    /// A day before the full moon almost all of it is lit, and it isn't full.
    @Test func theShareLitNeverContradictsTheName() {
        let before = MoonPhase(at: Self.utc("2026-12-23T12:00"))
        #expect(before.name == .waxingGibbous)
        #expect(!MoonText.lit(before).contains("100"))
    }

    /// Now's phase is on Home under an overcast sky and without any weather.
    @Test(arguments: [true, false])
    func theHeaderSaysThePhaseWhateverTheSky(hasWeather: Bool) async throws {
        let now = Self.utc("2026-12-12T12:00")
        var report = SampleWeather.report(now: now, calendar: Self.zone)
        report.now.condition = .cloudy
        report.now.cloudCover = 1
        let home = GlanceContent(
            now: now, access: .granted, days: [], calendar: Self.zone, weather: hasWeather ? report : nil
        )
        let spoken = try await Self.spoken(home)
        #expect(spoken.contains(MoonText.spoken(MoonPhase(at: now))), "\(spoken)")
    }

    private static func spoken(_ view: some View) async throws -> [String] {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1024, height: 768)
        window.rootViewController = UIHostingController(rootView: view.frame(width: 1024, height: 768).ignoresSafeArea())
        window.isHidden = false
        defer { window.isHidden = true }
        try await Task.sleep(nanoseconds: 500_000_000)
        return AccessibilityTree.elements(in: window).compactMap(\.accessibilityLabel)
    }
}
