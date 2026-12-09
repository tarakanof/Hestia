/// Screen brightness (0...1) for each display state, set in Settings.
public struct DisplayBrightness: Equatable, Sendable, Codable {
    public var active: Double
    public var glance: Double
    public var ambient: Double
    public var night: Double

    public static let defaults = DisplayBrightness(active: 0.8, ambient: 0.25, night: 0.01)

    /// Glance is as bright as Active unless it has its own level.
    public init(active: Double, glance: Double? = nil, ambient: Double, night: Double) {
        self.active = active
        self.glance = glance ?? active
        self.ambient = ambient
        self.night = night
    }

    public func level(for state: DisplayState) -> Double {
        switch state {
        case .active: active
        case .glance: glance
        case .ambient: ambient
        case .night: night
        }
    }

    public subscript(state: DisplayState) -> Double {
        get { level(for: state) }
        set {
            switch state {
            case .active: active = newValue
            case .glance: glance = newValue
            case .ambient: ambient = newValue
            case .night: night = newValue
            }
        }
    }

    /// Each level within 0...1; a level that isn't a number takes its default.
    func validated() -> DisplayBrightness {
        var valid = self
        for state in DisplayState.allCases {
            let value = self[state]
            valid[state] = value.isFinite ? min(max(value, 0), 1) : Self.defaults[state]
        }
        return valid
    }

    // Decoding keeps the default for any level that is missing.
    private enum CodingKeys: String, CodingKey { case active, glance, ambient, night }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Self.defaults
        active = try values.decodeIfPresent(Double.self, forKey: .active) ?? defaults.active
        glance = try values.decodeIfPresent(Double.self, forKey: .glance) ?? defaults.glance
        ambient = try values.decodeIfPresent(Double.self, forKey: .ambient) ?? defaults.ambient
        night = try values.decodeIfPresent(Double.self, forKey: .night) ?? defaults.night
    }
}
