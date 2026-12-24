/// Screen brightness (0...1), set in Settings: in use (Glance and Active are
/// the same page, so they share a level), on the screensaver and at night.
public struct DisplayBrightness: Equatable, Sendable, Codable {
    public var active: Double
    public var ambient: Double
    public var night: Double

    public static let defaults = DisplayBrightness(active: 0.8, ambient: 0.25, night: 0.01)

    public init(active: Double, ambient: Double, night: Double) {
        self.active = active
        self.ambient = ambient
        self.night = night
    }

    public func level(for state: DisplayState) -> Double {
        switch state {
        case .active, .glance: active
        case .ambient: ambient
        case .night: night
        }
    }

    public subscript(state: DisplayState) -> Double {
        get { level(for: state) }
        set {
            switch state {
            case .active, .glance: active = newValue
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

    // Decoding keeps the default for any level that is missing, and leaves
    // behind the Glance level of earlier versions.
    private enum CodingKeys: String, CodingKey { case active, ambient, night }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Self.defaults
        active = try values.decodeIfPresent(Double.self, forKey: .active) ?? defaults.active
        ambient = try values.decodeIfPresent(Double.self, forKey: .ambient) ?? defaults.ambient
        night = try values.decodeIfPresent(Double.self, forKey: .night) ?? defaults.night
    }
}
