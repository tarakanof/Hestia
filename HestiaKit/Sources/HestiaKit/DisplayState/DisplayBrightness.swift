/// Screen brightness (0...1) for each display state.
public struct DisplayBrightness: Equatable, Sendable {
    public var active: Double
    public var ambient: Double
    public var night: Double

    /// Fixed values until Settings can change them.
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
}
