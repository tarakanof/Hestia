import Foundation

/// What Living sky's handle is at an instant (#154), and how high it stands.
public struct SkyBody: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case sun
        /// Up over the weather's own place, clouds or not.
        case moon(MoonPhase)
        /// Neither is up, or nobody knows.
        case none
    }

    public var kind: Kind
    /// 0 at the horizon to 1.
    public var height: Double
}

extension WeatherTimeline {
    /// The Moon takes this long to its full height after the sunset, and back
    /// before the sunrise.
    private static let twilight: TimeInterval = 2 * 3600

    /// The height leaves the horizon and comes back to it level, so the
    /// handle's way has no jump and no kink where one gives way to the other.
    public func body(at date: Date) -> SkyBody {
        let nothing = SkyBody(kind: .none, height: 0)
        guard let isDay = sun.isUp(at: date) ?? reading(at: date)?.isDaylight else { return nothing }
        if isDay {
            // Mid-way up when nobody says how far the day is.
            let height = sun.progress(at: date).map { progress in
                let arc = max(sin(progress * .pi), 0)
                return arc * arc
            }
            return SkyBody(kind: .sun, height: height ?? 0.6)
        }
        guard let place = report.location else { return nothing }
        let moon = MoonPosition(at: date, from: place)
        guard moon.isUp else { return nothing }
        let after = min((sun.distance(to: date) ?? Self.twilight) / Self.twilight, 1)
        let dark = after * after * (3 - 2 * after)
        let above = max(sin(moon.altitude * .pi / 180), 0)
        return SkyBody(kind: .moon(MoonPhase(at: date)), height: 1.1 * above * above / (above + 0.1) * dark)
    }
}

/// A day as a ring of 24 hours by the wall clock, midnight at the top.
public struct DayRing: Equatable, Sendable {
    public let window: DateInterval
    public let calendar: Calendar

    public init(window: DateInterval, calendar: Calendar) {
        (self.window, self.calendar) = (window, calendar)
    }

    /// 0 at midnight, 0.5 at noon.
    public func turn(_ date: Date) -> Double {
        let time = calendar.dateComponents([.hour, .minute, .second], from: date)
        let minutes = (time.hour ?? 0) * 60 + (time.minute ?? 0)
        return Double(minutes * 60 + (time.second ?? 0)) / 86_400
    }

    /// How much of the ring these hours take, by the clock: a night when it
    /// goes forward is an hour shorter than its arc.
    public func sweep(_ hours: DateInterval) -> Double {
        let zone = calendar.timeZone
        let moved = zone.secondsFromGMT(for: hours.end) - zone.secondsFromGMT(for: hours.start)
        return min(max((hours.duration + Double(moved)) / 86_400, 0), 1)
    }

    /// The window's instant at that place of the ring. The finger may go round
    /// it: past the window's end lies its start. `now`: nobody can choose the
    /// time before it, so there it gives whichever of now and the end is nearer.
    public func date(turn: Double, now: Date? = nil) -> Date {
        func ahead(_ from: Double) -> Double { (turn - from) - (turn - from).rounded(.down) }
        var date = window.start.addingTimeInterval(ahead(self.turn(window.start)) * 86_400)
        // The clocks changed on the way.
        let off = ahead(self.turn(date))
        date.addTimeInterval((off > 0.5 ? off - 1 : off) * 86_400)
        date = min(max(date, window.start), window.end)
        guard let now, window.contains(now), date < now else { return date }
        return now.timeIntervalSince(date) <= date.timeIntervalSince(window.start) ? now : window.end
    }
}
