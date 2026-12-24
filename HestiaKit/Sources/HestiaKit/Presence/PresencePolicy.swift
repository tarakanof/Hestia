import Foundation

/// What one camera frame showed.
public enum PresenceObservation: Equatable, Sendable {
    case person
    case nobody
    /// Too dark to look for anyone: counts as nobody.
    case tooDark
}

/// What a frame (or stopping the camera) did to the presence result.
public enum PresenceDecision: Equatable, Sendable {
    /// The result changed: send it to the display state.
    case changed(personSeen: Bool)
    case unchanged
    /// Taken right after a brightness change; it counts for nothing.
    case ignored
}

/// Presence settings. The owner switches `enabled` and `atNight` in Settings;
/// the rest are defaults, to be tuned on the wall iPad.
public struct PresenceSettings: Equatable, Sendable {
    /// Look for people with the camera at all.
    public var enabled: Bool
    /// Keep looking during Night, so a person seen wakes the panel.
    public var atNight: Bool
    /// Seconds between frames while Ambient (and Night, when allowed).
    public var watchingInterval: TimeInterval
    /// Seconds between frames after a frame that was too dark.
    public var darkInterval: TimeInterval
    /// Mean brightness (0...1) below which a frame is too dark to look at.
    public var darknessThreshold: Double
    /// Frames in a row without a person before "nobody seen".
    public var missesBeforeNobody: Int
    /// Frames taken this soon after Hestia changes the screen brightness are
    /// ignored: the screen lights the room, and the camera is still adjusting.
    public var brightnessGuard: TimeInterval

    public init(
        enabled: Bool = true,
        atNight: Bool = false,
        watchingInterval: TimeInterval = 3,
        darkInterval: TimeInterval = 10,
        darknessThreshold: Double = 0.06,
        missesBeforeNobody: Int = 2,
        brightnessGuard: TimeInterval = 3
    ) {
        self.enabled = enabled
        self.atNight = atNight
        self.watchingInterval = watchingInterval
        self.darkInterval = darkInterval
        self.darknessThreshold = darknessThreshold
        self.missesBeforeNobody = missesBeforeNobody
        self.brightnessGuard = brightnessGuard
    }
}

/// Decides when to take a camera frame and turns frames into a steady
/// person seen / nobody seen result. It never reads a clock or a camera, so it
/// is tested without either.
///
/// - The camera looks only on the screensaver (Ambient, and Night when
///   allowed), never while the panel is unlocked.
/// - A single frame with a person is enough: walking up shows Glance quickly.
/// - "Nobody" needs `missesBeforeNobody` frames in a row, so one missed
///   detection doesn't empty the room.
/// - Frames right after a brightness change are ignored. Hestia's own dimming
///   must never wake it (the self-wake loop of HA iOS issue #5981).
public struct PresencePolicy: Equatable, Sendable {
    public var settings: PresenceSettings
    /// The result last given; nil after the camera was off with the panel
    /// unlocked, so that the next one is given whatever it is.
    private var result: Bool? = false
    public var personSeen: Bool { result ?? false }
    private var misses = 0
    private var lastWasDark = false
    private var lastBrightnessChange: Date?

    public init(settings: PresenceSettings = .init()) {
        self.settings = settings
    }

    /// Seconds until the next frame in this display state; `nil` keeps the
    /// camera off.
    public func interval(in state: DisplayState) -> TimeInterval? {
        guard settings.enabled, !state.isUnlocked else { return nil }
        if state == .night, !settings.atNight { return nil }
        return lastWasDark ? settings.darkInterval : settings.watchingInterval
    }

    /// Whether a frame of this mean brightness (0...1) skips person detection.
    public func isTooDark(brightness: Double) -> Bool {
        brightness < settings.darknessThreshold
    }

    public mutating func brightnessChanged(at time: Date) {
        lastBrightnessChange = time
    }

    /// Takes in what a frame taken at `time` showed.
    public mutating func record(_ observation: PresenceObservation, at time: Date) -> PresenceDecision {
        record(observation, from: time, to: time)
    }

    /// Takes in what a frame showed, asked for at `start` and looked at by
    /// `end`. The frame is ignored if any of that span falls within the guard
    /// after a brightness change: it may have been captured in it.
    public mutating func record(_ observation: PresenceObservation, from start: Date, to end: Date) -> PresenceDecision {
        if let change = lastBrightnessChange,
           end >= change, start < change + settings.brightnessGuard {
            return .ignored
        }
        lastWasDark = observation == .tooDark
        if observation == .person {
            misses = 0
            return set(personSeen: true)
        }
        misses += 1
        return misses >= settings.missesBeforeNobody ? set(personSeen: false) : .unchanged
    }

    /// The camera stops (presence turned off, Night, Hestia in the background):
    /// nobody is seen until it runs again.
    public mutating func stop() -> PresenceDecision {
        misses = 0
        lastWasDark = false
        return set(personSeen: false)
    }

    /// The panel is unlocked and the camera off: that says nothing about the
    /// room, so nothing is reported.
    public mutating func suspend() {
        misses = 0
        lastWasDark = false
        result = nil
    }

    private mutating func set(personSeen seen: Bool) -> PresenceDecision {
        guard seen != result else { return .unchanged }
        result = seen
        return .changed(personSeen: seen)
    }
}
