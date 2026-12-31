import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// The Calendar header (#44, #53), in every theme: a long week title must not squeeze
/// the view buttons onto several lines or push them off the page, beside the
/// rail (#49) or on a page narrower still. "ru" changes the
/// button labels only; Russian titles are formatted in the process locale, so
/// they are checked in the snapshots run with `-testLanguage ru`.
@MainActor
struct CalendarHeaderTests {
    /// 1024 pt less the rail and the page's side padding; and narrower still.
    private static let widths: [CGFloat] = [1024 - RailMetrics.width(screen: 1024) - 64, 800]
    /// The title's least room before it is too small to read.
    private static let titleRoom: CGFloat = 200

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
            for theme in Theme.allCases {
                let controls = CalendarHeaderControls(shown: CalendarSample.shown(.week, now: now), compact: compact)
                    .environment(\.pageLook, PageLook(theme))
                    .environment(\.locale, Locale(identifier: language))
                let size = UIHostingController(rootView: controls)
                    .sizeThatFits(in: CGSize(width: width, height: 768))
                #expect(size.width + Self.titleRoom <= width, "\(size.width) pt of buttons at \(width) pt")
                // One row of 44 pt buttons; wrapped labels would be taller.
                #expect(size.height < 50)
            }
        }
    }
}

/// The week title is ordered by the locale (#61).
struct CalendarTitleTests {
    private static func title(_ locale: String, from start: DateComponents) throws -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let day = try #require(calendar.date(from: start))
        let shown = CalendarShown(
            page: CalendarPage(mode: .week, anchor: day), now: day, events: [],
            access: .granted, calendar: calendar, locale: Locale(identifier: locale))
        return shown.title
    }

    @Test(.tags(.good)) func oneMonthWeek() throws {
        let start = DateComponents(year: 2026, month: 12, day: 13)
        #expect(try Self.title("en_US", from: start) == "December 13\u{2009}–\u{2009}19")
        #expect(try Self.title("ru_RU", from: start) == "13—19 декабря")
    }

    /// Both years, as the system writes it, were cut off with "…".
    @Test func theWeekOverNewYearNamesNoYears() throws {
        let start = DateComponents(year: 2026, month: 12, day: 28)
        #expect(try Self.title("en_US", from: start) == "December 28 – January 3")
        #expect(try Self.title("ru_RU", from: start) == "28 декабря – 3 января")
    }

    @Test func twoMonthWeek() throws {
        let start = DateComponents(year: 2026, month: 11, day: 29)
        #expect(try Self.title("en_US", from: start) == "November 29\u{2009}–\u{2009}December 5")
        #expect(try Self.title("ru_RU", from: start) == "29 ноября\u{2009}—\u{2009}5 декабря")
    }
}
