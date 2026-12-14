import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// Draws Ambient, Glance, Night and the Calendar pages in every theme at the
/// wall iPad's size (1024 × 768 points) with the sample calendar at 14:35;
/// Frame's Calendar also at the narrower width a left rail leaves (#49, #53). With
/// `TEST_RUNNER_HESTIA_SNAPSHOT_DIR=<folder>` set for `xcodebuild test`, the
/// pictures are written there for review; run with `-testLanguage ru` for the
/// Russian ones.
@MainActor
struct ThemeSnapshotTests {
    private static let size = CGSize(width: 1024, height: 768)
    /// The width left beside a left rail of up to 160 pt.
    private static let narrow: CGFloat = 864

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
        "frame-day", "frame-three-days", "frame-week", "frame-week-across-months", "frame-month",
        "frame-event-card", "frame-event-card-all-day", "frame-day-narrow", "frame-three-days-narrow",
        "frame-week-narrow", "frame-month-narrow", "paper-agenda", "paper-week", "paper-month",
        "dial-agenda", "dial-week", "dial-month", "paper-calendar-off", "dial-calendar-off",
        "frame-week-family", "frame-three-days-filtered", "paper-week-filtered", "dial-agenda-filtered",
        "frame-month-filtered", "frame-person", "frame-person-big", "paper-person", "paper-person-big",
        "dial-person", "dial-person-big", "frame-person-big-long-list",
        "frame-house", "frame-house-long-names", "frame-house-no-areas", "frame-house-empty",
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

    /// Frame's Calendar with the card of the sample event called `title` open.
    private static func card(_ mode: CalendarMode, _ title: String) -> AnyView {
        var shown = CalendarSample.shown(mode, now: now, calendar: .current)
        shown.family = FamilySample.family
        shown.opened = shown.events.first { $0.title == title }
        return AnyView(ThemedCalendar(theme: .frame, shown: shown))
    }

    private static func calendar(_ theme: Theme, _ mode: CalendarMode, access: CalendarAccess = .granted) -> AnyView {
        AnyView(
            ThemedCalendar(theme: theme, shown: CalendarSample.shown(mode, now: now, access: access, calendar: .current))
                .environment(\.calendarScrolls, false)
        )
    }

    private static func entity(_ id: String, _ name: String, _ state: String, _ extra: [String: JSONValue] = [:]) -> HAEntityState {
        HAEntityState(entityID: id, state: state, attributes: extra.merging(["friendly_name": .string(name)]) { $1 })
    }

    private static let houseEntities = [
        entity("light.ceiling", "Ceiling light", "on"),
        entity("light.counter", "Counter", "off"),
        entity("climate.living", "Living room", "heat", ["current_temperature": 21, "temperature": 21.5]),
        entity("sensor.outside", "Outside", "-4.5", ["unit_of_measurement": "°C", "device_class": "temperature"]),
        entity("sensor.co2", "CO₂", "640", ["unit_of_measurement": "ppm"]),
        entity("cover.bedroom", "Bedroom blinds", "open"),
        entity("switch.lamp", "Night lamp", "off"),
        entity("scene.evening", "Good evening", "2026-12-01T18:00:00+00:00"),
    ]

    private static let longNames = [
        entity("light.a", "Kids' room reading lamp next to the big bookshelf", "on"),
        entity("sensor.a", "Temperature on the glazed balcony behind the kitchen", "12.4", ["unit_of_measurement": "°C"]),
        entity("climate.a", "Underfloor heating in the upstairs bathroom", "heat", ["current_temperature": 23.5, "temperature": 24]),
    ]

    private static func house(_ entities: [HAEntityState], _ areas: [(String, [String])]?) -> AnyView {
        let buttons = entities.map { HAButtonsModel.Button(entityID: $0.entityID, state: $0) }
        let grouped = areas.map { areas in
            HAAreas(
                all: areas.map { HAArea(id: $0.0, name: $0.0) },
                byEntity: Dictionary(uniqueKeysWithValues: areas.flatMap { area in area.1.map { ($0, area.0) } })
            )
        }
        return housePage(HouseSections(
            sections: HouseLayout.sections(entities.map(\.entityID), areas: grouped),
            buttons: Dictionary(uniqueKeysWithValues: buttons.map { ($0.id, $0) }),
            live: true, pending: []
        ))
    }

    private static func housePage(_ content: some View) -> AnyView {
        AnyView(
            VStack(alignment: .leading, spacing: 16) {
                HouseHeader { EmptyView() }
                content
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Frame.paper)
            .foregroundColor(Frame.ink)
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
        ("frame-day", calendar(.frame, .day)),
        ("frame-three-days", calendar(.frame, .threeDays)),
        ("frame-week", calendar(.frame, .week)),
        ("frame-week-across-months", AnyView(
            ThemedCalendar(theme: .frame, shown: CalendarSample.shown(.week, now: acrossMonths, calendar: .current))
        )),
        ("frame-month", calendar(.frame, .month)),
        ("frame-event-card", card(.week, "Swimming")),
        ("frame-event-card-all-day", card(.month, "Dad in Berlin")),
        ("frame-day-narrow", calendar(.frame, .day)),
        ("frame-three-days-narrow", calendar(.frame, .threeDays)),
        ("frame-week-narrow", calendar(.frame, .week)),
        ("frame-month-narrow", calendar(.frame, .month)),
        ("paper-agenda", calendar(.paper, .agenda)),
        ("paper-week", calendar(.paper, .week)),
        ("paper-month", calendar(.paper, .month)),
        ("dial-agenda", calendar(.dial, .agenda)),
        ("dial-week", calendar(.dial, .week)),
        ("dial-month", calendar(.dial, .month)),
        ("paper-calendar-off", calendar(.paper, .week, access: .denied)),
        ("dial-calendar-off", calendar(.dial, .week, access: .denied)),
        ("frame-week-family", family(.frame, .week)),
        ("frame-three-days-filtered", family(.frame, .threeDays, filter: FamilySample.mila)),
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
        ("frame-house", house(houseEntities, [
            ("Kitchen", ["light.ceiling", "light.counter", "sensor.co2"]),
            ("Living room", ["climate.living"]),
            ("Bedroom", ["cover.bedroom", "switch.lamp"]),
        ])),
        ("frame-house-long-names", house(longNames, [("Kids' room and the upstairs play corner by the stairs", ["light.a"])])),
        ("frame-house-no-areas", house(houseEntities, [])),
        ("frame-house-empty", housePage(HouseMessage(
            title: "No buttons yet", detail: "Choose them in Settings › Home Assistant › Buttons."
        ))),
    ] }

    @Test(arguments: names)
    func drawsAtTheWallIPadsSize(name: String) throws {
        let view = try #require(Self.screens.first { $0.0 == name }?.1)
        let size = name.hasSuffix("-narrow") ? CGSize(width: Self.narrow, height: Self.size.height) : Self.size
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = 2
        let image = try #require(renderer.uiImage)
        #expect(image.size == size)

        if let folder = ProcessInfo.processInfo.environment["HESTIA_SNAPSHOT_DIR"] {
            let language = Locale.current.language.languageCode?.identifier ?? "en"
            let url = URL(fileURLWithPath: folder).appendingPathComponent("\(name)-\(language).png")
            try #require(image.pngData()).write(to: url)
        }
    }
}
