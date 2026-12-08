import Foundation
import HestiaKit
import Testing
@testable import Hestia

private final class PinVault: PinStore {
    var pin: String?
    var failsToSave = false
    struct Refused: Error {}
    func load() throws -> String? { pin }
    func save(_ pin: String) throws {
        if failsToSave { throw Refused() }
        self.pin = pin
    }
}

@MainActor
struct SettingsLockTests {
    private let vault = PinVault()
    private var time = Date(timeIntervalSince1970: 1_000_000)

    private func lock() -> SettingsLock {
        let clock = time
        return SettingsLock(store: vault, now: { clock })
    }

    @Test func asksToChooseAPinTheFirstTime() {
        let lock = lock()
        #expect(lock.stage == .choose)

        lock.submit("4829")
        #expect(lock.stage == .confirm)

        lock.submit("4829")
        #expect(lock.stage == .unlocked)
        #expect(vault.pin == "4829")
    }

    @Test func startsOverWhenTheConfirmationDiffers() {
        let lock = lock()
        lock.submit("4829")
        lock.submit("4830")

        #expect(lock.stage == .choose)
        #expect(lock.message == "The PINs didn't match. Choose a PIN again.")
        #expect(vault.pin == nil)
    }

    @Test func refusesAPinThatIsTooShort() {
        let lock = lock()
        lock.submit("12")

        #expect(lock.stage == .choose)
        #expect(lock.message == "Use 4 to 8 digits.")
    }

    @Test func staysLockedWhenThePinCannotBeSaved() {
        vault.failsToSave = true
        let lock = lock()
        lock.submit("4829")
        lock.submit("4829")

        #expect(lock.stage == .choose)
        #expect(lock.message == "Couldn't save the PIN on this iPad. Try again.")
    }

    @Test func asksForThePinOnceOneIsSet() {
        vault.pin = "4829"
        let lock = lock()
        #expect(lock.stage == .enter)

        lock.submit("0000")
        #expect(lock.stage == .enter)
        #expect(lock.message == "Wrong PIN.")

        lock.submit("4829")
        #expect(lock.stage == .unlocked)
        #expect(lock.message == nil)
    }

    @Test func locksAfterTooManyWrongPins() {
        vault.pin = "4829"
        let lock = lock()
        for _ in 1...5 { lock.submit("0000") }

        #expect(lock.stage == .enter)
        #expect(lock.message == "Too many wrong PINs. Try again in 1 minute.")
        lock.submit("4829")
        #expect(lock.stage == .enter)
    }

    @Test func locksAgainWhenSettingsClose() {
        vault.pin = "4829"
        let lock = lock()
        lock.submit("4829")

        lock.relock()

        #expect(lock.stage == .enter)
    }
}
