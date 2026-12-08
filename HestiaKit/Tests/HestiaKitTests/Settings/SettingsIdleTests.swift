import Foundation
import Testing
@testable import HestiaKit

struct SettingsIdleTests {
    private let opened = Date(timeIntervalSince1970: 1_000_000)

    @Test func keepsThePanelAwakeWhileSomeoneUsesSettings() {
        var idle = SettingsIdle(openedAt: opened)
        #expect(idle.decide(now: opened + 200) == .keepAwake)

        idle.activity(at: opened + 250)  // typing an address
        #expect(idle.decide(now: opened + 500) == .keepAwake)
    }

    @Test func closesAfterFiveMinutesWithNothingDone() {
        var idle = SettingsIdle(openedAt: opened)
        idle.activity(at: opened + 60)

        #expect(idle.decide(now: opened + 60 + 299) == .keepAwake)
        #expect(idle.decide(now: opened + 60 + 300) == .close)
    }

    @Test func aSignInCountsAsActivityForUpToTenMinutes() {
        // HA's login page is another app's window: its touches never arrive.
        var idle = SettingsIdle(openedAt: opened)
        idle.signInStarted(at: opened + 10)

        #expect(idle.decide(now: opened + 10 + 599) == .keepAwake)
        #expect(idle.decide(now: opened + 10 + 600) == .close)
    }

    @Test func afterTheSignInTheFiveMinutesRunFromItsEnd() {
        var idle = SettingsIdle(openedAt: opened)
        idle.signInStarted(at: opened + 10)
        idle.signInEnded(at: opened + 100)

        #expect(idle.decide(now: opened + 100 + 299) == .keepAwake)
        #expect(idle.decide(now: opened + 100 + 300) == .close)
    }
}
