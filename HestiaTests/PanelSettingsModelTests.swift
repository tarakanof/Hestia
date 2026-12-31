import Combine
import Foundation
import HestiaKit
import Testing
@testable import Hestia

@MainActor
struct PanelSettingsModelTests {
    private let scratch = "hestia.tests.\(UUID().uuidString)"

    private func store() -> PanelSettingsStore {
        PanelSettingsStore(defaults: UserDefaults(suiteName: scratch)!)
    }

    private func cleanUp() {
        UserDefaults(suiteName: scratch)!.removePersistentDomain(forName: scratch)
    }

    @Test func savesEachChangeForTheNextLaunch() {
        let model = PanelSettingsModel(store: store())
        model.settings.lockTimeout = 300
        model.settings.nightHours = NightHours(start: .init(hour: 22), end: .init(hour: 6, minute: 30))

        let relaunched = PanelSettingsModel(store: store())
        #expect(relaunched.settings.lockTimeout == 300)
        #expect(relaunched.settings.nightHours == model.settings.nightHours)
        cleanUp()
    }

    @Test func countdownsSurviveARelaunch() {
        let model = PanelSettingsModel(store: store())
        model.settings.countdowns = [Countdown(title: "Trip", day: CountdownDay(year: 2027, month: 5, day: 9))]

        #expect(PanelSettingsModel(store: store()).settings.countdowns == model.settings.countdowns)
        cleanUp()
    }

    @Test func aTimetableIsSavedByItselfAndABrokenOneIsRefused() {
        let model = PanelSettingsModel(store: store())
        let ada = FamilyMember(name: "Ada", color: 0, picture: .default)
        model.settings.family = Family(members: [ada])
        var timetable = SchoolTimetable(referenceWeek: CountdownDay(year: 2026, month: 9, day: 7))
        timetable.addLesson(to: .first)
        timetable.first[0].subjects[0] = "Chess"
        #expect(model.setTimetable(timetable, for: ada.id))

        var broken = timetable
        broken.first[0].end = broken.first[0].start
        #expect(!model.setTimetable(broken, for: ada.id))
        #expect(PanelSettingsModel(store: store()).settings.family.timetables == [ada.id: timetable])

        #expect(model.setTimetable(nil, for: ada.id))
        #expect(PanelSettingsModel(store: store()).settings.family.timetables.isEmpty)
        cleanUp()
    }

    @Test func aBrightnessSliderPreviewsUntilItIsLetGo() {
        let model = PanelSettingsModel(store: store())
        #expect(model.brightness(for: .active, isNight: false) == 0.8)

        // Dragging the Night slider shows its level on the screen now…
        model.preview(.night, at: 0.1)
        #expect(model.brightness(for: .active, isNight: false) == 0.1)
        #expect(model.settings.brightness.night == DisplayBrightness.defaults.night)
        #expect(PanelSettingsModel(store: store()).settings.brightness.night == DisplayBrightness.defaults.night)

        // …and letting go keeps it for Night, and the screen goes back to Active's.
        model.commitPreview()
        #expect(model.brightness(for: .active, isNight: false) == 0.8)
        #expect(model.settings.brightness.night == 0.1)
        #expect(PanelSettingsModel(store: store()).settings.brightness.night == 0.1)
        cleanUp()
    }

    @Test func theNightLevelInUseHasItsOwnSlider() {
        let model = PanelSettingsModel(store: store())
        model.preview(.activeAtNight, at: 0.05)
        model.commitPreview()
        #expect(model.brightness(for: .active, isNight: true) == 0.05)
        #expect(model.brightness(for: .active, isNight: false) == 0.8)
        #expect(PanelSettingsModel(store: store()).settings.brightness.activeAtNight == 0.05)
        cleanUp()
    }

    /// A drag moves the screen, not the Settings page: only letting go is a
    /// change of settings, already saved when the screen looks.
    @Test func draggingABrightnessSliderRedrawsNothing() {
        let model = PanelSettingsModel(store: store())
        var redraws = 0
        var screen: [Double] = []
        let watch = [
            model.objectWillChange.sink { redraws += 1 },
            model.previewChanged.sink { screen.append(model.brightness(for: .active, isNight: false)) },
        ]
        defer { watch.forEach { $0.cancel() } }

        model.preview(.active, at: 0.5)
        model.preview(.active, at: 0.6)
        #expect(redraws == 0)
        model.commitPreview()
        #expect(redraws == 1)
        #expect(screen == [0.5, 0.6, 0.6])
        cleanUp()
    }
}

@MainActor
struct DisplaySettingsWiringTests {
    @Test(.tags(.good)) func changedTimeoutsApplyWithoutARestart() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        var time = Date(timeIntervalSince1970: 1_796_731_200)  // 12:00 UTC
        let model = DisplayModel(calendar: calendar, now: { time })
        model.send(.touch)

        var settings = PanelSettings.defaults
        settings.lockTimeout = 30
        model.apply(settings.display)
        time += 30
        model.send(.tick)

        #expect(model.state == .ambient)
    }

    @Test(.tags(.good)) func nightHoursChangedInSettingsDoNotCloseIt() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        var time = Date(timeIntervalSince1970: 1_796_731_200)  // 12:00 UTC
        let model = DisplayModel(calendar: calendar, now: { time })
        model.send(.touch)

        var settings = PanelSettings.defaults
        settings.nightHours = NightHours(start: .init(hour: 11), end: .init(hour: 13))
        model.apply(settings.display)
        #expect(model.state == .active)

        time += 900
        model.send(.tick)
        #expect(model.state == .night)
    }

    /// Presence comes from its own switches and the camera permission; saving
    /// other settings must not turn it back on.
    @Test func savedSettingsKeepThePresenceSwitch() {
        let model = DisplayModel()
        model.setPresence(.off)
        var settings = PanelSettings.defaults
        settings.lockTimeout = 30
        model.apply(settings.display)
        #expect(model.presence == .off)
    }
}
