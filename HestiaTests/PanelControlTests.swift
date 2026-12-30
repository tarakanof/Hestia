import Foundation
import HestiaKit
import Testing
@testable import Hestia

/// Commands from Home Assistant (#21) and what they do to the panel.
@MainActor
struct PanelControlTests {
    private var time = Date(timeIntervalSince1970: 1_796_731_200)  // 2026-12-08 12:00 UTC
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private final class Clock {
        var now: Date
        init(_ now: Date) { self.now = now }
    }

    private func rig(at date: Date? = nil) -> (DisplayModel, PanelControl, Clock) {
        let clock = Clock(date ?? time)
        let display = DisplayModel(calendar: calendar, now: { clock.now }, onChange: { _ in })
        return (display, PanelControl(now: { clock.now }), clock)
    }

    @Test func wakeOpensActiveOnTheScreenAsked() {
        let (display, control, _) = rig()
        control.apply(.wake(.weather), to: display)
        #expect(display.state == .active)
        #expect(display.screen == .weather)
    }

    @Test func wakeWithoutAScreenShowsToday() {
        let (display, control, _) = rig()
        control.apply(.wake(nil), to: display)
        #expect(display.state == .active)
        #expect(display.screen == .today)
    }

    @Test func sleepEndsActive() {
        let (display, control, _) = rig()
        display.send(.touch)
        control.apply(.sleep, to: display)
        #expect(display.state == .ambient)
    }

    @Test func nightAndDay() {
        let (display, control, _) = rig()
        control.apply(.night, to: display)
        #expect(display.state == .night)
        control.apply(.day, to: display)
        #expect(display.state == .ambient)
    }

    /// A touch wakes Night, but it is still night: the panel stays dim.
    @Test func aTouchAtNightLeavesItNight() {
        let (display, control, clock) = rig()
        #expect(!display.isNight)
        control.apply(.night, to: display)
        display.send(.touch)
        #expect(display.state == .active)
        #expect(display.isNight)
        control.apply(.day, to: display)
        #expect(display.state == .active)
        #expect(!display.isNight)
        clock.now += 11 * 3600 // 23:00
        display.send(.tick)
        #expect(display.isNight)
    }

    @Test func aPanelInUseSeesNightHoursEnd() {
        let (display, _, clock) = rig(at: time + 18 * 3600 + 3590) // 06:59:50
        display.send(.touch)
        #expect(display.isNight)
        clock.now += 10
        display.send(.tick)
        #expect(display.state == .active)
        #expect(!display.isNight)
    }

    @Test func changedNightHoursMakeAPanelInUseNight() {
        let (display, _, _) = rig()
        display.send(.touch)
        var settings = PanelSettings.defaults
        settings.nightHours = NightHours(start: .init(hour: 11, minute: 0), end: .init(hour: 13, minute: 0))
        display.apply(settings.display)
        #expect(display.state == .active)
        #expect(display.isNight)
    }

    @Test func brightnessHoldsUntilTheStateChanges() {
        let (display, control, _) = rig()
        control.apply(.brightness(0.4), to: display)
        #expect(control.brightness == 0.4)
        #expect(display.state == .ambient)
        control.displayChanged()
        #expect(control.brightness == nil)
    }

    @Test func bannerShowsForThirtySeconds() {
        let (display, control, clock) = rig()
        control.apply(.banner(title: "Kitchen", message: "Dinner is ready"), to: display)
        #expect(control.banner?.title == "Kitchen")
        #expect(control.banner?.message == "Dinner is ready")
        #expect(display.state == .ambient)
        clock.now += 29
        control.tick()
        #expect(control.banner != nil)
        clock.now += 1
        control.tick()
        #expect(control.banner == nil)
    }

    @Test func aNewBannerReplacesTheOldOne() {
        let (display, control, _) = rig()
        control.apply(.banner(title: nil, message: "One"), to: display)
        control.apply(.banner(title: nil, message: "Two"), to: display)
        #expect(control.banner?.message == "Two")
        control.dismissBanner()
        #expect(control.banner == nil)
    }

    /// The banner goes after 30 s; the card stays on Home until Done (#90).
    @Test func aMessageStaysOnHomeUntilDone() {
        let (display, control, clock) = rig()
        control.apply(.banner(title: "Kitchen", message: "Dinner is ready"), to: display)
        clock.now += 60
        control.tick()
        #expect(control.banner == nil)
        #expect(control.messages.all.map(\.message) == ["Dinner is ready"])
        control.dismissMessage(control.messages.all[0].id)
        #expect(control.messages.all.isEmpty)
    }

    @Test func clearTakesTheTaggedMessageAndItsBannerAway() {
        let (display, control, _) = rig()
        control.apply(.banner(title: nil, message: "Washing done", tag: nil), to: display)
        control.apply(.banner(title: nil, message: "Bins out", tag: "bins"), to: display)
        control.apply(.clear(tag: "bins"), to: display)
        #expect(control.banner == nil)
        #expect(control.messages.all.map(\.message) == ["Washing done"])
    }

    /// Signed out or in elsewhere: the old HA's messages go (#90 review).
    @Test func aSignInChangeClearsTheMessages() {
        let (display, control, _) = rig()
        control.apply(.banner(title: nil, message: "Door code 1234", tag: "door"), to: display)
        control.signInChanged()
        #expect(control.messages.all.isEmpty)
        #expect(control.banner == nil)
    }

    @Test func reloadIsForTheDashboard() {
        let (display, control, _) = rig()
        var reloads = 0
        control.apply(.reload, to: display) { reloads += 1 }
        #expect(reloads == 1)
        #expect(display.state == .ambient)
        #expect(control.banner == nil)
    }

    @Test func onlyABrightnessSavedInSettingsReplacesHomeAssistants() {
        let (display, control, _) = rig()
        control.apply(.brightness(0.2), to: display)
        let old = PanelSettings.defaults
        var new = old
        new.lockTimeout = 60
        control.settingsChanged(from: old, to: new)
        #expect(control.brightness == 0.2)

        new.brightness.active = 0.35
        control.settingsChanged(from: old, to: new)
        #expect(control.brightness == nil)
    }
}
