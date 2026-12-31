import HestiaKit
import SwiftUI
import Testing
@testable import Hestia

@MainActor
struct HomeDayRowTests {
    /// The lit row at its tallest beside the cards: the time left must not cut
    /// what is on. Titles that differ in their last letter look the same when
    /// they are cut.
    @Test(arguments: Theme.allCases, Row.allCases)
    func theTimeLeftLeavesTheNameWhole(theme: Theme, row: Row) throws {
        #expect(try Self.picture("Лепка из глины", theme, row) != Self.picture("Лепка из глинь", theme, row))
    }

    enum Row: String, CaseIterable {
        case plan, lesson
        /// In the student's own view, which doesn't name them.
        case ownLesson

        /// Room for the name and the short lead, not for all of it.
        var width: CGFloat {
            switch self {
            case .plan: 500
            case .lesson: 556
            case .ownLesson: 440
            }
        }
    }

    private static func picture(_ title: String, _ theme: Theme, _ row: Row) throws -> [UInt8] {
        let family = FamilySample.school()
        // A Friday: Mila has lessons.
        let day = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 11, hour: 12)))
        var event = CalendarEvent(
            id: "row", title: title, start: day, end: day.addingTimeInterval(2700), isAllDay: false,
            calendarID: "home", color: EventColor(red: 0.2, green: 0.5, blue: 0.8), location: "Дом культуры"
        )
        if row != .plan { event.school = try #require(family.lessons(on: day, calendar: .current).first?.school) }
        let look = PageLook(theme)
        let renderer = ImageRenderer(content: HomeDayRow(
            event: event, time: .now, family: family,
            lead: "Сейчас, осталось 29 мин", shortLead: "Осталось 29 мин",
            namesStudent: row == .lesson, height: HomeDayRow.height * 1.5
        )
        .frame(width: row.width)
        .background(look.page)
        .environment(\.pageLook, look)
        .environment(\.locale, Locale(identifier: "ru")))
        renderer.scale = Pictures.scale
        let image = try #require(renderer.uiImage)
        try Pictures.save(image, "\(theme.rawValue)-row-\(row.rawValue)-\(title.suffix(3))", in: .system)
        return try rgba(#require(image.cgImage))
    }
}
