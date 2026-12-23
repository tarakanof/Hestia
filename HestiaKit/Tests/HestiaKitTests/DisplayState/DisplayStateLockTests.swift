import Foundation
import Testing
@testable import HestiaKit

private func machine(at start: Date, _ settings: DisplaySettings = .init()) -> DisplayStateMachine {
    DisplayStateMachine(settings: settings, calendar: utc, now: start)
}

/// Unlocked (Glance and Active) lasts a set time from being unlocked or last
/// touched, whatever the camera saw (#135).
struct DisplayStateLockTests {
    @Test func theTimeIsAQuarterOfAnHourUnlessSet() {
        #expect(DisplaySettings().unlockTimeout == 900)
    }

    @Test func activeGoesStraightToTheScreensaver() {
        var m = machine(at: at(12))
        m.handle(.touch, at: at(12))
        m.handle(.tick, at: at(12, 14, 59))
        #expect(m.state == .active)
        m.handle(.tick, at: at(12, 15))
        #expect(m.state == .ambient)
    }

    @Test func glanceRunsOutWithThePersonStillThere() {
        var m = machine(at: at(12))
        m.handle(.presence(personSeen: true), at: at(12))
        m.handle(.tick, at: at(12, 14, 59))
        #expect(m.state == .glance)
        m.handle(.tick, at: at(12, 15))
        #expect(m.state == .ambient)
    }

    @Test func theCameraChangesNothingWhileUnlocked() {
        var m = machine(at: at(12))
        m.handle(.presence(personSeen: true), at: at(12))
        m.handle(.presence(personSeen: false), at: at(12, 1))
        m.handle(.presence(personSeen: true), at: at(12, 10))
        m.handle(.tick, at: at(12, 14, 59))
        #expect(m.state == .glance)
        m.handle(.tick, at: at(12, 15))
        // And what it said then doesn't unlock it again.
        #expect(m.state == .ambient)
    }

    @Test func aPersonSeenOnTheScreensaverAfterwardsUnlocksAgain() {
        var m = machine(at: at(12))
        m.handle(.presence(personSeen: true), at: at(12))
        m.handle(.tick, at: at(12, 15))
        m.handle(.presence(personSeen: true), at: at(12, 15, 2))
        #expect(m.state == .glance)
    }

    @Test func aTouchOnGlanceMakesItActiveAndStartsTheTimeAgain() {
        var m = machine(at: at(12))
        m.handle(.presence(personSeen: true), at: at(12))
        m.handle(.touch, at: at(12, 10))
        #expect(m.state == .active)
        m.handle(.tick, at: at(12, 24, 59))
        #expect(m.state == .active)
        m.handle(.tick, at: at(12, 25))
        #expect(m.state == .ambient)
    }

    @Test func atNightItGoesStraightBackToNight() {
        var m = machine(at: at(2), .init(presence: .dayAndNight))
        m.handle(.presence(personSeen: true), at: at(2))
        m.handle(.touch, at: at(2))
        m.handle(.tick, at: at(2, 15))
        #expect(m.state == .night)
        m.handle(.presence(personSeen: true), at: at(2, 15, 2))
        #expect(m.state == .glance)
        m.handle(.tick, at: at(2, 30, 1))
        #expect(m.state == .glance)
        m.handle(.tick, at: at(2, 30, 2))
        #expect(m.state == .night)
    }
}
