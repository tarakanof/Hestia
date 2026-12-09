import Foundation
import Testing
@testable import HestiaKit

private func machine(at start: Date) -> DisplayStateMachine {
    DisplayStateMachine(settings: .init(), calendar: utc, now: start)
}

struct DisplayStateStartTests {
    @Test func startsAmbientByDay() {
        #expect(machine(at: at(12)).state == .ambient)
    }

    @Test func startsInNightDuringNightHours() {
        #expect(machine(at: at(2)).state == .night)
    }

    @Test func defaultTimeoutsAreTwoMinutes() {
        let settings = DisplaySettings()
        #expect(settings.personTimeout == 120)
        #expect(settings.touchTimeout == 120)
        #expect(settings.nightHours == .default)
    }
}

struct DisplayStateDayTests {
    @Test func personSeenTurnsAmbientIntoGlance() {
        var m = machine(at: at(12))
        m.handle(.presence(personSeen: true), at: at(12, 0, 1))
        #expect(m.state == .glance)
    }

    @Test func noPersonKeepsAmbient() {
        var m = machine(at: at(12))
        m.handle(.presence(personSeen: false), at: at(12, 0, 1))
        m.handle(.tick, at: at(12, 10))
        #expect(m.state == .ambient)
    }

    @Test func glanceStaysWhileThePersonIsThere() {
        var m = machine(at: at(12))
        m.handle(.presence(personSeen: true), at: at(12))
        m.handle(.tick, at: at(13))
        #expect(m.state == .glance)
    }

    @Test func glanceReturnsToAmbientTwoMinutesAfterThePersonLeaves() {
        var m = machine(at: at(12))
        m.handle(.presence(personSeen: true), at: at(12))
        m.handle(.presence(personSeen: false), at: at(12, 5))
        m.handle(.tick, at: at(12, 6, 59))
        #expect(m.state == .glance)
        m.handle(.tick, at: at(12, 7))
        #expect(m.state == .ambient)
    }

    @Test func repeatedMissesDoNotRestartTheCountdown() {
        var m = machine(at: at(12))
        m.handle(.presence(personSeen: true), at: at(12))
        m.handle(.presence(personSeen: false), at: at(12, 1))
        m.handle(.presence(personSeen: false), at: at(12, 2))
        m.handle(.tick, at: at(12, 3))
        #expect(m.state == .ambient)
    }

    @Test func seeingThePersonAgainRestartsTheCountdown() {
        var m = machine(at: at(12))
        m.handle(.presence(personSeen: true), at: at(12))
        m.handle(.presence(personSeen: false), at: at(12, 1))
        m.handle(.presence(personSeen: true), at: at(12, 2))
        m.handle(.presence(personSeen: false), at: at(12, 4))
        m.handle(.tick, at: at(12, 5, 59))
        #expect(m.state == .glance)
        m.handle(.tick, at: at(12, 6))
        #expect(m.state == .ambient)
    }

    @Test func touchOnAmbientGoesStraightToActive() {
        var m = machine(at: at(12))
        m.handle(.touch, at: at(12))
        #expect(m.state == .active)
    }

    @Test func touchOnGlanceGoesToActive() {
        var m = machine(at: at(12))
        m.handle(.presence(personSeen: true), at: at(12))
        m.handle(.touch, at: at(12, 1))
        #expect(m.state == .active)
    }

    @Test func presenceDoesNotLeaveActive() {
        var m = machine(at: at(12))
        m.handle(.touch, at: at(12))
        m.handle(.presence(personSeen: true), at: at(12, 0, 30))
        #expect(m.state == .active)
        m.handle(.presence(personSeen: false), at: at(12, 1))
        #expect(m.state == .active)
    }

    @Test func activeFallsBackToGlanceThenAmbientWithNobodySeen() {
        var m = machine(at: at(12))
        m.handle(.touch, at: at(12))
        m.handle(.tick, at: at(12, 1, 59))
        #expect(m.state == .active)
        m.handle(.tick, at: at(12, 2))
        #expect(m.state == .glance)
        m.handle(.tick, at: at(12, 3, 59))
        #expect(m.state == .glance)
        m.handle(.tick, at: at(12, 4))
        #expect(m.state == .ambient)
    }

    @Test func everyTouchRestartsTheActiveCountdown() {
        var m = machine(at: at(12))
        m.handle(.touch, at: at(12))
        m.handle(.touch, at: at(12, 1, 30))
        m.handle(.tick, at: at(12, 3, 29))
        #expect(m.state == .active)
        m.handle(.tick, at: at(12, 3, 30))
        #expect(m.state == .glance)
    }

    @Test func glanceAfterActiveStaysWhileThePersonIsThere() {
        var m = machine(at: at(12))
        m.handle(.presence(personSeen: true), at: at(12))
        m.handle(.touch, at: at(12))
        m.handle(.tick, at: at(12, 30))
        #expect(m.state == .glance)
    }

    @Test func aLateTickAppliesEveryTimeoutThatPassed() {
        var m = machine(at: at(12))
        m.handle(.touch, at: at(12))
        // The app was suspended: no ticks until much later.
        m.handle(.tick, at: at(15))
        #expect(m.state == .ambient)
    }

    @Test func aClockSetBackwardsDoesNotStretchTheTimeouts() {
        var m = machine(at: at(12))
        m.handle(.touch, at: at(12))
        m.handle(.tick, at: at(9))
        m.handle(.tick, at: at(9, 2))
        #expect(m.state == .glance)
        m.handle(.tick, at: at(8))
        m.handle(.tick, at: at(8, 2))
        #expect(m.state == .ambient)
    }

    @Test func customTimeoutsApply() {
        var m = DisplayStateMachine(
            settings: .init(personTimeout: 10, touchTimeout: 30), calendar: utc, now: at(12)
        )
        m.handle(.touch, at: at(12))
        m.handle(.tick, at: at(12, 0, 30))
        #expect(m.state == .glance)
        m.handle(.tick, at: at(12, 0, 40))
        #expect(m.state == .ambient)
    }
}

struct DisplayStateNightTests {
    @Test func ambientTurnsToNightWhenNightHoursStart() {
        var m = machine(at: at(22, 59))
        m.handle(.tick, at: at(23))
        #expect(m.state == .night)
    }

    @Test func glanceTurnsToNightWhenNightHoursStart() {
        var m = machine(at: at(22, 59))
        m.handle(.presence(personSeen: true), at: at(22, 59))
        m.handle(.tick, at: at(23))
        #expect(m.state == .night)
    }

    @Test func activeTurnsToNightWhenNightHoursStart() {
        var m = machine(at: at(22, 59))
        m.handle(.touch, at: at(22, 59, 59))
        m.handle(.tick, at: at(23))
        #expect(m.state == .night)
    }

    @Test func personSeenDoesNotWakeNight() {
        var m = machine(at: at(2))
        m.handle(.presence(personSeen: true), at: at(2, 1))
        m.handle(.tick, at: at(2, 2))
        #expect(m.state == .night)
    }

    @Test func touchWakesNightIntoActiveAndItReturnsToNight() {
        var m = machine(at: at(2))
        m.handle(.touch, at: at(2))
        #expect(m.state == .active)
        m.handle(.tick, at: at(2, 1, 59))
        #expect(m.state == .active)
        m.handle(.tick, at: at(2, 2))
        #expect(m.state == .night)
    }

    @Test func activeAtNightReturnsToNightEvenWithAPersonThere() {
        var m = machine(at: at(2))
        m.handle(.presence(personSeen: true), at: at(2))
        m.handle(.touch, at: at(2))
        m.handle(.tick, at: at(2, 2))
        #expect(m.state == .night)
    }

    @Test func aTouchRightAfterNightStartsStillWakes() {
        var m = machine(at: at(22, 59))
        m.handle(.touch, at: at(23, 0, 1))
        #expect(m.state == .active)
    }

    @Test func nightContinuesAcrossMidnight() {
        var m = machine(at: at(23, 30))
        m.handle(.tick, at: at(0, 30, day: 1))
        #expect(m.state == .night)
    }

    @Test func nightEndsInAmbient() {
        var m = machine(at: at(23, 30))
        m.handle(.tick, at: at(7, day: 1))
        #expect(m.state == .ambient)
    }

    @Test func nightEndsInGlanceWhenAPersonIsAlreadyThere() {
        var m = machine(at: at(6, 59))
        m.handle(.presence(personSeen: true), at: at(6, 59))
        m.handle(.tick, at: at(7))
        #expect(m.state == .glance)
    }

    @Test func activeAcrossTheEndOfNightFallsBackToGlance() {
        var m = machine(at: at(6, 59))
        m.handle(.touch, at: at(6, 59))
        m.handle(.tick, at: at(7))
        #expect(m.state == .active)
        m.handle(.tick, at: at(7, 1))
        #expect(m.state == .glance)
    }

    @Test func aTimeoutThatExpiredBeforeNightEndedLeadsToAmbient() {
        var m = machine(at: at(2))
        m.handle(.touch, at: at(2))
        // No ticks until the morning.
        m.handle(.tick, at: at(8))
        #expect(m.state == .ambient)
    }

    @Test func resumingDuringNightHoursShowsNight() {
        var m = machine(at: at(12))
        m.handle(.touch, at: at(12))
        m.handle(.tick, at: at(2, day: 1))
        #expect(m.state == .night)
    }

    @Test func changedNightHoursApplyOnTheNextInput() {
        var m = machine(at: at(12))
        m.settings.nightHours = NightHours(start: .init(hour: 11), end: .init(hour: 13))
        m.handle(.tick, at: at(12, 0, 1))
        #expect(m.state == .night)
        m.settings.nightHours = .default
        m.handle(.tick, at: at(12, 0, 2))
        #expect(m.state == .ambient)
    }
}

/// Settings changed from the Settings sheet, which is open in Active.
struct DisplayStateSettingsChangeTests {
    @Test func nightHoursChangedInActiveWaitForTheTouchTimeout() {
        var m = machine(at: at(21))
        m.handle(.touch, at: at(21))
        m.update(DisplaySettings(nightHours: NightHours(start: .init(hour: 20), end: .init(hour: 7))), at: at(21, 0, 30))
        m.handle(.tick, at: at(21, 1))
        #expect(m.state == .active)

        m.handle(.tick, at: at(21, 2, 30))
        #expect(m.state == .night)
    }

    @Test func nightHoursThatNowIncludeTheTimeDarkenAmbient() {
        var m = machine(at: at(21))
        m.update(DisplaySettings(nightHours: NightHours(start: .init(hour: 20), end: .init(hour: 7))), at: at(21))
        #expect(m.state == .night)
    }

    @Test func nightHoursMovedAwayEndNight() {
        var m = machine(at: at(23, 30))
        m.update(DisplaySettings(nightHours: NightHours(start: .init(hour: 0), end: .init(hour: 6))), at: at(23, 30))
        #expect(m.state == .ambient)
    }

    @Test func newNightHoursStillStartNightOnTime() {
        var m = machine(at: at(21))
        m.update(DisplaySettings(nightHours: NightHours(start: .init(hour: 22), end: .init(hour: 6))), at: at(21))
        m.handle(.tick, at: at(21, 59))
        #expect(m.state == .ambient)
        m.handle(.tick, at: at(22))
        #expect(m.state == .night)
    }

    @Test func homeAssistantsNightOutlastsASettingsChangeAndEndsWithTheNewHours() {
        var m = machine(at: at(20))
        m.handle(.startNight, at: at(20))
        m.update(DisplaySettings(nightHours: NightHours(start: .init(hour: 23), end: .init(hour: 6))), at: at(20, 1))
        #expect(m.state == .night)
        m.handle(.tick, at: at(5, 59, day: 1))
        #expect(m.state == .night)
        m.handle(.tick, at: at(6, day: 1))
        #expect(m.state == .ambient)
    }

    @Test func homeAssistantsDayEndsWhenNightHoursMoveAway() {
        var m = machine(at: at(23, 30))
        m.handle(.endNight, at: at(23, 30))
        #expect(m.state == .ambient)
        m.update(DisplaySettings(nightHours: NightHours(start: .init(hour: 0), end: .init(hour: 6))), at: at(23, 40))
        #expect(m.state == .ambient)
        // The new hours start Night on time: HA's day no longer holds it off.
        m.handle(.tick, at: at(0, day: 1))
        #expect(m.state == .night)
    }

    @Test func aShorterTouchTimeoutAppliesToTheRunningCountdown() {
        var m = machine(at: at(12))
        m.handle(.touch, at: at(12))
        m.update(DisplaySettings(personTimeout: 120, touchTimeout: 30), at: at(12, 0, 10))
        m.handle(.tick, at: at(12, 0, 30))
        #expect(m.state == .glance)
    }
}
