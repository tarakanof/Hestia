import Foundation
import HestiaKit

/// Changing the Settings PIN from inside Settings: the current PIN first (wrong
/// tries count towards the same lock as opening Settings), then the new one
/// twice. The PIN is never logged.
@MainActor
final class PinChange: ObservableObject {
    enum Stage: Equatable {
        case current
        case new
        case confirm
        case done
    }

    @Published private(set) var stage: Stage = .current
    @Published private(set) var message: String?

    private let store: PinStore
    private let attempts: PinAttemptStore
    private let now: () -> Date
    private var chosen: String?

    init(store: PinStore, attempts: PinAttemptStore, now: @escaping () -> Date = { Date() }) {
        self.store = store
        self.attempts = attempts
        self.now = now
    }

    func submit(_ entry: String) {
        message = nil
        switch stage {
        case .current:
            let pin: String?
            do {
                pin = try store.load()
            } catch {
                message = "Couldn't read the PIN on this iPad. Try again in a moment."
                return
            }
            guard let pin else {
                // No PIN to change: Settings asks to choose one when it opens next.
                message = "Couldn't read the PIN on this iPad. Try again in a moment."
                return
            }
            var guardian = attempts.load() ?? PinGuard()
            let result = guardian.check(entry, against: pin, now: now())
            attempts.save(guardian)
            switch result {
            case .accepted:
                stage = .new
            case .wrong:
                message = "Wrong PIN."
                Log.app.notice("settings pin wrong")
            case .lockedOut(let until):
                message = SettingsLock.lockedOutMessage(until: until, now: now())
                Log.app.notice("settings pin locked out")
            }
        case .new:
            guard PinRules.isValid(entry) else {
                message = "Use 4 to 8 digits."
                return
            }
            chosen = entry
            stage = .confirm
        case .confirm:
            defer { chosen = nil }
            guard entry == chosen else {
                stage = .new
                message = "The PINs didn't match. Choose a PIN again."
                return
            }
            do {
                try store.replace(entry)
                stage = .done
                Log.app.notice("settings pin changed")
            } catch {
                stage = .new
                message = "Couldn't save the PIN on this iPad. Try again."
            }
        case .done:
            break
        }
    }
}

/// The way back from a forgotten PIN: delete Hestia and install it again.
///
/// The Keychain keeps the PIN when Hestia is deleted, but UserDefaults go
/// with the app. So the first launch with empty UserDefaults removes the PIN
/// and Settings asks for a new one. On a supervised iPad in Single App Mode
/// only the Mac that supervises it can delete and reinstall Hestia, so this is
/// no way in for someone at the panel. Decision: the settings design note
/// (`2026-12-09-settings-design.md` in the vault).
enum PinRecovery {
    /// Set on the first launch of an install.
    static let installedKey = "install.seen"

    static func atLaunch(store: PinStore, defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: installedKey) else { return }
        // The Keychain and UserDefaults unlock together, after the first unlock
        // of the iPad: a locked Keychain means UserDefaults may read empty too.
        let pin: String?
        do {
            pin = try store.load()
        } catch {
            return
        }
        // A build from before this rule leaves the wrong-try count behind once
        // the PIN has been used: that is an update, not a fresh install.
        if pin != nil, defaults.object(forKey: DefaultsPinAttempts.key) == nil {
            do {
                try store.delete()
                Log.app.notice("settings pin cleared: fresh install")
            } catch {
                Log.app.error("settings pin not cleared: keychain error")
                return
            }
        }
        defaults.set(true, forKey: installedKey)
    }
}
