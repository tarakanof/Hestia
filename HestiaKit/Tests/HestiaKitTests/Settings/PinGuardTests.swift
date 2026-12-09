import Foundation
import Testing
@testable import HestiaKit

struct PinRulesTests {
    @Test(arguments: ["1234", "00000000", "482913"])
    func acceptsFourToEightDigits(pin: String) {
        #expect(PinRules.isValid(pin))
    }

    @Test(arguments: ["", "123", "123456789", "12a4", "12 34", "١٢٣٤"])
    func refusesAnythingElse(pin: String) {
        #expect(!PinRules.isValid(pin))
    }
}

struct PinGuardTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    @Test func acceptsTheRightPin() {
        var guardian = PinGuard()
        #expect(guardian.check("1234", against: "1234", now: start) == .accepted)
    }

    @Test func allowsFiveTriesThenLocksForAMinute() {
        var guardian = PinGuard()
        for _ in 1...4 {
            #expect(guardian.check("0000", against: "1234", now: start) == .wrong)
        }
        #expect(guardian.check("0000", against: "1234", now: start) == .lockedOut(until: start + 60))
        // Even the right PIN waits out the lock.
        #expect(guardian.check("1234", against: "1234", now: start + 59) == .lockedOut(until: start + 60))
        #expect(guardian.check("1234", against: "1234", now: start + 60) == .accepted)
    }

    @Test func doublesTheLockForEachWrongTryAfterThatUpToFifteenMinutes() {
        var guardian = PinGuard()
        var now = start
        for _ in 1...5 { _ = guardian.check("0000", against: "1234", now: now) }
        var locks: [TimeInterval] = []
        for _ in 1...6 {
            now += 15 * 60
            if case .lockedOut(let until) = guardian.check("0000", against: "1234", now: now) {
                locks.append(until.timeIntervalSince(now))
            }
        }
        #expect(locks == [120, 240, 480, 900, 900, 900])
    }

    @Test func survivesBeingSavedAndRead() throws {
        var guardian = PinGuard()
        for _ in 1...5 { _ = guardian.check("0000", against: "1234", now: start) }

        var restored = try JSONDecoder().decode(PinGuard.self, from: JSONEncoder().encode(guardian))

        #expect(restored.check("1234", against: "1234", now: start + 30) == .lockedOut(until: start + 60))
    }

    @Test func theRightPinStartsCountingAgain() {
        var guardian = PinGuard()
        for _ in 1...4 { _ = guardian.check("0000", against: "1234", now: start) }
        _ = guardian.check("1234", against: "1234", now: start)

        for _ in 1...4 {
            #expect(guardian.check("0000", against: "1234", now: start) == .wrong)
        }
    }
}
