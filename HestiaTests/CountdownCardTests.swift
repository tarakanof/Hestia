import HestiaKit
import SwiftUI
import Testing
@testable import Hestia

@MainActor
struct CountdownCardTests {
    /// On the day itself "СЕГОДНЯ" stands beside the words in a low card and
    /// must leave them room. Both days are a Friday the 11th: a date cut short
    /// ("Пт, 1…") looks the same in either month.
    @Test(arguments: Theme.allCases, [120, 140] as [CGFloat])
    func theDateShowsBesideToday(theme: Theme, height: CGFloat) throws {
        #expect(try Self.picture(month: 9, theme, height: height) != Self.picture(month: 12, theme, height: height))
    }

    @Test(arguments: Theme.allCases, [120, 140] as [CGFloat])
    func theDateShowsBesideHolidayArt(theme: Theme, height: CGFloat) throws {
        let september = try Self.picture(month: 9, theme, height: height, holiday: true)
        #expect(try september != Self.picture(month: 12, theme, height: height, holiday: true))
    }

    private static func picture(month: Int, _ theme: Theme, height: CGFloat, holiday: Bool = false) throws -> [UInt8] {
        let calendar = Calendar.current
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: 11, hour: 12)))
        let renderer = ImageRenderer(content: CountdownCard(
            countdowns: [Countdown(title: holiday ? "Новый год" : "Отпуск", day: CountdownDay(now, calendar: calendar), emoji: holiday ? nil : "🏖")],
            now: now, calendar: calendar, fills: true
        )
        .frame(width: 345, height: height)
        .environment(\.pageLook, PageLook(theme))
        .foregroundColor(PageLook(theme).ink)
        .environment(\.headerMotion, .snapshot)
        .environment(\.locale, Locale(identifier: "ru")))
        renderer.scale = Pictures.scale
        let image = try #require(renderer.uiImage)
        try Pictures.save(image, (holiday ? "holiday-" : "") + "\(theme.rawValue)-countdown-today-\(Int(height))-\(month)", in: .system)
        return try rgba(#require(image.cgImage))
    }
}
