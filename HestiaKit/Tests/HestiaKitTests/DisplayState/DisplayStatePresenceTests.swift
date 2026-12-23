import Foundation
import Testing
@testable import HestiaKit

private func machine(at start: Date, _ settings: DisplaySettings) -> DisplayStateMachine {
    DisplayStateMachine(settings: settings, calendar: utc, now: start)
}

/// Presence off (turned off, camera denied or missing): touch only.
struct DisplayStateWithoutPresenceTests {
    private let off = DisplaySettings(presence: .off)

    @Test func presenceIsOnByDefault() {
        #expect(DisplaySettings().presence == .day)
    }

    @Test func activeFallsBackStraightToAmbient() {
        var m = machine(at: at(12), off)
        m.handle(.touch, at: at(12))
        m.handle(.tick, at: at(12, 15))
        #expect(m.state == .ambient)
    }

    @Test func aPersonSeenIsIgnored() {
        var m = machine(at: at(12), off)
        m.handle(.presence(personSeen: true), at: at(12))
        #expect(m.state == .ambient)
    }

    @Test func turningPresenceOffLeavesGlanceItsTime() {
        var m = machine(at: at(12), .init())
        m.handle(.presence(personSeen: true), at: at(12))
        m.settings.presence = .off
        m.handle(.tick, at: at(12, 14))
        #expect(m.state == .glance)
        m.handle(.tick, at: at(12, 15))
        #expect(m.state == .ambient)
    }
}

/// Presence that may wake Night (the owner's setting; off by default).
struct DisplayStateNightPresenceTests {
    private let dayAndNight = DisplaySettings(presence: .dayAndNight)

    @Test func aPersonSeenWakesNightIntoGlance() {
        var m = machine(at: at(2), dayAndNight)
        m.handle(.presence(personSeen: true), at: at(2, 1))
        #expect(m.state == .glance)
    }

    @Test func glanceAtNightReturnsToNightWhenItsTimeRunsOut() {
        var m = machine(at: at(2), dayAndNight)
        m.handle(.presence(personSeen: true), at: at(2))
        m.handle(.tick, at: at(2, 14, 59))
        #expect(m.state == .glance)
        m.handle(.tick, at: at(2, 15))
        #expect(m.state == .night)
    }

    @Test func nightStillStartsWithAPersonThereThenWakesWhenSeen() {
        var m = machine(at: at(22, 59), dayAndNight)
        m.handle(.presence(personSeen: true), at: at(22, 59))
        #expect(m.state == .glance)
        m.handle(.tick, at: at(23))
        #expect(m.state == .night)
        m.handle(.presence(personSeen: true), at: at(23, 0, 2))
        #expect(m.state == .glance)
    }
}
