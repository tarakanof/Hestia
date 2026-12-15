import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// Draws Frame's Home with the People column (#51) at the wall iPad's size
/// (1024 × 768 points) at 14:35: 1, 3, 5 and 8 people, beside the rail as
/// Active's Today, and with names and zones too long for the column. With
/// `TEST_RUNNER_HESTIA_SNAPSHOT_DIR=<folder>` the pictures are written there,
/// as in `ThemeSnapshotTests`.
@MainActor
struct PeopleSnapshotTests {
    private static let size = CGSize(width: 1024, height: 768)

    private static var now: Date {
        Calendar.current.date(bySettingHour: 14, minute: 35, second: 0, of: .now)!
    }

    nonisolated static let names = [
        "frame-glance-people-1", "frame-glance-people-3", "frame-glance-people-5", "frame-glance-people-8",
        "rail-frame-today-people-8",
        "rail-frame-today-people-5", "rail-frame-today-people-long",
    ]

    private static func home(_ rows: [PersonRow]) -> AnyView {
        let events = GlanceSample.events
        return AnyView(GlanceContent(
            now: now, access: .granted,
            days: Agenda.days(events, now: now, count: CalendarModel.dayCount, calendar: .current),
            next: Agenda.next(events, now: now), calendar: .current,
            weather: SampleWeather.report(now: now),
            family: FamilySample.family,
            people: AnyView(PeopleColumn(rows: rows)),
            openWeather: {}
        ))
    }

    private static func rail(_ screen: AnyView) -> AnyView {
        AnyView(RailLayout(
            rail: PanelRail(selected: .today, show: { _ in }, openSettings: {}, fixedNow: now)
        ) { screen })
    }

    private static var long: [PersonRow] {
        PeopleSample.rows(5).enumerated().map { index, row in
            var member = row.member
            if index == 0 { member.name = "Alexandra-Konstantina" }
            let place: PersonPlace = index == 1 ? .zone("Grandma and Grandpa's summer house") : row.place
            return PersonRow(member: member, place: place)
        }
    }

    private static func screen(_ name: String) -> AnyView? {
        switch name {
        case "frame-glance-people-1": home(PeopleSample.rows(1))
        case "frame-glance-people-3": home(PeopleSample.rows(3))
        case "frame-glance-people-5": home(PeopleSample.rows(5))
        case "frame-glance-people-8": home(PeopleSample.rows(8))
        case "rail-frame-today-people-8": rail(home(PeopleSample.rows(8)))
        case "rail-frame-today-people-5": rail(home(PeopleSample.rows(5)))
        case "rail-frame-today-people-long": rail(home(long))
        default: nil
        }
    }

    @Test(arguments: names)
    func drawsAtTheWallIPadsSize(name: String) throws {
        let view = try #require(Self.screen(name))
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

    /// The rows the column shows come from the family and HA's states.
    @Test func homeShowsOnlyLinkedMembers() {
        var mum = FamilySample.mum
        mum.person = "person.mum"
        let family = Family(members: [mum, FamilySample.dad])
        let rows = family.people(["person.mum": HAEntityState(entityID: "person.mum", state: "home")])
        #expect(rows.map(\.member.name) == ["Mum"])
        #expect(rows.map(\.place.label) == [String(localized: "Home")])
    }
}
