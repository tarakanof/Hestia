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
    /// Whether it was night (night hours, HA's overrides included) at the latest
    /// input. The panel may be in use all the same.
    public private(set) var isNight: Bool
    /// Night started by HA (`startNight`) until `overridesEnd`.
    private var forcedNight = false
    /// Night hours ended early by HA (`endNight`) until `overridesEnd`.
    private var dayOverride = false
    /// When HA's overrides lapse: the end of night hours next after the
    /// command. A time, not an edge, so it holds when no input saw the morning.
    private var overridesEnd: Date?
    /// While unlocked: the later of unlocking and the last touch.
    private var countdownStart: Date

    public init(settings: DisplaySettings, calendar: Calendar, now: Date) {
        self.settings = settings
        self.calendar = calendar
        isNight = settings.nightHours.contains(now, calendar: calendar)
        state = isNight ? .night : .ambient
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
            personPresent = false
        case .sleep:
            state = isNight ? .night : .ambient
            advance(to: now)
        case .startNight:
            forcedNight = true
            dayOverride = false
            overridesEnd = settings.nightHours.nextEnd(after: now, calendar: calendar)
            isNight = true
            state = .night
        case .endNight:
            forcedNight = false
            dayOverride = settings.nightHours.contains(now, calendar: calendar)
            overridesEnd = dayOverride ? settings.nightHours.nextEnd(after: now, calendar: calendar) : nil
            if state == .night { state = .ambient }
            advance(to: now)
        case .presence(let personSeen):
            // The camera is off while unlocked: a look that was still
            // running says nothing.
            guard !state.isUnlocked else { return }
            personPresent = personSeen
            advance(to: now)
        }
    }

    /// Applies settings changed while the panel runs. Night hours that now
    /// include the current time darken the panel at once, unless it is Active:
    /// someone is changing them right there, so Night waits for the panel to
    /// lock.
    public mutating func update(_ settings: DisplaySettings, at now: Date) {
        advance(to: now)
        self.settings = settings
        let isNightHours = settings.nightHours.contains(now, calendar: calendar)
        // HA's overrides end with night hours: follow the new hours.
        if dayOverride, !isNightHours { dayOverride = false }
        overridesEnd = forcedNight || dayOverride
            ? settings.nightHours.nextEnd(after: now, calendar: calendar) : nil
        let isNight = (isNightHours && !dayOverride) || forcedNight
        self.isNight = isNight
        if isNight, state != .active {
            state = .night
        }
        advance(to: now)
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
        if isNight, !self.isNight {
            state = .night
        }
        self.isNight = isNight

        let presence = settings.presence
        // A person seen counts only while presence is on.
        let personPresent = personPresent && presence != .off
        let wakesNight = isNight && presence == .dayAndNight

        if state.isUnlocked, now.timeIntervalSince(countdownStart) >= settings.unlockTimeout {
            state = isNight ? .night : .ambient
        }
        if state == .night, !isNight {
            state = .ambient
        }
        if state == .ambient || (state == .night && wakesNight), personPresent {
            state = .glance
            countdownStart = now
        }
        // Unlocked, whoever was seen is forgotten: once it locks, only what
        // the camera sees then unlocks it.
        if state.isUnlocked { self.personPresent = false }
    }
}
