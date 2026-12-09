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

private final class Mark: InstallMark {
    var present = false
    var locked = false
    /// Stops the launch right before the Keychain mark is written.
    var cutBeforeSet = false
    func exists() throws -> Bool {
        if locked { throw PinVault.Refused() }
        return present
    }
    /// Runs as the Keychain mark is written.
    var onSet: () -> Void = {}
    func set() throws {
        if locked || cutBeforeSet { throw PinVault.Refused() }
        onSet()
        present = true
    }
}

/// The forgotten-PIN recovery: deleting Hestia and installing it again clears
/// the PIN (the Keychain outlives the app; UserDefaults don't).
@MainActor
final class PinRecoveryTests {
    private let vault = PinVault()
    private let mark = Mark()
    private var domains: [String] = []

    deinit {
        for name in domains { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
    }

    /// A new install's UserDefaults: empty.
    private func install() -> UserDefaults {
        let name = "hestia.tests.\(UUID().uuidString)"
        domains.append(name)
        return UserDefaults(suiteName: name)!
    }

    private func launch(_ defaults: UserDefaults) {
        PinRecovery.atLaunch(store: vault, mark: mark, defaults: defaults)
    }

    @Test func aReinstallClearsThePin() {
        launch(install())
        vault.pin = "4829"

        launch(install())

        #expect(vault.pin == nil)
    }

    @Test func laterLaunchesKeepThePin() {
        let defaults = install()
        launch(defaults)
        vault.pin = "4829"
        launch(defaults)
        #expect(vault.pin == "4829")
    }

    @Test func anUpdateFromABuildBeforeRecoveryKeepsThePin() {
        // That build left a PIN but no mark in the Keychain or UserDefaults.
        vault.pin = "4829"
        launch(install())
        #expect(vault.pin == "4829")
        #expect(mark.present)
    }

    @Test func writesTheUserDefaultsMarkBeforeTheKeychainMark() {
        // Hestia stopped between the two writes must not leave only the
        // Keychain mark: the next launch would take it for a reinstall.
        let defaults = install()
        var seenFirst = false
        mark.onSet = { seenFirst = defaults.bool(forKey: PinRecovery.installedKey) }
        launch(defaults)
        #expect(seenFirst)
    }

    @Test func aLaunchCutShortDuringAnUpdateNeverLooksLikeAReinstall() {
        vault.pin = "4829"
        let defaults = install()
        mark.cutBeforeSet = true
        launch(defaults)

        mark.cutBeforeSet = false
        launch(defaults)
        #expect(vault.pin == "4829")
        #expect(mark.present)

        // Recovery still works once both marks are there.
        launch(install())
        #expect(vault.pin == nil)
    }

    @Test func waitsWhileTheKeychainIsLocked() {
        // Before the first unlock after a restart, UserDefaults may read empty too.
        launch(install())
        vault.pin = "4829"
        let defaults = install()
        mark.locked = true
        launch(defaults)
        mark.locked = false
        #expect(vault.pin == "4829")

        launch(defaults)
        #expect(vault.pin == nil)
    }

    @Test func triesAgainWhenThePinCannotBeRemoved() {
        launch(install())
        vault.pin = "4829"
        let defaults = install()
        vault.failsToDelete = true
        launch(defaults)
        #expect(vault.pin == "4829")

        vault.failsToDelete = false
        launch(defaults)
        #expect(vault.pin == nil)
    }
}
