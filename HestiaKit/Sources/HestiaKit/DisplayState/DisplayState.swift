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
}

public struct DisplaySettings: Equatable, Sendable {
    public var nightHours: NightHours
    /// How long Glance stays after nobody is seen.
    public var personTimeout: TimeInterval
    /// How long Active stays after the last touch.
    public var touchTimeout: TimeInterval

    public init(
        nightHours: NightHours = .default,
        personTimeout: TimeInterval = 120,
        touchTimeout: TimeInterval = 120
    ) {
        self.nightHours = nightHours
        self.personTimeout = personTimeout
        self.touchTimeout = touchTimeout
    }
}
