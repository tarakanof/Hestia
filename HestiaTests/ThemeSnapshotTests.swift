import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// Draws Ambient, Glance, Night and the Calendar pages (Agenda, Week, Month)
/// in every theme at the wall iPad's size (1024 × 768 points) with the sample
/// calendar at 14:35. With
/// `TEST_RUNNER_HESTIA_SNAPSHOT_DIR=<folder>` set for `xcodebuild test`, the
/// pictures are written there for review; run with `-testLanguage ru` for the
/// Russian ones.
@MainActor
struct ThemeSnapshotTests {
    private static let size = CGSize(width: 1024, height: 768)

    private static var now: Date {
        Calendar.current.date(bySettingHour: 14, minute: 35, second: 0, of: .now)!
    }

    /// A week whose title names two months, the longest the header has (#44).
    private static var acrossMonths: Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 30, hour: 14, minute: 35))!
    }

    private static func days(_ count: Int) -> [AgendaDay] {
        Agenda.days(GlanceSample.events, now: now, count: count, calendar: .current)
    }

    nonisolated static let names = [
        "frame-glance", "frame-night", "paper-ambient", "paper-glance", "paper-night",
        "dial-ambient", "dial-glance", "dial-night", "paper-glance-calendars-off", "dial-glance-calendars-off",
        "frame-agenda", "frame-week", "frame-week-across-months", "frame-month", "paper-agenda", "paper-week", "paper-month",
        "dial-agenda", "dial-week", "dial-month", "paper-calendar-off", "dial-calendar-off",
        "frame-week-family", "frame-agenda-filtered", "paper-week-filtered", "dial-agenda-filtered",
        "frame-month-filtered", "frame-person", "frame-person-big", "paper-person", "paper-person-big",
        "dial-person", "dial-person-big", "frame-person-big-long-list",
    ]

    /// The Calendar with the sample family's chips, filtered to `member`.
    private static func family(_ theme: Theme, _ mode: CalendarMode, filter member: FamilyMember? = nil) -> AnyView {
        let sample = CalendarSample.shown(mode, now: now, calendar: .current)
        let shown = CalendarShown(
            page: sample.page, now: now,
            events: FamilySample.family.events(sample.events, for: member?.id),
            access: .granted, calendar: .current,
            family: FamilySample.family, filter: member?.id
        )
        return AnyView(ThemedCalendar(theme: theme, shown: shown).environment(\.calendarScrolls, false))
    }

    private static func person(
        _ theme: Theme, _ member: FamilyMember, items: [HAToDoItem] = FamilySample.items
    ) -> AnyView {
        AnyView(
            PersonPage(shown: FamilySample.person(member, now: now, calendar: .current, items: items), look: .of(theme))
                .environment(\.calendarScrolls, false)
        )
    }

    private static func calendar(_ theme: Theme, _ mode: CalendarMode, access: CalendarAccess = .granted) -> AnyView {
        AnyView(
            ThemedCalendar(theme: theme, shown: CalendarSample.shown(mode, now: now, access: access, calendar: .current))
                .environment(\.calendarScrolls, false)
        )
    }

    private static var screens: [(String, AnyView)] { [
        ("frame-glance", AnyView(GlanceContent(
            now: now, access: .granted, days: days(CalendarModel.dayCount),
            next: Agenda.next(GlanceSample.events, now: now), calendar: .current
        ))),
        ("frame-night", AnyView(NightScreen())),
        ("paper-ambient", AnyView(PaperAmbient(now: now, next: Agenda.next(GlanceSample.events, now: now), calendar: .current))),
        ("paper-glance", AnyView(PaperGlance(now: now, access: .granted, days: days(2)))),
        ("paper-night", AnyView(PaperNight(now: now))),
        ("dial-ambient", AnyView(DialAmbient(now: now, today: days(1).first, calendar: .current))),
        ("dial-glance", AnyView(DialGlance(now: now, access: .granted, days: days(2), calendar: .current))),
        ("dial-night", AnyView(DialNight(now: now))),
        ("paper-glance-calendars-off", AnyView(PaperGlance(now: now, access: .denied, days: days(2)))),
        ("dial-glance-calendars-off", AnyView(DialGlance(now: now, access: .denied, days: days(2), calendar: .current))),
        ("frame-agenda", calendar(.frame, .agenda)),
        ("frame-week", calendar(.frame, .week)),
        ("frame-week-across-months", AnyView(
            ThemedCalendar(theme: .frame, shown: CalendarSample.shown(.week, now: acrossMonths, calendar: .current))
        )),
        ("frame-month", calendar(.frame, .month)),
        ("paper-agenda", calendar(.paper, .agenda)),
        ("paper-week", calendar(.paper, .week)),
        ("paper-month", calendar(.paper, .month)),
        ("dial-agenda", calendar(.dial, .agenda)),
        ("dial-week", calendar(.dial, .week)),
        ("dial-month", calendar(.dial, .month)),
        ("paper-calendar-off", calendar(.paper, .week, access: .denied)),
        ("dial-calendar-off", calendar(.dial, .week, access: .denied)),
        ("frame-week-family", family(.frame, .week)),
        ("frame-agenda-filtered", family(.frame, .agenda, filter: FamilySample.mila)),
        ("paper-week-filtered", family(.paper, .week, filter: FamilySample.mum)),
        ("dial-agenda-filtered", family(.dial, .agenda, filter: FamilySample.dad)),
        ("frame-month-filtered", family(.frame, .month, filter: FamilySample.mila)),
        ("frame-person", person(.frame, FamilySample.dad)),
        ("frame-person-big", person(.frame, FamilySample.mila)),
        ("paper-person", person(.paper, FamilySample.dad)),
        ("paper-person-big", person(.paper, FamilySample.mila)),
        ("dial-person", person(.dial, FamilySample.dad)),
        ("dial-person-big", person(.dial, FamilySample.mila)),
        ("frame-person-big-long-list", person(.frame, FamilySample.mila, items: FamilySample.longList)),
    ] }

    @Test(arguments: names)
    func drawsAtTheWallIPadsSize(name: String) throws {
        let view = try #require(Self.screens.first { $0.0 == name }?.1)
        let renderer = ImageRenderer(content: view.frame(width: Self.size.width, height: Self.size.height))
        renderer.scale = 2
        let image = try #require(renderer.uiImage)
        #expect(image.size == Self.size)

        if let folder = ProcessInfo.processInfo.environment["HESTIA_SNAPSHOT_DIR"] {
            let language = Locale.current.language.languageCode?.identifier ?? "en"
            let url = URL(fileURLWithPath: folder).appendingPathComponent("\(name)-\(language).png")
            try #require(image.pngData()).write(to: url)
        }
    }
}
