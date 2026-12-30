import Foundation
import Testing
@testable import HestiaKit

struct PresenceIntervalTests {
    @Test func samplesEveryFewSecondsOnTheScreensaver() {
        #expect(PresencePolicy().interval(in: .ambient) == 3)
    }

    @Test func cameraIsOffWhileThePanelIsUnlocked() {
        let policy = PresencePolicy(settings: .init(atNight: true))
        #expect(policy.interval(in: .glance) == nil)
        #expect(policy.interval(in: .active) == nil)
    }

    @Test func cameraIsOffAtNightByDefault() {
        #expect(PresencePolicy().interval(in: .night) == nil)
    }

    @Test func samplesAtNightWhenTheSettingAllowsIt() {
        let policy = PresencePolicy(settings: .init(atNight: true))
        #expect(policy.interval(in: .night) == 3)
    }

    @Test func cameraIsOffInEveryStateWhenPresenceIsTurnedOff() {
        let policy = PresencePolicy(settings: .init(enabled: false, atNight: true))
        for state in DisplayState.allCases {
            #expect(policy.interval(in: state) == nil)
        }
    }

    @Test func aDarkRoomIsSampledLessOften() {
        var policy = PresencePolicy()
        _ = policy.record(.tooDark, at: at(12))
        #expect(policy.interval(in: .ambient) == 10)
        _ = policy.record(.nobody, at: at(12, 0, 15))
        #expect(policy.interval(in: .ambient) == 3)
    }
}

struct PresenceDarknessTests {
    @Test func framesBelowTheThresholdAreTooDark() {
        let policy = PresencePolicy()
        #expect(policy.isTooDark(brightness: 0.02))
        #expect(!policy.isTooDark(brightness: 0.3))
    }

    @Test func aDarkFrameCountsAsNobody() {
        var policy = PresencePolicy()
        _ = policy.record(.person, at: at(12))
        _ = policy.record(.tooDark, at: at(12, 0, 5))
        #expect(policy.record(.tooDark, at: at(12, 0, 10)) == .changed(personSeen: false))
    }
}

struct PresenceDebounceTests {
    @Test func oneFrameWithAPersonIsEnough() {
        var policy = PresencePolicy()
        #expect(policy.record(.person, at: at(12)) == .changed(personSeen: true))
    }

    @Test func nobodyNeedsTwoMissesInARow() {
        var policy = PresencePolicy()
        _ = policy.record(.person, at: at(12))
        #expect(policy.record(.nobody, at: at(12, 0, 5)) == .unchanged)
        #expect(policy.record(.nobody, at: at(12, 0, 10)) == .changed(personSeen: false))
    }

    @Test func aHitBetweenMissesStartsTheCountAgain() {
        var policy = PresencePolicy()
        _ = policy.record(.person, at: at(12))
        _ = policy.record(.nobody, at: at(12, 0, 5))
        #expect(policy.record(.person, at: at(12, 0, 10)) == .unchanged)
        #expect(policy.record(.nobody, at: at(12, 0, 15)) == .unchanged)
    }

    @Test func nobodyAtTheStartChangesNothing() {
        var policy = PresencePolicy()
        #expect(policy.record(.nobody, at: at(12)) == .unchanged)
        #expect(policy.record(.nobody, at: at(12, 0, 5)) == .unchanged)
    }
}

struct PresenceBrightnessGuardTests {
    @Test func ignoresFramesTakenRightAfterABrightnessChange() {
        var policy = PresencePolicy()
        policy.brightnessChanged(at: at(12))
        #expect(policy.record(.person, at: at(12, 0, 2)) == .ignored)
        // Nobody had been seen yet: the next person is news.
        #expect(policy.record(.person, at: at(12, 0, 3)) == .changed(personSeen: true))
    }

    @Test func ignoredFramesDoNotCountAsMisses() {
        var policy = PresencePolicy()
        _ = policy.record(.person, at: at(12))
        _ = policy.record(.nobody, at: at(12, 0, 5))
        policy.brightnessChanged(at: at(12, 0, 6))
        #expect(policy.record(.nobody, at: at(12, 0, 8)) == .ignored)
        // Still seen: a person now is no news.
        #expect(policy.record(.person, at: at(12, 0, 9)) == .unchanged)
    }

    @Test func acceptsFramesOnceTheGuardHasPassed() {
        var policy = PresencePolicy()
        policy.brightnessChanged(at: at(12))
        #expect(policy.record(.person, at: at(12, 0, 3)) == .changed(personSeen: true))
    }

    @Test func aFrameStartedInsideTheGuardIsIgnoredEvenIfDetectionEndsAfterIt() {
        var policy = PresencePolicy()
        policy.brightnessChanged(at: at(12))
        #expect(policy.record(.person, from: at(12, 0, 2), to: at(12, 0, 4)) == .ignored)
    }

    @Test func aBrightnessChangeDuringTheCaptureIgnoresTheFrame() {
        var policy = PresencePolicy()
        policy.brightnessChanged(at: at(12, 0, 1))
        #expect(policy.record(.person, from: at(12), to: at(12, 0, 2)) == .ignored)
    }

    @Test func aFrameFinishedBeforeTheChangeCounts() {
        var policy = PresencePolicy()
        policy.brightnessChanged(at: at(12))
        #expect(policy.record(.person, from: at(11, 59, 57), to: at(11, 59, 58)) == .changed(personSeen: true))
    }

    @Test func dimmingCannotWakeThePanelByItself() {
        // The self-wake loop: the panel dims, the camera sees the change, the panel
        // wakes and dims again. Here nobody is ever there, and frames around each
        // dimming are ignored, so nothing is ever reported.
        var policy = PresencePolicy()
        var reports: [PresenceDecision] = []
        for minute in 0..<10 {
            policy.brightnessChanged(at: at(12, minute))
            reports.append(policy.record(.person, at: at(12, minute, 1)))
            reports.append(policy.record(.nobody, at: at(12, minute, 30)))
        }
        #expect(!reports.contains(.changed(personSeen: true)))
    }
}

struct PresenceStopTests {
    @Test func stoppingForgetsAPersonSeen() {
        var policy = PresencePolicy()
        _ = policy.record(.person, at: at(12))
        #expect(policy.stop() == .changed(personSeen: false))
    }

    @Test func stoppingWithNobodySeenChangesNothing() {
        var policy = PresencePolicy()
        #expect(policy.stop() == .unchanged)
    }
}

/// Off because the panel is unlocked says nothing about the room (#135).
struct PresenceSuspendTests {
    @Test func theFirstResultAfterwardsIsGivenEvenIfItIsTheSame() {
        var policy = PresencePolicy()
        _ = policy.record(.person, at: at(12))
        policy.suspend()
        #expect(policy.record(.person, at: at(12, 20)) == .changed(personSeen: true))
    }

    @Test func anEmptyRoomAfterwardsStillNeedsTwoMisses() {
        var policy = PresencePolicy()
        _ = policy.record(.person, at: at(12))
        policy.suspend()
        #expect(policy.record(.nobody, at: at(12, 20)) == .unchanged)
        #expect(policy.record(.nobody, at: at(12, 20, 5)) == .changed(personSeen: false))
    }

    @Test func stoppingAfterwardsSaysNobody() {
        var policy = PresencePolicy()
        policy.suspend()
        #expect(policy.stop() == .changed(personSeen: false))
    }
}
