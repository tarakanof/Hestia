import Foundation

/// Computes the display state from inputs. It never reads a clock: every input
/// carries the time it happened.
public struct DisplayStateMachine: Sendable {
    public private(set) var state: DisplayState
    /// A change takes effect with the next input. Settings changed from the
    /// Settings sheet go through `update(_:at:)` instead.
    public var settings: DisplaySettings

    private let calendar: Calendar
    private var personPresent = false
    private var wasNightHours: Bool
    /// Start of the running timeout. In Active: the last touch. In Glance: the
    /// later of entering Glance and the person leaving.
    private var countdownStart: Date

    public init(settings: DisplaySettings, calendar: Calendar, now: Date) {
        self.settings = settings
        self.calendar = calendar
        wasNightHours = settings.nightHours.contains(now, calendar: calendar)
        state = wasNightHours ? .night : .ambient
        countdownStart = now
    }

    public mutating func handle(_ input: DisplayInput, at now: Date) {
        // First apply what time alone changed since the previous input.
        advance(to: now)
        switch input {
        case .tick:
            return
        case .touch:
            state = .active
            countdownStart = now
        case .presence(let personSeen):
            if state == .glance, personPresent, !personSeen {
                countdownStart = now
            }
            personPresent = personSeen
            advance(to: now)
        }
    }

    /// Applies settings changed while the panel runs. Night hours that now
    /// include the current time darken the panel at once, unless it is Active:
    /// someone is changing them right there, so Night waits for the touch
    /// timeout.
    public mutating func update(_ settings: DisplaySettings, at now: Date) {
        advance(to: now)
        self.settings = settings
        let isNightHours = settings.nightHours.contains(now, calendar: calendar)
        wasNightHours = isNightHours
        if isNightHours, state != .active {
            state = .night
        }
        advance(to: now)
    }

    private mutating func advance(to now: Date) {
        // A clock set backwards must not stretch a timeout.
        countdownStart = min(countdownStart, now)

        let isNightHours = settings.nightHours.contains(now, calendar: calendar)
        // Only the start of night hours forces Night, so a touch can still wake it.
        if isNightHours, !wasNightHours {
            state = .night
        }
        wasNightHours = isNightHours

        if state == .active, now.timeIntervalSince(countdownStart) >= settings.touchTimeout {
            if isNightHours {
                state = .night
            } else {
                state = .glance
                // Counted from when Active expired, even if this input is late.
                countdownStart += settings.touchTimeout
            }
        }
        if state == .night, !isNightHours {
            state = .ambient
        }
        if state == .glance, !personPresent,
           now.timeIntervalSince(countdownStart) >= settings.personTimeout {
            state = .ambient
        }
        if state == .ambient, personPresent {
            state = .glance
        }
    }
}
