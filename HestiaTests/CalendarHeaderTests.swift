import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// The Frame Calendar header at the wall iPad's width beside the rail (#44): a long week title
/// must not squeeze the mode buttons onto several lines. "ru" changes the
/// button labels only; Russian titles are formatted in the process locale, so
/// they are checked in the snapshots run with `-testLanguage ru`.
@MainActor
struct CalendarHeaderTests {
    /// 1024 pt less the rail and the page's side padding.
    private static let width: CGFloat = 1024 - PanelRail.width - PanelRail.ruleWidth - 64

    /// Weeks that cross a month, so the title names both.
    nonisolated private static let dates = [
        DateComponents(year: 2026, month: 9, day: 28, hour: 14),
        DateComponents(year: 2026, month: 11, day: 30, hour: 14),
    ]

    @Test(arguments: dates, ["en", "ru"])
    func modeButtonsStayOnOneLine(date: DateComponents, language: String) throws {
        let now = try #require(Calendar.current.date(from: date))
        let header = CalendarHeader(shown: CalendarSample.shown(.week, now: now))
            .environment(\.locale, Locale(identifier: language))
        let size = UIHostingController(rootView: header)
            .sizeThatFits(in: CGSize(width: Self.width, height: 768))
        #expect(size.width <= Self.width)
        // The header's own height, without the page's fixed frame: a title over
        // its subtitle is about 76 pt, wrapped button labels are over 90.
        #expect(size.height < 90)
    }
}
