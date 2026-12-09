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

    @Test func reloadChangesNothingYet() {
        let (display, control, _) = rig()
        control.apply(.reload, to: display)
        #expect(display.state == .ambient)
        #expect(control.banner == nil)
    }
}
