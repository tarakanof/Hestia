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
    nonisolated static let names = SettingsArea.allCases.map { "settings-\($0.rawValue)" } + [
        "settings-pin", "settings-pin-wrong", "settings-pin-change", "settings-member", "settings-member-new",
        "settings-school", "settings-school-times", "settings-school-holidays", "settings-school-new", "settings-countdown", "settings-buttons",
        "settings-calendar-full", "settings-homeAssistant-full", "settings-screen-full", "settings-weather-warnings-full",
    ]

    @Test(arguments: names)
    func drawsTheSettingsPage(name: String) async throws {
        // The whole page at once, to check what is below the fold.
        let height: CGFloat = name.hasSuffix("-full") ? 1500 : 768
        let size = CGSize(width: 1024, height: height)
        // As in `ThemeSnapshotTests`: the language chosen in Settings.
        let chosen = AppLanguage(code: ProcessInfo.processInfo.environment["HESTIA_APP_LANGUAGE"])
        // Kept: every snapshot of such a run has the same language, and
        // resetting would change it under one that is still waiting.
        if chosen != .system { AppText.use(chosen) }
        let view = try await Self.screen(name)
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
            referenceWeek: CountdownDay(year: 2026, month: 12, day: 21),
            holidays: [
                SchoolHoliday(name: "Winter", first: CountdownDay(year: 2026, month: 12, day: 31), last: CountdownDay(year: 2027, month: 1, day: 17)),
                SchoolHoliday(first: CountdownDay(year: 2027, month: 4, day: 30), last: CountdownDay(year: 2027, month: 5, day: 4)),
            ]
        )
    }()

    private static func screen(_ name: String) async throws -> AnyView {
        let context = try await SettingsSample.context(timetable: name == "settings-school-new" ? nil : timetable)
        let family = context.panel.settings.family
        let mila = FamilySample.mila.id
        switch name {
        case "settings-pin": return AnyView(SettingsScreen(context: context))
        case "settings-pin-wrong":
            SettingsSample.unlock(context.lock)
            context.lock.relock()
            context.lock.submit("9999")
            return AnyView(SettingsScreen(context: context))
        case "settings-pin-change": return browser(context, .general, .pin)
        case "settings-member": return browser(context, .family, .member(mila))
        case "settings-member-new": return browser(context, .family, .member(nil))
        case "settings-school", "settings-school-new": return browser(context, .family, .timetable(mila))
        case "settings-school-times":
            return AnyView(NavigationStack {
                SchoolTimetableEditor(panel: context.panel, member: mila, shown: .times)
            })
        case "settings-school-holidays":
            return AnyView(NavigationStack {
                SchoolTimetableEditor(panel: context.panel, member: mila, listed: .holidays)
            })
        case "settings-countdown": return browser(context, .calendar, .countdown(context.panel.settings.countdowns[0].id))
        case "settings-weather-warnings-full":
            let read = MeteoAlarmReading(messages: [:], dropped: 1)
            let weather = WeatherModel(
                makeSource: { _, _ in SampleWeather() }, isSignedIn: { false }, settingsStore: NoWeatherSettings(), cache: NoWeatherCache(),
                makeWarnings: { WarningsModel(choice: $0.warnings, area: $0.area, read: { _, _ in read }, cache: NoWarningsCache()) }
            )
            await weather.warn(.orangeAndRed, area: .southWest)
            return browser(try await SettingsSample.context(weather: weather), .weather)
        case "settings-buttons": return browser(context, .homeAssistant, .buttons)
        default:
            let area = try #require(SettingsArea(rawValue: name.split(separator: "-")[1].description))
            try #require(!family.members.isEmpty)
            return browser(context, area)
        }
    }

    private static func browser(_ context: SettingsContext, _ area: SettingsArea, _ route: SettingsRoute? = nil) -> AnyView {
        context.area = area
        return AnyView(
            SettingsBrowser(context: context, path: route.map { [$0] } ?? [])
                .background(Color(.systemGroupedBackground))
        )
    }
}

/// Settings with a made-up household, signed in to the pretend Home Assistant
/// (signed out, it would search the real network).
@MainActor
enum SettingsSample {
    static func context(timetable: SchoolTimetable? = nil, weather: WeatherModel? = nil) async throws -> SettingsContext {
        let defaults = try #require(UserDefaults(suiteName: "settings-snapshots"))
        defaults.removePersistentDomain(forName: "settings-snapshots")
        // The language model reads the run's language; an empty store would reset it.
        defaults.set(AppText.language.rawValue, forKey: AppText.key)
        let panel = PanelSettingsModel(store: PanelSettingsStore(defaults: defaults))
        panel.settings.family = FamilySample.family
        if let timetable { panel.setTimetable(timetable, for: FamilySample.mila.id) }
        panel.settings.countdowns = [
            Countdown(title: "Summer holiday", day: CountdownDay(year: 2027, month: 7, day: 3), emoji: "🏖"),
            Countdown(title: "Mila's birthday", day: CountdownDay(year: 2027, month: 3, day: 14), emoji: "🎂"),
        ]
        let session = SampleHomeAssistant.session()
        let homeAssistant = HomeAssistantModel(session: session, web: SystemWebSignIn())
        await homeAssistant.load()
        let sources = CalendarSources(defaults: defaults, session: session)
        _ = sources.select(for: homeAssistant.status, in: sources.makeModel())
        return SettingsContext(
            lock: SettingsLock(store: PinVault(), attempts: NoAttempts()),
            language: LanguageModel(defaults: defaults), panel: panel,
            presence: PresenceModel(camera: FakeCamera(fallback: "nobody"), permission: FakeCameraPermission(), defaults: defaults),
            homeAssistant: homeAssistant,
            buttons: HAButtonsModel(link: SampleEntities(), store: SampleButtons()),
            dashboard: HADashboardModel(grant: { _, _ in throw CancellationError() }),
            toDo: ToDoModel(link: NoToDo(), onSignedOut: {}), people: PeopleModel(link: SamplePeopleLink()),
            weather: weather ?? WeatherModel.live(session: session), calendarSources: sources
        )
    }

    static func unlock(_ lock: SettingsLock) {
        lock.submit("1234")
        lock.submit("1234")
    }
}

private struct NoWeatherSettings: WeatherSettingsStore {
    func load() -> WeatherSettings { WeatherSettings() }
    func save(_ settings: WeatherSettings) {}
}

private struct NoWeatherCache: WeatherCache {
    func load() -> WeatherReport? { nil }
    func save(_ report: WeatherReport) {}
    func clear() {}
}

private struct SampleButtons: HAButtonStore {
    func load() -> [String] { ["light.kitchen", "switch.fan", "scene.evening"] }
    func save(_ ids: [String]) {}
}

private struct SampleEntities: HAEntityLink {
    func states() async throws -> [HAEntityState] {
        [("light.kitchen", "Kitchen light"), ("switch.fan", "Bathroom fan"), ("light.hall", "Hall light")]
            .map { HAEntityState(entityID: $0, state: "on", attributes: ["friendly_name": .string($1)]) }
    }
    func subscribe(_ entityIDs: [String]) async -> AsyncStream<HAEntityFeed> { AsyncStream { $0.finish() } }
    func callService(_ call: HAServiceCall) async throws {}
    func areas() async throws -> HAAreas { HAAreas(all: [], byEntity: [:]) }
}

private final class NoAttempts: PinAttemptStore {
    func load() -> PinGuard? { nil }
    func save(_ guardian: PinGuard) {}
}

private struct NoToDo: HAToDoLink {
    func toDoLists() async throws -> [HAToDoList] { [] }
    func toDoItems(in list: String) async throws -> [HAToDoItem] { [] }
    func subscribeToDo(_ list: String) async -> AsyncStream<HAToDoFeed> { AsyncStream { $0.finish() } }
    func setToDo(_ uid: String, in list: String, to status: HAToDoItem.Status) async throws {}
}
