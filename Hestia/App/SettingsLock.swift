import Foundation
import HestiaKit

/// Where the settings PIN is kept: the Keychain in the app.
protocol PinStore {
    func load() throws -> String?
    func save(_ pin: String) throws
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
    private let now: () -> Date
    private var guardian = PinGuard()
    private var chosen: String?

    init(store: PinStore, now: @escaping () -> Date = { Date() }) {
        self.store = store
        self.now = now
        stage = Self.hasPin(store) ? .enter : .choose
    }

    func submit(_ entry: String) {
        message = nil
        switch stage {
        case .choose:
            guard PinRules.isValid(entry) else {
                message = "Use 4 to 8 digits."
                return
            }
            chosen = entry
            stage = .confirm
        case .confirm:
            defer { chosen = nil }
            guard entry == chosen else {
                stage = .choose
                message = "The PINs didn't match. Choose a PIN again."
                return
            }
            do {
                try store.save(entry)
                stage = .unlocked
                Log.app.notice("settings pin set")
            } catch {
                stage = .choose
                message = "Couldn't save the PIN on this iPad. Try again."
            }
        case .enter:
            guard let pin = try? store.load() else {
                // The Keychain lost it: start over rather than lock the owner out.
                stage = .choose
                return
            }
            switch guardian.check(entry, against: pin, now: now()) {
            case .accepted:
                stage = .unlocked
            case .wrong:
                message = "Wrong PIN."
                Log.app.notice("settings pin wrong")
            case .lockedOut(let until):
                let minutes = max(1, Int((until.timeIntervalSince(now()) / 60).rounded(.up)))
                message = "Too many wrong PINs. Try again in \(minutes) minute\(minutes == 1 ? "" : "s")."
                Log.app.notice("settings pin locked out")
            }
        case .unlocked:
            break
        }
    }

    /// Settings closed: the next visitor needs the PIN again.
    func relock() {
        chosen = nil
        message = nil
        stage = Self.hasPin(store) ? .enter : .choose
    }

    private static func hasPin(_ store: PinStore) -> Bool {
        (try? store.load()).flatMap { $0 } != nil
    }
}
