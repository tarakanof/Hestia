import Foundation
import HestiaKit
import Testing
@testable import Hestia

final class PinVault: PinStore {
    var pin: String?
    var failsToSave = false
    var failsToRead = false
    var failsToDelete = false
    struct Refused: Error {}
    func load() throws -> String? {
        if failsToRead { throw Refused() }
        return pin
    }
    func create(_ pin: String) throws {
        if failsToSave || self.pin != nil { throw Refused() }
        self.pin = pin
    }
    func replace(_ pin: String) throws {
        if failsToSave { throw Refused() }
        self.pin = pin
    }
    func delete() throws {
        if failsToDelete { throw Refused() }
        pin = nil
    }
}

/// Wrong-try state that outlives one SettingsLock, like UserDefaults does.
final class Attempts: PinAttemptStore {
    var saved: PinGuard?
    func load() -> PinGuard? { saved }
    func save(_ guardian: PinGuard) { saved = guardian }
}

@MainActor
struct SettingsLockTests {
    private let vault = PinVault()
    private let attempts = Attempts()
    private var time = Date(timeIntervalSince1970: 1_000_000)

    private func lock() -> SettingsLock {
        let clock = time
        return SettingsLock(store: vault, attempts: attempts, now: { clock })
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

    @Test func staysLockedAfterARelaunch() {
        vault.pin = "4829"
        let first = lock()
        for _ in 1...5 { first.submit("0000") }

        let relaunched = lock()
        relaunched.submit("4829")

        #expect(relaunched.stage == .enter)
        #expect(relaunched.message == "Too many wrong PINs. Try again in 1 minute.")
    }

    @Test func neverOffersANewPinWhenTheKeychainCannotBeRead() {
        // Before the first unlock after a restart, the Keychain can't be read.
        vault.pin = "4829"
        vault.failsToRead = true
        let lock = lock()
        #expect(lock.stage == .enter)

        lock.submit("1111")

        #expect(lock.stage == .enter)
        #expect(lock.message == "Couldn't read the PIN on this iPad. Try again in a moment.")
        vault.failsToRead = false
        lock.submit("4829")
        #expect(lock.stage == .unlocked)
    }

    @Test func neverReplacesAPinThatAppearedMeanwhile() {
        let lock = lock()
        lock.submit("1111")
        vault.pin = "4829"
        lock.submit("1111")

        #expect(lock.stage != .unlocked)
        #expect(vault.pin == "4829")
    }

    @Test func locksAgainWhenSettingsClose() {
        vault.pin = "4829"
        let lock = lock()
        lock.submit("4829")

        lock.relock()

        #expect(lock.stage == .enter)
    }
}
