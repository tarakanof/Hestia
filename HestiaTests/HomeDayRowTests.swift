import HestiaKit
import SwiftUI
import Testing
@testable import Hestia

@MainActor
struct HomeDayRowTests {
    /// The lit row at its tallest beside the cards: the time left must not cut
    /// what is on. Titles that differ in their last letter look the same when
    /// they are cut.
    @Test(arguments: Theme.allCases, [true, false])
    func theTimeLeftLeavesTheNameWhole(theme: Theme, isLesson: Bool) throws {
        #expect(try Self.picture("Лепка из глины", theme, isLesson: isLesson)
            != Self.picture("Лепка из глинь", theme, isLesson: isLesson))
    }

    private static func picture(_ title: String, _ theme: Theme, isLesson: Bool) throws -> [UInt8] {
        let family = FamilySample.school()
        // A Friday: Mila has lessons.
        let day = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 11, hour: 12)))
        var event = CalendarEvent(
            id: "row", title: title, start: day, end: day.addingTimeInterval(2700), isAllDay: false,
            calendarID: "home", color: EventColor(red: 0.2, green: 0.5, blue: 0.8), location: "Дом культуры"
        )
        if isLesson { event.school = try #require(family.lessons(on: day, calendar: .current).first?.school) }
        let look = PageLook(theme)
        let renderer = ImageRenderer(content: HomeDayRow(
            event: event, time: .now, family: family,
            lead: "Сейчас, осталось 29 мин", shortLead: "Осталось 29 мин",
            namesStudent: true, height: HomeDayRow.height * 1.5
        )
        .frame(width: isLesson ? 556 : 500)
        .background(look.page)
        .environment(\.pageLook, look)
        .environment(\.locale, Locale(identifier: "ru")))
        renderer.scale = Pictures.scale
        let image = try #require(renderer.uiImage)
        try Pictures.save(image, "\(theme.rawValue)-row-\(isLesson ? "lesson" : "plan")-\(title.suffix(3))", in: .system)
        return try rgba(#require(image.cgImage))
    }
}
