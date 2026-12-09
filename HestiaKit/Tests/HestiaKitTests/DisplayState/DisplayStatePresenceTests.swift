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
        m.handle(.tick, at: at(12, 2))
        #expect(m.state == .ambient)
    }

    @Test func aPersonSeenIsIgnored() {
        var m = machine(at: at(12), off)
        m.handle(.presence(personSeen: true), at: at(12))
        #expect(m.state == .ambient)
    }

    @Test func turningPresenceOffEndsGlanceAfterTheTimeout() {
        var m = machine(at: at(12), .init())
        m.handle(.presence(personSeen: true), at: at(12))
        m.settings.presence = .off
        m.handle(.tick, at: at(12, 1))
        #expect(m.state == .glance)
        m.handle(.tick, at: at(12, 2))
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

    @Test func glanceAtNightReturnsToNightAfterThePersonLeaves() {
        var m = machine(at: at(2), dayAndNight)
        m.handle(.presence(personSeen: true), at: at(2))
        m.handle(.presence(personSeen: false), at: at(2, 1))
        m.handle(.tick, at: at(2, 2, 59))
        #expect(m.state == .glance)
        m.handle(.tick, at: at(2, 3))
        #expect(m.state == .night)
    }

    @Test func activeAtNightFallsBackToGlanceWhileThePersonIsThere() {
        var m = machine(at: at(2), dayAndNight)
        m.handle(.presence(personSeen: true), at: at(2))
        m.handle(.touch, at: at(2))
        m.handle(.tick, at: at(2, 2))
        #expect(m.state == .glance)
    }

    @Test func nightStillStartsWithAPersonThereThenWakes() {
        var m = machine(at: at(22, 59), dayAndNight)
        m.handle(.presence(personSeen: true), at: at(22, 59))
        #expect(m.state == .glance)
        m.handle(.presence(personSeen: false), at: at(22, 59, 30))
        m.handle(.tick, at: at(23))
        #expect(m.state == .night)
    }
}
