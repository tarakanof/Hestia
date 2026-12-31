import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

@MainActor
struct HolidayArtTests {
    @Test(arguments: Theme.allCases)
    func eachPictureIsBundled(theme: Theme) throws {
        for holiday in Holiday.allCases {
            let name = "holiday-\(theme.rawValue)-\(holiday.rawValue)"
            try #require(UIImage(named: name) != nil, "\(name)")
            switch holiday {
            case .tree, .fireworks, .valentine, .birthday, .saintSava, .womensDay, .maslenitsa, .mayDay, .easter, .halloween:
                try #require(UIImage(named: name + "-detail") != nil, "\(name)")
            default: break
            }
        }
    }

    @Test(arguments: Theme.allCases)
    func birthdayOnlyChangesTheSpaceBelowTheClock(theme: Theme) throws {
        let now = try Date("2027-09-16T11:00:00Z", strategy: .iso8601)
        func render(_ birthday: Bool) throws -> CGImage {
            var event = CalendarEvent(
                id: "sample", title: "Mila", start: now.addingTimeInterval(-3600),
                end: now.addingTimeInterval(3600), isAllDay: true, calendarID: "sample",
                color: EventColor(red: 1, green: 0, blue: 0)
            )
            event.isBirthday = birthday
            let next = CalendarEvent(
                id: "later", title: "Piano", start: now.addingTimeInterval(7200),
                end: now.addingTimeInterval(9000), isAllDay: false, calendarID: "sample", color: event.color
            )
            let view = AmbientScreen(
                theme: theme, now: now, events: [event, next], calendar: .current,
                report: SampleWeather.report(now: now), age: .fresh
            ).environment(\.headerMotion, .snapshot).frame(width: 1024, height: 768)
            return try #require(ImageRenderer(content: view).cgImage)
        }
        let plain = try render(false)
        let birthday = try render(true)
        try Pictures.save(UIImage(cgImage: birthday), "holiday-\(theme.rawValue)", in: .system)
        func differences(_ area: CGRect) throws -> Int {
            let before = try HeaderSceneryTests.luminances(plain, in: area)
            let after = try HeaderSceneryTests.luminances(birthday, in: area)
            return zip(before, after).filter { abs($0 - $1) > 0.05 }.count
        }
        #expect(try differences(CGRect(x: 0, y: 0, width: 1024, height: 490)) == 0)
        #expect(try differences(CGRect(x: 400, y: theme == .dial ? 625 : 496, width: 224, height: 140)) > 500)
        // The skyline stays visible in the gap beside the candles.
        let gap = CGRect(x: 472, y: theme == .dial ? 667 : 541, width: 5, height: 5)
        #expect(try differences(gap) == 0)
        // The cake itself has contrasting tiers below those flames.
        let cake = CGRect(x: 476, y: theme == .dial ? 692 : 565, width: 72, height: 32)
        let tones = try HeaderSceneryTests.luminances(birthday, in: cake)
        let edges = zip(tones, tones.dropFirst(72)).filter { abs($0 - $1) > 0.15 }
        #expect(edges.count > 90)
        if theme != .dial {
            #expect(try differences(CGRect(x: 0, y: 640, width: 1024, height: 128)) == 0)
        }
    }

    @Test(arguments: Theme.allCases)
    func countdownShowsArtBesideTheNumber(theme: Theme) throws {
        let now = try Date("2026-12-31T12:00:00Z", strategy: .iso8601)
        let calendar = Calendar.current
        let target = CountdownDay(year: 2027, month: 1, day: 31)
        let language = Pictures.language()
        func render(_ title: String, width: CGFloat = 370, height: CGFloat) throws -> CGImage {
            let card = CountdownCard(
                countdowns: [Countdown(title: title, day: target)], now: now, calendar: calendar, fills: true
            )
            .environment(\.pageLook, PageLook(theme)).environment(\.headerMotion, .snapshot)
            .foregroundColor(PageLook(theme).ink)
            .appLanguage(language).frame(width: width, height: height).background(PageLook(theme).page)
            return try #require(ImageRenderer(content: card).cgImage)
        }
        let picture = try render("New year", width: 390, height: 250)
        let plain = try render("New home", width: 390, height: 250)
        let area = CGRect(x: 188, y: 30, width: 200, height: 130)
        let before = try HeaderSceneryTests.luminances(plain, in: area)
        let after = try HeaderSceneryTests.luminances(picture, in: area)
        #expect(zip(before, after).filter { abs($0 - $1) > 0.05 }.count > 300)
        // At wall size the tree and presents should occupy most of the right half.
        let columns = Set(after.indices.filter { abs(before[$0] - after[$0]) > 0.05 }.map { $0 % Int(area.width) })
        #expect(columns.count >= 145)
        try Pictures.save(UIImage(cgImage: picture), "countdown-\(theme.rawValue)", in: language)
        let compact = try render("Новый год", height: 115)
        try Pictures.save(UIImage(cgImage: compact), "countdown-small-\(theme.rawValue)", in: language)
    }

    @Test func holidayMotionIsCappedAndStopsWhenCovered() async throws {
        let window = try testWindow()
        defer { window.isHidden = true }
        func picture(_ motion: HeaderMotion) -> some View {
            HolidayPicture(holiday: .tree, theme: .paper)
                .frame(width: 160, height: 100)
                .environment(\.headerMotion, motion)
        }
        func loops(_ layer: CALayer) -> [CAAnimation] {
            let own = (layer.animationKeys() ?? []).compactMap { layer.animation(forKey: $0) }
            return own.filter { $0.repeatCount > 100 } + (layer.sublayers ?? []).flatMap { loops($0) }
        }
        let host = UIHostingController(rootView: picture(.live))
        window.rootViewController = host
        window.isHidden = false
        try #require(await comesTrue { !loops(host.view.layer).isEmpty })
        for loop in loops(host.view.layer) {
            #expect((10...30).contains(loop.preferredFrameRateRange.maximum))
        }
        host.rootView = picture(.paused)
        #expect(try await comesTrue { loops(host.view.layer).isEmpty })
        host.rootView = picture(.live)
        #expect(try await comesTrue { !loops(host.view.layer).isEmpty })
    }
}
