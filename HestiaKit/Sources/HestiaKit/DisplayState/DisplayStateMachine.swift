import Foundation

/// Computes the display state from inputs. It never reads a clock: every input
/// carries the time it happened.
public struct DisplayStateMachine: Sendable {
    public private(set) var state: DisplayState
    /// A change takes effect with the next input.
    public var settings: DisplaySettings

    private let calendar: Calendar
    private var personPresent = false
    /// Whether Night was due at the previous input, overrides included.
    private var wasNight: Bool
    /// Night started by HA (`startNight`) until `overridesEnd`.
    private var forcedNight = false
    /// Night hours ended early by HA (`endNight`) until `overridesEnd`.
    private var dayOverride = false
    /// When HA's overrides lapse: the end of night hours next after the
    /// command. A time, not an edge, so it holds when no input saw the morning.
    private var overridesEnd: Date?
    /// Start of the running timeout. In Active: the last touch. In Glance: the
    /// later of entering Glance and the person leaving.
    private var countdownStart: Date

    public init(settings: DisplaySettings, calendar: Calendar, now: Date) {
        self.settings = settings
        self.calendar = calendar
        wasNight = settings.nightHours.contains(now, calendar: calendar)
        state = wasNight ? .night : .ambient
        countdownStart = now
    }

    public mutating func handle(_ input: DisplayInput, at now: Date) {
        // First apply what time alone changed since the previous input.
        advance(to: now)
        switch input {
        case .tick:
            return
        case .touch, .wake:
            state = .active
            countdownStart = now
        case .sleep:
            state = wasNight ? .night : .ambient
            advance(to: now)
        case .startNight:
            forcedNight = true
            dayOverride = false
            overridesEnd = settings.nightHours.nextEnd(after: now, calendar: calendar)
            wasNight = true
            state = .night
        case .endNight:
            forcedNight = false
            dayOverride = settings.nightHours.contains(now, calendar: calendar)
            overridesEnd = dayOverride ? settings.nightHours.nextEnd(after: now, calendar: calendar) : nil
            if state == .night { state = .ambient }
            advance(to: now)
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
        // The end of night hours ends HA's overrides too.
        if let end = overridesEnd, now >= end {
            forcedNight = false
            dayOverride = false
            overridesEnd = nil
        }
        let isNight = (isNightHours && !dayOverride) || forcedNight
        // Only the start of Night forces it, so a touch can still wake it.
        if isNight, !wasNight {
            state = .night
        }
        wasNight = isNight

        if state == .active, now.timeIntervalSince(countdownStart) >= settings.touchTimeout {
            if isNight {
                state = .night
            } else {
                state = .glance
                // Counted from when Active expired, even if this input is late.
                countdownStart += settings.touchTimeout
            }
        }
        if state == .night, !isNight {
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
