import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// Draws Ambient, Glance and Night in every theme at the wall iPad's size
/// (1024 × 768 points) with the sample calendar at 14:35. With
/// `TEST_RUNNER_HESTIA_SNAPSHOT_DIR=<folder>` set for `xcodebuild test`, the
/// pictures are written there for review; run with `-testLanguage ru` for the
/// Russian ones.
@MainActor
struct ThemeSnapshotTests {
    private static let size = CGSize(width: 1024, height: 768)

    private static var now: Date {
        Calendar.current.date(bySettingHour: 14, minute: 35, second: 0, of: .now)!
    }

    private static func days(_ count: Int) -> [AgendaDay] {
        Agenda.days(GlanceSample.events, now: now, count: count, calendar: .current)
    }

    nonisolated static let names = [
        "frame-glance", "frame-night", "paper-ambient", "paper-glance", "paper-night",
        "dial-ambient", "dial-glance", "dial-night", "paper-glance-calendars-off", "dial-glance-calendars-off",
    ]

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
