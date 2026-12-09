import Foundation

/// What the panel shows now (see `CONTEXT.md`).
public enum DisplayState: String, CaseIterable, Sendable {
    case ambient, glance, active, night
}

/// Something the display state reacts to.
public enum DisplayInput: Equatable, Sendable {
    /// The latest presence result. It holds until the next one.
    case presence(personSeen: Bool)
    case touch
    /// Time has passed.
    case tick
    /// Home Assistant asked for Active (like a touch).
    case wake
    /// Home Assistant asked to leave Active and Glance: Ambient (or Night).
    case sleep
    /// Home Assistant started Night now; it holds until night hours next end.
    case startNight
    /// Home Assistant ended Night now; it stays off until night hours next start.
    case endNight
}

/// Which states presence (a person seen) may change.
public enum DisplayPresence: String, CaseIterable, Sendable {
    /// No presence (turned off, camera denied or missing): touch only, and
    /// Active falls back straight to Ambient.
    case off
    /// A person seen turns Ambient into Glance; Night waits for a touch.
    case day
    /// A person seen also wakes Night into Glance.
    case dayAndNight
}

public struct DisplaySettings: Equatable, Sendable {
    public var nightHours: NightHours
    public var presence: DisplayPresence
    /// How long Glance stays after nobody is seen.
    public var personTimeout: TimeInterval
    /// How long Active stays after the last touch.
    public var touchTimeout: TimeInterval

    public init(
        nightHours: NightHours = .default,
        presence: DisplayPresence = .day,
        personTimeout: TimeInterval = 120,
        touchTimeout: TimeInterval = 120
    ) {
        self.nightHours = nightHours
        self.presence = presence
        self.personTimeout = personTimeout
        self.touchTimeout = touchTimeout
    }
}
