import Foundation

/// Times the panel's frames, to find what makes the wall iPad feel slow. The
/// app feeds it each display-link frame; it returns log lines: a stall at
/// once, and a summary every ten minutes of the frames that came late and
/// where. A place is a screen and display state name, never personal data.
public struct FrameMeter: Sendable {
    /// A frame this late (beyond its own interval) is a hitch: scrolling or
    /// an animation visibly skipped.
    public static let hitch: TimeInterval = 0.05
    /// A frame this late is a stall: the panel froze, logged at once.
    public static let stall: TimeInterval = 0.25
    /// The summary's period.
    public static let period: TimeInterval = 10 * 60

    private var last: TimeInterval?
    private var since: TimeInterval?
    private var late: [String: Int] = [:]
    private var longest: TimeInterval = 0
    private var stalls = 0

    public init() {}

    /// A frame drawn at `time` (seconds, any clock), `interval` after the
    /// one before was due. `place` is asked for only when the frame is late,
    /// `memory` only for the summary. At a slow rate (an interval longer
    /// than a hitch) only stalls count: a late frame there is no skip anyone
    /// sees.
    public mutating func frame(
        at time: TimeInterval, interval: TimeInterval,
        place: () -> String, memory: () -> String = { "unknown" }
    ) -> [String] {
        var lines: [String] = []
        if let last {
            let lateBy = time - last - interval
            let counted = interval < Self.hitch ? Self.hitch : Self.stall
            if lateBy >= counted {
                let name = place()
                late[name, default: 0] += 1
                longest = max(longest, lateBy)
                if lateBy >= Self.stall {
                    stalls += 1
                    lines.append("stall \(Self.seconds(lateBy)) s on \(name)")
                }
            }
        }
        last = time
        let start = since ?? time
        since = start
        if time - start >= Self.period {
            lines.append(summary(memory: memory()))
            since = time
            late = [:]
            longest = 0
            stalls = 0
        }
        return lines
    }

    /// The frames stopped (Hestia left the front, or the rate changed): the
    /// gap until the next one is not lateness.
    public mutating func pause() {
        last = nil
    }

    private func summary(memory: String) -> String {
        let total = late.values.reduce(0, +)
        let places = late.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .map { "\($0.key) \($0.value)" }
            .joined(separator: ", ")
        let listed = places.isEmpty ? "" : " (\(places))"
        return "frames late \(total)\(listed), longest \(Self.seconds(longest)) s, stalls \(stalls), memory \(memory)"
    }

    private static func seconds(_ value: TimeInterval) -> String {
        String(format: "%.2f", value)
    }
}
