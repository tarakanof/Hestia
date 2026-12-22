import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// Draws the Settings pages (#56) at the wall iPad's size. They hold text
/// fields and sliders, which `ImageRenderer` can't draw, so each is shown in a
/// real window. With `TEST_RUNNER_HESTIA_SNAPSHOT_DIR=<folder>` set the
/// pictures are written there, as in `ThemeSnapshotTests`.
@MainActor
@Suite(.serialized)
struct SettingsSnapshotTests {
    nonisolated static let names = [
        "settings-pin", "settings-main", "settings-main-full", "settings-family",
        "settings-member", "settings-member-person-full", "settings-member-standard-list-full", "settings-countdowns", "settings-countdown",
        "settings-school", "settings-school-full", "settings-school-new-full",
    ]

    @Test(arguments: names)
    func drawsTheSettingsPage(name: String) async throws {
        // The whole main page at once, to check the sections below the fold.
        let height: CGFloat = name.hasSuffix("-full") ? 3000 : 768
        let size = CGSize(width: 1024, height: height)
        // As in `ThemeSnapshotTests`: the language chosen in Settings.
        let chosen = AppLanguage(code: ProcessInfo.processInfo.environment["HESTIA_APP_LANGUAGE"])
        // Kept: every snapshot of such a run has the same language, and
        // resetting would change it under one that is still waiting.
        if chosen != .system { AppText.use(chosen) }
        let view = try await Self.page(name)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = UIHostingController(rootView: view.appLanguage(chosen))
        window.isHidden = false
        defer { window.isHidden = true }
        try await Task.sleep(nanoseconds: 800_000_000)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        #expect(image.size == size)

        if let folder = ProcessInfo.processInfo.environment["HESTIA_SNAPSHOT_DIR"] {
            let language = chosen == .system ? Locale.current.language.languageCode?.identifier ?? "en" : "app-\(chosen.rawValue)"
            let url = URL(fileURLWithPath: folder).appendingPathComponent("\(name)-\(language).png")
            try #require(image.pngData()).write(to: url)
        }
    }

    /// Made up: a double lesson, a gap, a free day, and another order after New Year.
    private static let timetable: SchoolTimetable = {
        func period(_ hour: Int, _ minute: Int, _ subjects: [String]) -> SchoolPeriod {
            SchoolPeriod(
                start: TimeOfDay(hour: hour, minute: minute), end: TimeOfDay(hour: hour, minute: minute + 40),
                subjects: subjects
            )
        }
        return SchoolTimetable(
            first: [
                period(9, 0, ["Pottery", "Chess", "Botany", "", "Drama"]),
                period(10, 0, ["Pottery", "", "Chess", "", "Botany"]),
                period(11, 0, ["Ancient history and geography", "Drama", "", "", "Pottery"]),
            ],
            second: [
                period(13, 0, ["Pottery", "Chess", "Botany", "", "Pottery"]),
                period(14, 0, ["Pottery", "", "Chess", "", "Drama"]),
                period(15, 0, ["Botany", "Drama", "", "", "Botany"]),
            ],
            referenceWeek: CountdownDay(year: 2026, month: 12, day: 21)
        )
    }()

    private static func page(_ name: String) async throws -> AnyView {
        let defaults = try #require(UserDefaults(suiteName: "settings-snapshots"))
        defaults.removePersistentDomain(forName: "settings-snapshots")
        // The sheet's model reads the run's language; an empty store would reset it.
        defaults.set(AppText.language.rawValue, forKey: AppText.key)
        let panel = PanelSettingsModel(store: PanelSettingsStore(defaults: defaults))
        panel.settings.family = FamilySample.family
        let toDo = ToDoModel(link: NoToDo(), onSignedOut: {})
        let calendarSources = CalendarSources(session: SampleHomeAssistant.session())
        let people = PeopleModel(link: SamplePeopleLink())

        let holiday = Countdown(
            title: "Summer holiday", day: CountdownDay(year: 2027, month: 7, day: 3), emoji: "🏖"
        )
        panel.settings.countdowns = [
            Countdown(title: "Mila's birthday", day: CountdownDay(year: 2027, month: 3, day: 14), emoji: "🎂"),
            holiday,
        ]

        switch name {
        case "settings-countdowns":
            return AnyView(NavigationStack { CountdownsSettings(panel: panel) })
        case "settings-countdown":
            return AnyView(NavigationStack {
                CountdownEditor(countdown: holiday, isNew: false, onActivity: {}, save: { _ in }, remove: {})
            })
        case "settings-school", "settings-school-full", "settings-school-new-full":
            let isNew = name.contains("new")
            return AnyView(NavigationStack {
                SchoolTimetableEditor(
                    timetable: isNew ? nil : Self.timetable, today: CountdownDay(year: 2026, month: 12, day: 23),
                    save: { _ in true }, remove: isNew ? nil : {}
                )
            })
        case "settings-family":
            return AnyView(NavigationStack {
                FamilySettings(
                    panel: panel, calendarSources: calendarSources, toDo: toDo, people: people, signedIn: true
                )
            })
        case "settings-member":
            let calendars = await calendarSources.choices()
            return AnyView(NavigationStack {
                MemberEditor(
                    member: FamilySample.mila, isNew: false,
                    calendars: calendars, toDo: toDo, people: people, signedIn: false,
                    panel: panel, onActivity: {}, save: { _ in }, remove: {}
                )
            })
        case "settings-member-standard-list-full":
            // A list on the standard page: the note says chores need Big & simple (#78).
            let calendars = await calendarSources.choices()
            return AnyView(NavigationStack {
                MemberEditor(
                    member: FamilySample.dad, isNew: false,
                    calendars: calendars, toDo: toDo, people: people, signedIn: false,
                    panel: panel, onActivity: {}, save: { _ in }, remove: {}
                )
            })
        case "settings-member-person-full":
            // Signed in, with HA's people listed and Mila linked to hers.
            let calendars = await calendarSources.choices()
            var mila = FamilySample.mila
            mila.person = "person.mila"
            return AnyView(NavigationStack {
                MemberEditor(
                    member: mila, isNew: false,
                    calendars: calendars, toDo: toDo, people: people, signedIn: true,
                    panel: panel, onActivity: {}, save: { _ in }, remove: {}
                )
            })
        default:
            let lock = SettingsLock(store: PinVault(), attempts: NoAttempts())
            if name != "settings-pin" {
                lock.submit("1234")
                lock.submit("1234")
                try #require(lock.stage == .unlocked)
            }
            // Signed in: signed out, Settings searches the real network.
            let session = SampleHomeAssistant.session()
            let homeAssistant = HomeAssistantModel(session: session, web: SystemWebSignIn())
            await homeAssistant.load()
            return AnyView(SettingsSheet(
                lock: lock, language: LanguageModel(defaults: defaults), homeAssistant: homeAssistant,
                presence: PresenceModel(camera: FakeCamera(fallback: "nobody"), permission: FakeCameraPermission(), defaults: defaults),
                panel: panel,
                haButtons: HAButtonsModel(link: NoEntities(), store: DefaultsButtonStore()),
                toDo: toDo,
                people: people,
                haDashboard: HADashboardModel(grant: { _, _ in throw CancellationError() }),
                weather: WeatherModel.live(session: session),
                calendarSources: CalendarSources(session: session)
            ))
        }
    }
}

private final class NoAttempts: PinAttemptStore {
    func load() -> PinGuard? { nil }
    func save(_ guardian: PinGuard) {}
}

private struct NoEntities: HAEntityLink {
    func states() async throws -> [HAEntityState] { [] }
    func subscribe(_ entityIDs: [String]) async -> AsyncStream<HAEntityFeed> { AsyncStream { $0.finish() } }
    func callService(_ call: HAServiceCall) async throws {}
    func areas() async throws -> HAAreas { HAAreas(all: [], byEntity: [:]) }
}

private struct NoToDo: HAToDoLink {
    func toDoLists() async throws -> [HAToDoList] { [] }
    func toDoItems(in list: String) async throws -> [HAToDoItem] { [] }
    func subscribeToDo(_ list: String) async -> AsyncStream<HAToDoFeed> { AsyncStream { $0.finish() } }
    func setToDo(_ uid: String, in list: String, to status: HAToDoItem.Status) async throws {}
}
