import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// The Frame Calendar header (#44, #53): a long week title must not squeeze
/// the view buttons onto several lines or push them off the page, beside the
/// rail (#49) or on a page narrower still. "ru" changes the
/// button labels only; Russian titles are formatted in the process locale, so
/// they are checked in the snapshots run with `-testLanguage ru`.
@MainActor
struct CalendarHeaderTests {
    /// 1024 pt less the rail and the page's side padding; and narrower still.
    private static let widths: [CGFloat] = [1024 - PanelRail.width - PanelRail.ruleWidth - 64, 800]

    /// Weeks that cross a month, so the title names both.
    nonisolated private static let dates = [
        DateComponents(year: 2026, month: 9, day: 28, hour: 14),
        DateComponents(year: 2026, month: 11, day: 30, hour: 14),
    ]

    @Test(arguments: dates, ["en", "ru"])
    func modeButtonsStayOnOneLineAndLeaveTheTitleRoom(date: DateComponents, language: String) throws {
        let now = try #require(Calendar.current.date(from: date))
        for width in Self.widths {
            let compact = width < CalendarHeader.compactWidth
            let controls = CalendarHeaderControls(shown: CalendarSample.shown(.week, now: now), compact: compact)
                .environment(\.locale, Locale(identifier: language))
            let size = UIHostingController(rootView: controls)
                .sizeThatFits(in: CGSize(width: width, height: 768))
            #expect(size.width + CalendarHeader.titleRoom <= width, "\(size.width) pt of buttons at \(width) pt")
            // One row of 44 pt buttons; wrapped labels would be taller.
            #expect(size.height < 50)
        }
    }
}

/// The Paper and Dial headers (#48): at the width beside the rail, in Russian,
/// the header fits its page and stays one row of buttons tall, with the
/// subtitle under the title when the two don't fit side by side.
@MainActor
struct ThemeCalendarHeaderTests {
    private static let width: CGFloat = 1024 - PanelRail.width - PanelRail.ruleWidth - 72

    private func fit(_ view: some View, language: String) -> CGSize {
        UIHostingController(rootView: view.environment(\.locale, Locale(identifier: language)))
            .sizeThatFits(in: CGSize(width: Self.width, height: 768))
    }

    @Test(arguments: ["en", "ru"], [9, 11])
    func headersFitBesideTheRail(language: String, month: Int) throws {
        let now = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: month, day: month == 9 ? 28 : 30, hour: 14)))
        let shown = CalendarSample.shown(.week, now: now)
        let paper = fit(PaperCalendarHeader(shown: shown), language: language)
        let dial = fit(DialCalendarHeader(shown: shown), language: language)
        for size in [paper, dial] {
            #expect(size.width <= Self.width)
            // A 44 pt button row, or that and the subtitle under the title.
            #expect(size.height < 90)
        }
    }
}

/// The week title is ordered by the locale (#61).
struct CalendarTitleTests {
    private static func title(_ locale: String, from start: DateComponents) throws -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: locale)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let day = try #require(calendar.date(from: start))
        let shown = CalendarShown(
            page: CalendarPage(mode: .week, anchor: day), now: day, events: [],
            access: .granted, calendar: calendar)
        return shown.title
    }

    @Test func oneMonthWeek() throws {
        let start = DateComponents(year: 2026, month: 12, day: 13)
        #expect(try Self.title("en_US", from: start) == "December 13\u{2009}–\u{2009}19")
        #expect(try Self.title("ru_RU", from: start) == "13—19 декабря")
    }

    @Test func twoMonthWeek() throws {
        let start = DateComponents(year: 2026, month: 11, day: 29)
        #expect(try Self.title("en_US", from: start) == "November 29\u{2009}–\u{2009}December 5")
        #expect(try Self.title("ru_RU", from: start) == "29 ноября\u{2009}—\u{2009}5 декабря")
    }
}
