import Foundation
import HestiaKit
import Testing
@testable import Hestia

@MainActor
struct PinChangeTests {
    private let vault = PinVault()
    private let attempts = Attempts()
    private let time = Date(timeIntervalSince1970: 1_000_000)

    init() { vault.pin = "4829" }

    private func change() -> PinChange {
        let clock = time
        return PinChange(store: vault, attempts: attempts, now: { clock })
    }

    @Test func replacesThePinAfterTheCurrentOneAndTheNewOneTwice() {
        let change = change()
        #expect(change.stage == .current)

        change.submit("4829")
        #expect(change.stage == .new)
        change.submit("1357")
        #expect(change.stage == .confirm)
        change.submit("1357")

        #expect(change.stage == .done)
        #expect(vault.pin == "1357")
    }

    @Test func refusesAWrongCurrentPin() {
        let change = change()
        change.submit("0000")

        #expect(change.stage == .current)
        #expect(change.message == "Wrong PIN.")
        #expect(vault.pin == "4829")
    }

    @Test func wrongCurrentPinsCountTowardsTheLock() {
        let change = change()
        for _ in 1...5 { change.submit("0000") }

        #expect(change.message == "Too many wrong PINs. Try again in 1 minute.")
        // The same lock guards Settings itself.
        let lock = SettingsLock(store: vault, attempts: attempts, now: { time })
        lock.submit("4829")
        #expect(lock.stage == .enter)
    }

    @Test func refusesANewPinThatIsNotFourToEightDigits() {
        let change = change()
        change.submit("4829")
        change.submit("12a4")

        #expect(change.stage == .new)
        #expect(change.message == "Use 4 to 8 digits.")
    }

    @Test func startsTheNewPinOverWhenTheConfirmationDiffers() {
        let change = change()
        change.submit("4829")
        change.submit("1357")
        change.submit("1358")

        #expect(change.stage == .new)
        #expect(change.message == "The PINs didn't match. Choose a PIN again.")
        #expect(vault.pin == "4829")
    }

    @Test func keepsTheOldPinWhenTheNewOneCannotBeSaved() {
        vault.failsToSave = true
        let change = change()
        change.submit("4829")
        change.submit("1357")
        change.submit("1357")

        #expect(change.stage == .new)
        #expect(change.message == "Couldn't save the PIN on this iPad. Try again.")
        #expect(vault.pin == "4829")
    }

    @Test func failsClosedWhenTheCurrentPinCannotBeRead() {
        vault.failsToRead = true
        let change = change()
        change.submit("4829")

        #expect(change.stage == .current)
        #expect(change.message == "Couldn't read the PIN on this iPad. Try again in a moment.")
    }
}

/// The forgotten-PIN recovery: deleting Hestia and installing it again clears
/// the PIN (the Keychain outlives the app; UserDefaults don't).
@MainActor
struct PinRecoveryTests {
    private let vault = PinVault()
    private let scratch = "hestia.tests.\(UUID().uuidString)"
    private let defaults: UserDefaults

    init() { defaults = UserDefaults(suiteName: scratch)! }

    private func run() {
        PinRecovery.atLaunch(store: vault, defaults: defaults)
    }

    @Test func aFreshInstallClearsAPinLeftInTheKeychain() {
        vault.pin = "4829"
        run()
        #expect(vault.pin == nil)
        defaults.removePersistentDomain(forName: scratch)
    }

    @Test func laterLaunchesKeepThePin() {
        run()
        vault.pin = "4829"
        run()
        #expect(vault.pin == "4829")
        defaults.removePersistentDomain(forName: scratch)
    }

    @Test func anUpdateFromABuildBeforeRecoveryKeepsThePin() {
        // That build kept the wrong-try count in UserDefaults once the PIN was used.
        defaults.set(Data(), forKey: DefaultsPinAttempts.key)
        vault.pin = "4829"
        run()
        #expect(vault.pin == "4829")
        defaults.removePersistentDomain(forName: scratch)
    }

    @Test func waitsWhileTheKeychainIsLocked() {
        // Before the first unlock after a restart, UserDefaults may read empty too.
        vault.pin = "4829"
        vault.failsToRead = true
        run()
        vault.failsToRead = false
        #expect(vault.pin == "4829")

        run()
        #expect(vault.pin == nil)
        defaults.removePersistentDomain(forName: scratch)
    }

    @Test func triesAgainWhenThePinCannotBeRemoved() {
        vault.pin = "4829"
        vault.failsToDelete = true
        run()
        vault.failsToDelete = false
        run()
        #expect(vault.pin == nil)
        defaults.removePersistentDomain(forName: scratch)
    }
}
