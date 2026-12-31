import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// Frame's Home as a newspaper page (#105) at the wall iPad's size, Glance's
/// and Active's beside the rail.
@MainActor
@Suite(.serialized)
struct HomePageTests {
    private static let glance = CGSize(width: 1024, height: 768)
    private static let active = CGSize(width: 1024 - RailMetrics.width(screen: 1024), height: 768)

    private static var now: Date {
        Calendar.current.date(bySettingHour: 7, minute: 0, second: 0, of: .now)!
    }

    /// The baseline fixture: seven ordinary rows today.
    private static var seven: [CalendarEvent] {
        let titles = ["Swimming", "Music lesson", "Dentist", "Library", "Football", "Piano", "Family dinner"]
        return titles.enumerated().map { index, title in
            let start = now.addingTimeInterval(TimeInterval(index + 1) * 3600)
            return CalendarEvent(
                id: title, title: title, start: start, end: start.addingTimeInterval(2700), isAllDay: false,
                calendarID: "home", color: EventColor(red: 0.2, green: 0.5, blue: 0.8), location: "Town hall"
            )
        }
    }

    @Test(arguments: [false, true])
    func sevenRowsShowWithoutScrolling(withCards: Bool) async throws {
        for size in [Self.glance, Self.active] {
            let rows = try await Self.rows(size: size, withCards: withCards)
            #expect(rows.count == 7, "\(size.width)")
            for frame in rows.values {
                #expect(frame.height >= 30)
                #expect(frame.minY > HomeLayout.headerHeight(screen: size.height))
                #expect(frame.maxY <= size.height - 14, "\(size.width): \(frame)")
            }
        }
    }

    /// No column is kept for content that isn't there, and with some the
    /// agenda keeps about six tenths.
    @Test func theSideColumnComesOnlyWithContent() async throws {
        let wide = try await Self.rows(size: Self.glance, withCards: false)
        #expect(wide.values.allSatisfy { $0.width > 900 })
        let split = try await Self.rows(size: Self.glance, withCards: true)
        #expect(split.values.allSatisfy { $0.width > 520 && $0.maxX < 1024 * 0.62 })
    }

    /// A short day's rows share the card; a full one keeps the least height,
    /// at which seven fit.
    @Test func fewRowsAreTaller() {
        typealias List = HomeDayList<EmptyView>
        #expect(List.rowHeight(7, lead: 48, in: 358) == HomeDayRow.height)
        #expect(List.rowHeight(5, lead: 48, in: 358) == 56)
        #expect(List.rowHeight(1, lead: 48, in: 358) == HomeDayRow.height * 1.5)
        #expect(List.rowHeight(0, lead: 48, in: 0) == HomeDayRow.height)
    }

    /// Another day (#107) has the same room, and its rows show in full.
    @Test func sevenRowsShowOnAnotherDayToo() async throws {
        let rows = try await Self.rows(size: Self.active, withCards: true, browsed: true)
        #expect(rows.count == 7)
        #expect(rows.values.allSatisfy { $0.maxY <= Self.active.height - 14 })
    }

    private static func rows(size: CGSize, withCards: Bool, browsed: Bool = false) async throws -> [String: CGRect] {
        let day = Calendar.current.date(byAdding: .day, value: 12, to: now)!
        let found = Found()
        // Seen from the evening after, the day is over and another one.
        let now = browsed ? Self.now.addingTimeInterval(36 * 3600) : Self.now
        let home = GlanceContent(
            now: now, access: .granted,
            days: Agenda.days(
                seven, from: Self.now, count: 1, now: now, calendar: .current
            ),
            calendar: .current, weather: SampleWeather.report(now: now),
            members: MemberSample.tiles(4),
            countdowns: withCards ? [Countdown(title: "Holiday", day: CountdownDay(day, calendar: .current))] : [],
            // With the time scale (#112), the most the page has over its rows.
            timeline: HomeTimeline(
                seven, family: Family(), member: nil, around: Self.now, calendar: .current
            ) { _, _ in .confirmed }
        )
        .frame(width: size.width, height: size.height)
        .onPreferenceChange(HomeRowFrames.self) { found.frames = $0 }
        .ignoresSafeArea()

        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = UIHostingController(rootView: home)
        window.isHidden = false
        defer { window.isHidden = true }
        try await Task.sleep(nanoseconds: 500_000_000)
        return found.frames
    }
}

private final class Found {
    var frames: [String: CGRect] = [:]
}
