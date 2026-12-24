import Foundation
import Testing
@testable import HestiaKit

/// Commands from Home Assistant (#21): wake, sleep, start and end Night.
struct DisplayCommandTests {
    private func machine(at start: Date) -> DisplayStateMachine {
        DisplayStateMachine(settings: .init(), calendar: utc, now: start)
    }

    @Test func wakeIsLikeATouch() {
        var m = machine(at: at(12))
        m.handle(.wake, at: at(12))
        #expect(m.state == .active)
        m.handle(.tick, at: at(12, 15))
        #expect(m.state == .ambient)
    }

    @Test func wakeLightsNightToo() {
        var m = machine(at: at(2))
        m.handle(.wake, at: at(2))
        #expect(m.state == .active)
        m.handle(.tick, at: at(2, 15))
        #expect(m.state == .night)
    }

    @Test func sleepEndsActive() {
        var m = machine(at: at(12))
        m.handle(.touch, at: at(12))
        m.handle(.sleep, at: at(12, 0, 30))
        #expect(m.state == .ambient)
    }

    @Test func sleepLocksUntilTheCameraSeesSomeoneAgain() {
        var m = machine(at: at(12))
        m.handle(.presence(personSeen: true), at: at(12))
        m.handle(.touch, at: at(12))
        m.handle(.sleep, at: at(12, 0, 30))
        #expect(m.state == .ambient)
        m.handle(.presence(personSeen: true), at: at(12, 0, 32))
        #expect(m.state == .glance)
    }

    @Test func sleepAtNightGoesBackToNight() {
        var m = machine(at: at(2))
        m.handle(.touch, at: at(2))
        m.handle(.sleep, at: at(2, 0, 30))
        #expect(m.state == .night)
    }

    @Test func startNightByDayHoldsUntilNightHoursEnd() {
        var m = machine(at: at(21))
        m.handle(.startNight, at: at(21))
        #expect(m.state == .night)
        m.handle(.tick, at: at(22))
        #expect(m.state == .night)
        // A touch wakes it; when Active ends it goes back to Night.
        m.handle(.touch, at: at(22))
        m.handle(.tick, at: at(22, 15))
        #expect(m.state == .night)
        // The panel ticks every second; these ticks stand for the night.
        m.handle(.tick, at: at(23, 30))
        m.handle(.tick, at: at(7, day: 1))
        #expect(m.state == .ambient)
        // Next night starts by the hours alone.
        m.handle(.tick, at: at(23, day: 1))
        #expect(m.state == .night)
    }

    @Test func startNightAfterNightHoursEndsTheNextMorning() {
        var m = machine(at: at(8))
        m.handle(.startNight, at: at(8))
        m.handle(.tick, at: at(23))
        m.handle(.tick, at: at(6, 59, day: 1))
        #expect(m.state == .night)
        m.handle(.tick, at: at(7, day: 1))
        #expect(m.state == .ambient)
    }

    /// No tick between the command and the morning: the app was suspended.
    @Test func startedNightEndsEvenWhenNoInputSawTheMorning() {
        var m = machine(at: at(20))
        m.handle(.startNight, at: at(20))
        m.handle(.tick, at: at(8, day: 1))
        #expect(m.state == .ambient)
        m.handle(.tick, at: at(12, day: 1))
        #expect(m.state == .ambient)
    }

    @Test func endedNightComesBackEvenWhenNoInputSawTheMorning() {
        var m = machine(at: at(2))
        m.handle(.endNight, at: at(2))
        m.handle(.tick, at: at(23, 30, day: 1))
        #expect(m.state == .night)
    }

    @Test func endNightDuringNightHoursHoldsUntilTheNextNight() {
        var m = machine(at: at(23, 30))
        m.handle(.endNight, at: at(23, 30))
        #expect(m.state == .ambient)
        m.handle(.touch, at: at(23, 31))
        m.handle(.tick, at: at(23, 46))
        #expect(m.state == .ambient)
        m.handle(.tick, at: at(6, day: 1))
        #expect(m.state == .ambient)
        m.handle(.tick, at: at(7, day: 1))
        m.handle(.tick, at: at(23, day: 1))
        #expect(m.state == .night)
    }

    @Test func endNightCancelsAStartedNight() {
        var m = machine(at: at(20))
        m.handle(.startNight, at: at(20))
        m.handle(.endNight, at: at(20, 5))
        #expect(m.state == .ambient)
        m.handle(.tick, at: at(23))
        #expect(m.state == .night)
    }

    @Test func endNightByDayChangesNothingTonight() {
        var m = machine(at: at(12))
        m.handle(.endNight, at: at(12))
        #expect(m.state == .ambient)
        m.handle(.tick, at: at(23))
        #expect(m.state == .night)
    }

    @Test func endNightWithSomeoneThereShowsGlance() {
        var m = machine(at: at(2))
        m.handle(.presence(personSeen: true), at: at(2))
        m.handle(.endNight, at: at(2, 1))
        #expect(m.state == .glance)
    }
}
