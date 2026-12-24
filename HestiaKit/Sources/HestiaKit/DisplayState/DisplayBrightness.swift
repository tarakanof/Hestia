/// The brightness levels Settings has a slider for.
public enum BrightnessLevel: String, CaseIterable, Sendable {
    case active, activeAtNight, ambient, night

    /// Glance and Active are the same page, so they share a level: one by day
    /// and a dim one at night, so a touch then doesn't light the room.
    public init(for state: DisplayState, isNight: Bool) {
        switch state {
        case .active, .glance: self = isNight ? .activeAtNight : .active
        case .ambient: self = .ambient
        case .night: self = .night
        }
    }
}

/// Screen brightness (0...1), set in Settings: in use by day and at night, on
/// the screensaver and on the Night screen.
public struct DisplayBrightness: Equatable, Sendable, Codable {
    public var active: Double
    public var activeAtNight: Double
    public var ambient: Double
    public var night: Double

    public static let defaults = DisplayBrightness(active: 0.8, ambient: 0.25, night: 0.01)

    /// Without its own level, in use at night is dim, and never brighter than
    /// by day.
    public init(active: Double, activeAtNight: Double? = nil, ambient: Double, night: Double) {
        self.active = active
        self.activeAtNight = activeAtNight ?? Self.dimmed(active)
        self.ambient = ambient
        self.night = night
    }

    private static func dimmed(_ active: Double) -> Double { min(active, 0.15) }

    public func level(for state: DisplayState, isNight: Bool = false) -> Double {
        self[BrightnessLevel(for: state, isNight: isNight)]
    }

    public subscript(level: BrightnessLevel) -> Double {
        get {
            switch level {
            case .active: active
            case .activeAtNight: activeAtNight
            case .ambient: ambient
            case .night: night
            }
        }
        set {
            switch level {
            case .active: active = newValue
            case .activeAtNight: activeAtNight = newValue
            case .ambient: ambient = newValue
            case .night: night = newValue
            }
        }
    }

    /// Each level within 0...1; a level that isn't a number takes its default.
    func validated() -> DisplayBrightness {
        var valid = self
        for level in BrightnessLevel.allCases {
            let value = self[level]
            valid[level] = value.isFinite ? min(max(value, 0), 1) : Self.defaults[level]
        }
        return valid
    }

    // Decoding keeps the default for any level that is missing, and leaves
    // behind the Glance level of earlier versions.
    private enum CodingKeys: String, CodingKey { case active, activeAtNight, ambient, night }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Self.defaults
        active = try values.decodeIfPresent(Double.self, forKey: .active) ?? defaults.active
        activeAtNight = try values.decodeIfPresent(Double.self, forKey: .activeAtNight) ?? Self.dimmed(active)
        ambient = try values.decodeIfPresent(Double.self, forKey: .ambient) ?? defaults.ambient
        night = try values.decodeIfPresent(Double.self, forKey: .night) ?? defaults.night
    }
}
