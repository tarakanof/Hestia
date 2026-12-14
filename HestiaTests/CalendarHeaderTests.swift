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
