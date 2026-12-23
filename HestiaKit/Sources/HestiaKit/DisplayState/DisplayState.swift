import Foundation

/// What the panel shows now (see `CONTEXT.md`).
public enum DisplayState: String, CaseIterable, Sendable {
    case ambient, glance, active, night

    /// Glance and Active: someone has the panel, and the camera is off.
    /// Ambient and Night are the screensaver.
    public var isUnlocked: Bool { self == .glance || self == .active }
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
    /// No presence (turned off, camera denied or missing): touch only.
    case off
    /// A person seen turns Ambient into Glance; Night waits for a touch.
    case day
    /// A person seen also wakes Night into Glance.
    case dayAndNight
}

public struct DisplaySettings: Equatable, Sendable {
    public var nightHours: NightHours
    public var presence: DisplayPresence
    /// How long the panel stays unlocked (Glance or Active) after it was
    /// unlocked or last touched.
    public var unlockTimeout: TimeInterval

    public init(
        nightHours: NightHours = .default,
        presence: DisplayPresence = .day,
        unlockTimeout: TimeInterval = 900
    ) {
        self.nightHours = nightHours
        self.presence = presence
        self.unlockTimeout = unlockTimeout
    }
}
