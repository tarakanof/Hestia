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
                message = String(localized: "Couldn't read the PIN on this iPad. Try again in a moment.", bundle: .app, locale: .app)
                return
            }
            guard let pin else {
                // No PIN to change: Settings asks to choose one when it opens next.
                message = String(localized: "Couldn't read the PIN on this iPad. Try again in a moment.", bundle: .app, locale: .app)
                return
            }
            var guardian = attempts.load() ?? PinGuard()
            let result = guardian.check(entry, against: pin, now: now())
            attempts.save(guardian)
            switch result {
            case .accepted:
                stage = .new
            case .wrong:
                message = String(localized: "Wrong PIN.", bundle: .app, locale: .app)
                Log.app.notice("settings pin wrong")
            case .lockedOut(let until):
                message = SettingsLock.lockedOutMessage(until: until, now: now())
                Log.app.notice("settings pin locked out")
            }
        case .new:
            guard PinRules.isValid(entry) else {
                message = String(localized: "Use 4 to 8 digits.", bundle: .app, locale: .app)
                return
            }
            chosen = entry
            stage = .confirm
        case .confirm:
            defer { chosen = nil }
            guard entry == chosen else {
                stage = .new
                message = String(localized: "The PINs didn't match. Choose a PIN again.", bundle: .app, locale: .app)
                return
            }
            do {
                try store.replace(entry)
                stage = .done
                Log.app.notice("settings pin changed")
            } catch {
                stage = .new
                message = String(localized: "Couldn't save the PIN on this iPad. Try again.", bundle: .app, locale: .app)
            }
        case .done:
            break
        }
    }
}

/// A mark in the Keychain that Hestia ran on this iPad. Unlike UserDefaults,
/// the Keychain outlives deleting the app.
protocol InstallMark {
    /// Throws when the Keychain can't be read (before the first unlock).
    func exists() throws -> Bool
    func set() throws
}

/// The way back from a forgotten PIN: delete Hestia and install it again.
///
/// Hestia keeps two marks: `install.seen` in UserDefaults and `InstallMark` in
/// the Keychain. Deleting Hestia removes the first and keeps the second, so a
/// launch that finds only the Keychain mark is a reinstall: it removes the PIN,
/// and Settings asks for a new one. Without the Keychain mark (a first install,
/// or an update from a build before this rule) the PIN is kept: when in doubt,
/// keep it. The UserDefaults mark is always written first, so a launch cut
/// short between the two writes leaves "seen, not marked", which the next
/// launch completes; it never looks like a reinstall.
///
/// On a supervised iPad in Single App Mode only the Mac that supervises it can
/// delete and reinstall Hestia, so this is no way in for someone at the panel.
/// Decision: the settings design note (`2026-12-09-settings-design.md` in the vault).
enum PinRecovery {
    static let installedKey = "install.seen"

    static func atLaunch(store: PinStore, mark: InstallMark, defaults: UserDefaults = .standard) {
        let seen = defaults.bool(forKey: installedKey)
        // The Keychain and UserDefaults unlock together, after the first unlock
        // of the iPad: a locked Keychain means UserDefaults may read empty too.
        let marked: Bool
        do {
            marked = try mark.exists()
        } catch {
            return
        }
        do {
            switch (seen, marked) {
            case (true, true):
                return
            case (false, true):
                // Reinstalled: Hestia ran here before, its UserDefaults are gone.
                if try store.load() != nil {
                    try store.delete()
                    Log.app.notice("settings pin cleared: reinstalled")
                }
                defaults.set(true, forKey: installedKey)
            case (false, false):
                defaults.set(true, forKey: installedKey)
                try mark.set()
            case (true, false):
                try mark.set()
            }
        } catch {
            Log.app.error("install check: keychain error")
        }
    }
}
