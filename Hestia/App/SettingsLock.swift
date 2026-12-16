import Foundation
import HestiaKit

/// Where the settings PIN is kept: the Keychain in the app.
protocol PinStore {
    /// Nil only when there is no PIN; throws when it can't be read.
    func load() throws -> String?
    /// Stores a new PIN; fails when one already exists, so it never replaces it.
    func create(_ pin: String) throws
    /// Replaces the PIN, after the current one was entered (`PinChange`).
    func replace(_ pin: String) throws
    /// Removes the PIN (`PinRecovery`, after a fresh install).
    func delete() throws
}

/// Where the wrong-try count is kept between launches (not secret).
protocol PinAttemptStore {
    func load() -> PinGuard?
    func save(_ guardian: PinGuard)
}

/// The PIN in front of Settings: chosen on first open, asked for every time
/// after. The PIN is never logged.
@MainActor
final class SettingsLock: ObservableObject {
    enum Stage: Equatable {
        case choose
        case confirm
        case enter
        case unlocked
    }

    @Published private(set) var stage: Stage
    @Published private(set) var message: String?

    private let store: PinStore
    private let attempts: PinAttemptStore
    private let now: () -> Date
    private var chosen: String?

    init(store: PinStore, attempts: PinAttemptStore, now: @escaping () -> Date = { Date() }) {
        self.store = store
        self.attempts = attempts
        self.now = now
        stage = Self.startingStage(store)
    }

    func submit(_ entry: String) {
        message = nil
        switch stage {
        case .choose:
            guard PinRules.isValid(entry) else {
                message = String(localized: "Use 4 to 8 digits.", bundle: .app, locale: .app)
                return
            }
            chosen = entry
            stage = .confirm
        case .confirm:
            defer { chosen = nil }
            guard entry == chosen else {
                stage = .choose
                message = String(localized: "The PINs didn't match. Choose a PIN again.", bundle: .app, locale: .app)
                return
            }
            do {
                try store.create(entry)
                stage = .unlocked
                Log.app.notice("settings pin set")
            } catch {
                stage = Self.startingStage(store)
                message = String(localized: "Couldn't save the PIN on this iPad. Try again.", bundle: .app, locale: .app)
            }
        case .enter:
            let pin: String?
            do {
                pin = try store.load()
            } catch {
                // Fail closed: e.g. before the first unlock after a restart.
                message = String(localized: "Couldn't read the PIN on this iPad. Try again in a moment.", bundle: .app, locale: .app)
                return
            }
            guard let pin else {
                stage = .choose
                return
            }
            var guardian = attempts.load() ?? PinGuard()
            let result = guardian.check(entry, against: pin, now: now())
            attempts.save(guardian)
            switch result {
            case .accepted:
                stage = .unlocked
                Log.app.notice("settings unlocked")
            case .wrong:
                message = String(localized: "Wrong PIN.", bundle: .app, locale: .app)
                Log.app.notice("settings pin wrong")
            case .lockedOut(let until):
                message = Self.lockedOutMessage(until: until, now: now())
                Log.app.notice("settings pin locked out")
            }
        case .unlocked:
            break
        }
    }

    /// A PIN change that checks against, and writes to, the same store.
    func makePinChange() -> PinChange {
        PinChange(store: store, attempts: attempts, now: now)
    }

    /// Settings closed: the next visitor needs the PIN again.
    func relock() {
        chosen = nil
        message = nil
        stage = Self.startingStage(store)
    }

    static func lockedOutMessage(until: Date, now: Date) -> String {
        let minutes = max(1, Int((until.timeIntervalSince(now) / 60).rounded(.up)))
        return String(localized: "Too many wrong PINs. Try again in \(minutes) minutes.", bundle: .app, locale: .app)
    }

    /// Choosing a PIN only when there certainly is none; a read error asks
    /// for the PIN, so nobody can set a new one over the owner's.
    private static func startingStage(_ store: PinStore) -> Stage {
        do {
            return try store.load() == nil ? .choose : .enter
        } catch {
            return .enter
        }
    }
}
