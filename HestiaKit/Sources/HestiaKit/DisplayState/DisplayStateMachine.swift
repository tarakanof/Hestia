import Foundation

/// Computes the display state from inputs. It never reads a clock: every input
/// carries the time it happened.
public struct DisplayStateMachine: Sendable {
    public private(set) var state: DisplayState
    /// A change takes effect with the next input.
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

    private mutating func advance(to now: Date) {
        // A clock set backwards must not stretch a timeout.
        countdownStart = min(countdownStart, now)

        let isNightHours = settings.nightHours.contains(now, calendar: calendar)
        // Only the start of night hours forces Night, so a touch can still wake it.
        if isNightHours, !wasNightHours {
            state = .night
        }
        wasNightHours = isNightHours

        let presence = settings.presence
        // A person seen counts only while presence is on.
        let personPresent = personPresent && presence != .off
        let wakesNight = isNightHours && presence == .dayAndNight

        if state == .active, now.timeIntervalSince(countdownStart) >= settings.touchTimeout {
            if isNightHours, !(wakesNight && personPresent) {
                state = .night
            } else if presence == .off {
                state = .ambient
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
            state = isNightHours ? .night : .ambient
        }
        if state == .ambient || (state == .night && wakesNight), personPresent {
            if state == .night { countdownStart = now }
            state = .glance
        }
    }
}
