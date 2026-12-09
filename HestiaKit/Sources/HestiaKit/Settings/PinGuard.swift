import Foundation

/// What a settings PIN may be: 4 to 8 ASCII digits.
public enum PinRules {
    public static let lengths = 4...8

    public static func isValid(_ pin: String) -> Bool {
        lengths.contains(pin.count) && pin.allSatisfy { $0.isASCII && $0.isNumber }
    }
}

public enum PinCheck: Equatable, Sendable {
    case accepted
    case wrong
    /// Too many wrong tries: no PIN is checked until then.
    case lockedOut(until: Date)
}

/// Counts wrong PINs at the panel. Five tries, then a lock of one minute that
/// doubles with each further wrong try, up to 15 minutes. The app saves it
/// after every check, so relaunching Hestia doesn't reset the count.
public struct PinGuard: Codable, Equatable, Sendable {
    public static let freeTries = 5
    public static let firstLock: TimeInterval = 60
    public static let longestLock: TimeInterval = 15 * 60

    private var failures = 0
    private var lockedUntil: Date?

    public init() {}

    public mutating func check(_ entered: String, against pin: String, now: Date) -> PinCheck {
        if let lockedUntil, now < lockedUntil { return .lockedOut(until: lockedUntil) }
        if Self.same(entered, pin) {
            failures = 0
            lockedUntil = nil
            return .accepted
        }
        failures += 1
        guard failures >= Self.freeTries else { return .wrong }
        let doublings = failures - Self.freeTries
        let lock = min(Self.firstLock * pow(2, Double(min(doublings, 10))), Self.longestLock)
        let until = now.addingTimeInterval(lock)
        lockedUntil = until
        return .lockedOut(until: until)
    }

    /// Compares every byte, so timing doesn't tell how much matched.
    private static func same(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        return zip(x, y).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }
}
