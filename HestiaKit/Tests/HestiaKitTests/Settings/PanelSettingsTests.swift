import Foundation
import Testing
@testable import HestiaKit

/// A private UserDefaults domain per test, removed afterwards.
private final class ScratchDefaults {
    let name = "hestia.tests.\(UUID().uuidString)"
    let defaults: UserDefaults

    init() { defaults = UserDefaults(suiteName: name)! }
    deinit { defaults.removePersistentDomain(forName: name) }
}

struct PanelSettingsTests {
    @Test func defaultsMatchTheDesign() {
        let settings = PanelSettings.defaults
        #expect(settings.nightHours == NightHours(start: .init(hour: 23), end: .init(hour: 7)))
        #expect(settings.lockTimeout == 900)
        #expect(settings.brightness == .defaults)
        #expect(settings.theme == .frame)
    }

    @Test func feedsTheDisplayStateMachine() {
        var settings = PanelSettings.defaults
        settings.lockTimeout = 300
        settings.nightHours = NightHours(start: .init(hour: 22, minute: 30), end: .init(hour: 6))

        #expect(settings.display == DisplaySettings(
            nightHours: settings.nightHours, unlockTimeout: 300
        ))
    }

    @Test(arguments: ["brightness", "nightHours", "lockTimeout"])
    func aDamagedValueLosesOnlyItself(key: String) throws {
        var saved = PanelSettings.defaults
        saved.theme = .dial
        saved.lockTimeout = 300
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(saved)) as? [String: Any])
        object[key] = "damaged"

        let settings = try JSONDecoder().decode(PanelSettings.self, from: JSONSerialization.data(withJSONObject: object))

        #expect(settings.theme == .dial)
        #expect(settings.lockTimeout == (key == "lockTimeout" ? PanelSettings.defaults.lockTimeout : 300))
    }

    @Test func keepsValuesInRange() {
        var settings = PanelSettings.defaults
        settings.brightness = DisplayBrightness(active: 1.4, ambient: .nan, night: -0.2)
        settings.lockTimeout = 1
        settings.nightHours = NightHours(start: .init(hour: 25, minute: -3), end: .init(hour: 6, minute: 75))

        let valid = settings.validated()

        #expect(valid.brightness == DisplayBrightness(
            active: 1, ambient: DisplayBrightness.defaults.ambient, night: 0
        ))
        #expect(valid.lockTimeout == PanelSettings.timeouts.lowerBound)
        #expect(valid.nightHours == NightHours(start: .init(hour: 23, minute: 0), end: .init(hour: 6, minute: 59)))
    }
}

struct PanelSettingsStoreTests {
    @Test func givesTheDefaultsWhenNothingIsSaved() {
        let scratch = ScratchDefaults()
        #expect(PanelSettingsStore(defaults: scratch.defaults).load() == .defaults)
    }

    @Test func roundTripsEverySetting() {
        let scratch = ScratchDefaults()
        var settings = PanelSettings.defaults
        settings.brightness = DisplayBrightness(active: 0.9, activeAtNight: 0.2, ambient: 0.3, night: 0.02)
        settings.nightHours = NightHours(start: .init(hour: 22, minute: 15), end: .init(hour: 6, minute: 45))
        settings.lockTimeout = 300
        settings.theme = .dial

        PanelSettingsStore(defaults: scratch.defaults).save(settings)

        // A new store, as after a relaunch.
        #expect(PanelSettingsStore(defaults: scratch.defaults).load() == settings)
    }

    @Test func fallsBackToTheDefaultsForUnreadableData() {
        let scratch = ScratchDefaults()
        scratch.defaults.set(Data("not json".utf8), forKey: PanelSettingsStore.key)
        #expect(PanelSettingsStore(defaults: scratch.defaults).load() == .defaults)
    }

    @Test func keepsTheDefaultForAnythingMissing() throws {
        // Settings saved before a field existed, or by another version.
        let scratch = ScratchDefaults()
        let older = #"{"lockTimeout": 300, "brightness": {"active": 0.5, "glance": 0.3}}"#
        scratch.defaults.set(Data(older.utf8), forKey: PanelSettingsStore.key)

        let settings = PanelSettingsStore(defaults: scratch.defaults).load()

        #expect(settings.lockTimeout == 300)
        #expect(settings.brightness.active == 0.5)
        // Glance had its own level before it shared Active's.
        #expect(settings.brightness.level(for: .glance) == 0.5)
        #expect(settings.brightness.activeAtNight == DisplayBrightness.defaults.activeAtNight)
        #expect(settings.brightness.night == DisplayBrightness.defaults.night)
        #expect(settings.theme == PanelSettings.defaults.theme)
        #expect(settings.nightHours == .default)
    }

    /// A panel already set dimmer than the new level's default stays as dim.
    @Test func theNightLevelInUseNeverStartsBrighterThanTheDayOne() {
        let scratch = ScratchDefaults()
        scratch.defaults.set(Data(#"{"brightness": {"active": 0.1}}"#.utf8), forKey: PanelSettingsStore.key)
        let settings = PanelSettingsStore(defaults: scratch.defaults).load()
        #expect(settings.brightness.activeAtNight == 0.1)
        #expect(settings.lockTimeout == 900)
    }

    @Test func correctsOutOfRangeValuesWhenLoading() {
        let scratch = ScratchDefaults()
        let edited = #"{"lockTimeout": -5, "brightness": {"night": 7}}"#
        scratch.defaults.set(Data(edited.utf8), forKey: PanelSettingsStore.key)

        let settings = PanelSettingsStore(defaults: scratch.defaults).load()

        #expect(settings.lockTimeout == PanelSettings.timeouts.lowerBound)
        #expect(settings.brightness.night == 1)
    }

    @Test(arguments: [(TimeInterval.infinity, TimeInterval(900)), (.nan, 900), (1e6, 3600), (60, 60)])
    func keepsTheLockTimeoutWithinWhatSettingsOffers(saved: TimeInterval, valid: TimeInterval) {
        var settings = PanelSettings.defaults
        settings.lockTimeout = saved
        #expect(settings.validated().lockTimeout == valid)
    }

    @Test func anUnknownThemeFallsBackToFrameAndKeepsTheRest() {
        // A theme a later version added, read by this one.
        let scratch = ScratchDefaults()
        let later = #"{"theme": "neon", "lockTimeout": 300}"#
        scratch.defaults.set(Data(later.utf8), forKey: PanelSettingsStore.key)

        let settings = PanelSettingsStore(defaults: scratch.defaults).load()

        #expect(settings.theme == .frame)
        #expect(settings.lockTimeout == 300)
    }

    @Test func keepsTheFamilyAcrossARestart() {
        let scratch = ScratchDefaults()
        var settings = PanelSettings.defaults
        settings.family = Family(
            members: [FamilyMember(
                name: "Даша", color: 2, picture: .emoji("🦊"),
                calendars: ["calendar.dasha"], toDoList: "todo.dasha", layout: .bigAndSimple
            )],
            sharedCalendars: ["calendar.semia"]
        )

        PanelSettingsStore(defaults: scratch.defaults).save(settings)

        #expect(PanelSettingsStore(defaults: scratch.defaults).load().family == settings.family)
    }

    @Test func keepsATimetableAcrossARestart() {
        let scratch = ScratchDefaults()
        var settings = PanelSettings.defaults
        let ada = FamilyMember(name: "Ada", color: 0, picture: .default)
        settings.family = Family(members: [ada])
        settings.family.setTimetable(SchoolTimetable(
            isOn: false,
            first: [SchoolPeriod(
                start: TimeOfDay(hour: 9), end: TimeOfDay(hour: 9, minute: 40), subjects: ["Chess", "Chess", "", "", "Drama"]
            )],
            referenceWeek: CountdownDay(year: 2026, month: 9, day: 7), referenceShift: .second
        ), for: ada.id)

        PanelSettingsStore(defaults: scratch.defaults).save(settings)

        #expect(settings.family.timetables.count == 1)
        #expect(PanelSettingsStore(defaults: scratch.defaults).load() == settings)
    }

    @Test func aDamagedTimetableKeepsTheFamilyAndTheRest() {
        let scratch = ScratchDefaults()
        let id = UUID()
        let damaged = #"{"family": {"members": [{"id": "\#(id)", "name": "Ada"}], "timetables": {"\#(id)": {"first": 5}}}, "lockTimeout": 300}"#
        scratch.defaults.set(Data(damaged.utf8), forKey: PanelSettingsStore.key)

        let settings = PanelSettingsStore(defaults: scratch.defaults).load()

        #expect(settings.family.members.map(\.name) == ["Ada"])
        #expect(settings.family.timetables.isEmpty)
        #expect(settings.lockTimeout == 300)
    }

    @Test func aDamagedFamilyLosesOnlyTheFamily() {
        let scratch = ScratchDefaults()
        let damaged = #"{"family": {"members": [{"name": 5}]}, "lockTimeout": 300}"#
        scratch.defaults.set(Data(damaged.utf8), forKey: PanelSettingsStore.key)

        let settings = PanelSettingsStore(defaults: scratch.defaults).load()

        #expect(settings.family == Family())
        #expect(settings.lockTimeout == 300)
    }

    @Test func keepsTheCountdownsAcrossARestart() {
        let scratch = ScratchDefaults()
        var settings = PanelSettings.defaults
        settings.countdowns = [
            Countdown(title: "Отпуск", day: CountdownDay(year: 2027, month: 6, day: 1), emoji: "🏖"),
        ]

        PanelSettingsStore(defaults: scratch.defaults).save(settings)

        #expect(PanelSettingsStore(defaults: scratch.defaults).load().countdowns == settings.countdowns)
    }

    @Test func damagedCountdownsLoseOnlyTheCountdowns() {
        let scratch = ScratchDefaults()
        let damaged = #"{"countdowns": [{"title": 5}], "lockTimeout": 300}"#
        scratch.defaults.set(Data(damaged.utf8), forKey: PanelSettingsStore.key)

        let settings = PanelSettingsStore(defaults: scratch.defaults).load()

        #expect(settings.countdowns.isEmpty)
        #expect(settings.lockTimeout == 300)
    }
}
