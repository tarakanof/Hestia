import Foundation

/// A windsock as a sign beside the wind's figure (#149): five stripes, and
/// each lifts with another 1.5 m/s, as a real sock's do with 3 knots (FAA
/// AC 150/5345-27). From 7.7 m/s (15 knots) it is straight and only snaps
/// harder, so the figure stays beside it. What it shows; the app draws it.
public struct Windsock: Hashable, Sendable {
    public static let stripes = 5
    /// Straight from here, in m/s.
    public static let full = 7.7
    /// The time it takes to come round to where it began.
    public static let round: TimeInterval = 6

    /// Between the gusts and in them, in m/s, to the half: a new minute's
    /// figure doesn't need another picture.
    public let lull: Double
    public let gust: Double

    public init?(_ wind: WeatherWind) {
        // The wind is a good half of its gusts.
        guard let gust = wind.gust ?? wind.speed else { return nil }
        func half(_ value: Double) -> Double { (value * 2).rounded() / 2 }
        self.gust = half(gust)
        lull = half(wind.speed ?? gust * 0.6)
    }

    /// How far a stripe has lifted at a wind: 0 hangs, 1 is level.
    static func lift(_ stripe: Int, at speed: Double) -> Double {
        min(max(speed / (full / Double(stripes)) - Double(stripe), 0), 1)
    }

    /// The wind at a moment of the round, 0 to 1.
    func speed(at moment: Double) -> Double {
        let turn = moment * 2 * .pi
        let puff = max(0, sin(turn) + 0.55 * sin(3 * turn + 1)) / 1.55
        return lull + (gust - lull) * puff
    }

    /// Each stripe's angle below level, in degrees, from the pole outwards, at
    /// a moment of the round.
    public func angles(at moment: Double) -> [Double] {
        let speed = speed(at: moment)
        // Whole flutters, so the round closes; no faster than an eye follows.
        let flutters = ((4 + min(gust, 15) * 0.55) * Self.round / (2 * .pi)).rounded()
        return (0..<Self.stripes).map { stripe in
            let lift = Self.lift(stripe, at: speed)
            // It hangs still in a calm, and the free end moves most.
            let swing = min(speed, 1) * (2 + min(speed, 20) * 0.45) * Double(stripe + 1) / Double(Self.stripes)
            return 84 * (1 - lift) + swing * (0.4 + 0.6 * lift) * sin(moment * flutters * 2 * .pi - Double(stripe) * 0.95)
        }
    }
}
