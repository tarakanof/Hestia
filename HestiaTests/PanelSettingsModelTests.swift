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
        model.settings.activeTimeout = 300
        model.settings.nightHours = NightHours(start: .init(hour: 22), end: .init(hour: 6, minute: 30))

        let relaunched = PanelSettingsModel(store: store())
        #expect(relaunched.settings.activeTimeout == 300)
        #expect(relaunched.settings.nightHours == model.settings.nightHours)
        cleanUp()
    }

    @Test func countdownsSurviveARelaunch() {
        let model = PanelSettingsModel(store: store())
        model.settings.countdowns = [Countdown(title: "Trip", day: CountdownDay(year: 2027, month: 5, day: 9))]

        #expect(PanelSettingsModel(store: store()).settings.countdowns == model.settings.countdowns)
        cleanUp()
    }

    @Test func aBrightnessSliderPreviewsUntilItIsLetGo() {
        let model = PanelSettingsModel(store: store())
        #expect(model.brightness(for: .active) == 0.8)

        // Dragging the Night slider shows its level on the screen now…
        model.preview(.night, at: 0.1)
        #expect(model.brightness(for: .active) == 0.1)
        #expect(model.settings.brightness.night == DisplayBrightness.defaults.night)
        #expect(PanelSettingsModel(store: store()).settings.brightness.night == DisplayBrightness.defaults.night)

        // …and letting go keeps it for Night, and the screen goes back to Active's.
        model.commitPreview()
        #expect(model.brightness(for: .active) == 0.8)
        #expect(model.settings.brightness.night == 0.1)
        #expect(PanelSettingsModel(store: store()).settings.brightness.night == 0.1)
        cleanUp()
    }
}

@MainActor
struct DisplaySettingsWiringTests {
    @Test func changedTimeoutsApplyWithoutARestart() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        var time = Date(timeIntervalSince1970: 1_796_731_200)  // 12:00 UTC
        let model = DisplayModel(calendar: calendar, now: { time })
        model.send(.touch)

        var settings = PanelSettings.defaults
        settings.activeTimeout = 30
        model.apply(settings.display)
        time += 30
        model.send(.tick)

        #expect(model.state == .glance)
    }

    @Test func nightHoursChangedInSettingsDoNotCloseIt() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        var time = Date(timeIntervalSince1970: 1_796_731_200)  // 12:00 UTC
        let model = DisplayModel(calendar: calendar, now: { time })
        model.send(.touch)

        var settings = PanelSettings.defaults
        settings.nightHours = NightHours(start: .init(hour: 11), end: .init(hour: 13))
        model.apply(settings.display)
        #expect(model.state == .active)

        time += 120
        model.send(.tick)
        #expect(model.state == .night)
    }

    /// Presence comes from its own switches and the camera permission; saving
    /// other settings must not turn it back on.
    @Test func savedSettingsKeepThePresenceSwitch() {
        let model = DisplayModel()
        model.setPresence(.off)
        var settings = PanelSettings.defaults
        settings.activeTimeout = 30
        model.apply(settings.display)
        #expect(model.presence == .off)
    }
}
