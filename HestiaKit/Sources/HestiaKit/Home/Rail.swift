import Foundation

/// Frame's rail on the right (#106), hidden until asked for.
public enum RailMetrics {
    /// The strip along the right edge where an opening swipe starts.
    public static let edge = 16.0
    /// The smallest touch target.
    public static let target = 44.0

    /// Whether a finger landing at `x` is in the opening strip.
    public static func isEdge(x: Double, screenWidth: Double) -> Bool {
        x >= screenWidth - edge
    }

    /// About 6 % of the landscape width.
    public static func width(screen: Double) -> Double {
        max(target, (screen * 0.06).rounded())
    }
}

public struct RailPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// One finger's way towards opening or closing the rail: inward from the right
/// edge opens it, outward from on it closes it. Anything more up or down than
/// sideways is a scroll, and the page keeps it.
public struct RailSwipe: Sendable {
    public enum Verdict: Equatable, Sendable {
        case undecided, open, close, failed
    }

    /// How far sideways counts as meant.
    private static let distance = 30.0
    /// How far up or down, ahead of sideways, is a scroll.
    private static let slop = 10.0

    private let start: RailPoint
    private let isOpen: Bool
    private var isOver = false

    /// Nil when a finger landing at `start` can't be the rail's: in the page.
    public init?(start: RailPoint, screenWidth: Double, isOpen: Bool) {
        let onRail = isOpen && start.x >= screenWidth - RailMetrics.width(screen: screenWidth)
        guard isOpen ? onRail : RailMetrics.isEdge(x: start.x, screenWidth: screenWidth) else { return nil }
        self.start = start
        self.isOpen = isOpen
    }

    public mutating func move(to point: RailPoint) -> Verdict {
        guard !isOver else { return .failed }
        // Positive the way that would act.
        let along = isOpen ? point.x - start.x : start.x - point.x
        let across = abs(point.y - start.y)
        if along >= Self.distance, along > across * 1.5 {
            isOver = true
            return isOpen ? .close : .open
        }
        if across > Self.slop && across * 1.5 >= abs(along) || along < -Self.slop {
            isOver = true
            return .failed
        }
        return .undecided
    }
}
