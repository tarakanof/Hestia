import Foundation

/// When an open Settings sheet closes (and so locks) by itself.
///
/// Hestia sees taps in its own window only; typing on the system keyboard and
/// HA's login page are other windows. So while Settings is open the panel's
/// touch timeout doesn't apply: Settings reports its own activity (taps, typed
/// text, a sign-in) and closes after five minutes without any, or ten minutes
/// into a sign-in that never comes back.
public struct SettingsIdle: Equatable, Sendable {
    public static let quiet: TimeInterval = 5 * 60
    public static let longestSignIn: TimeInterval = 10 * 60

    public enum Decision: Equatable, Sendable {
        case keepAwake
        case close
    }

    private var lastActivity: Date
    private var signInSince: Date?

    public init(openedAt: Date) {
        lastActivity = openedAt
    }

    public mutating func activity(at time: Date) {
        lastActivity = max(lastActivity, time)
    }

    public mutating func signInStarted(at time: Date) {
        signInSince = time
        activity(at: time)
    }

    public mutating func signInEnded(at time: Date) {
        signInSince = nil
        activity(at: time)
    }

    public func decide(now: Date) -> Decision {
        if let signInSince {
            return now.timeIntervalSince(signInSince) < Self.longestSignIn ? .keepAwake : .close
        }
        return now.timeIntervalSince(lastActivity) < Self.quiet ? .keepAwake : .close
    }
}
