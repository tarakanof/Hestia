import Foundation
import Testing
@testable import HestiaKit

/// A 60 Hz frame.
private let frame = 1.0 / 60

struct FrameMeterTests {
    /// Feeds frames at `times`, all on `place`, and collects the lines.
    private func run(_ meter: inout FrameMeter, _ times: [TimeInterval], on place: String = "today active") -> [String] {
        times.flatMap { meter.frame(at: $0, interval: frame, place: { place }, memory: { "71 MB" }) }
    }

    @Test func saysNothingWhileFramesComeOnTime() {
        var meter = FrameMeter()
        let lines = run(&meter, (0..<120).map { Double($0) * frame })
        #expect(lines.isEmpty)
    }

    @Test func logsAStallAtOnceWithWhereItHappened() {
        var meter = FrameMeter()
        let lines = run(&meter, [0, frame, frame + 0.42], on: "calendar active")
        #expect(lines == ["stall 0.40 s on calendar active"])
    }

    @Test func countsShorterHitchesForTheSummaryOnly() {
        var meter = FrameMeter()
        // 0.1 s late: a hitch, not a stall.
        var lines = run(&meter, [0, 0.1 + frame], on: "calendar active")
        #expect(lines.isEmpty)
        lines = run(&meter, [0.1 + 2 * frame, FrameMeter.period + 1], on: "today active")
        #expect(lines == [
            "stall \(String(format: "%.2f", FrameMeter.period + 1 - 0.1 - 3 * frame)) s on today active",
            "frames late 2 (calendar active 1, today active 1), longest \(String(format: "%.2f", FrameMeter.period + 1 - 0.1 - 3 * frame)) s, stalls 1, memory 71 MB",
        ])
    }

    @Test func summarisesEveryTenMinutesEvenWhenAllWasSmooth() {
        var meter = FrameMeter()
        let times = stride(from: 0.0, through: FrameMeter.period + frame, by: frame).map { $0 }
        let lines = run(&meter, times)
        #expect(lines == ["frames late 0, longest 0.00 s, stalls 0, memory 71 MB"])
    }

    @Test func listsTheWorstPlacesFirst() {
        var meter = FrameMeter()
        var t = 0.0
        var lines: [String] = []
        for place in ["weather active", "today active", "today active"] {
            lines += meter.frame(at: t, interval: frame, place: { place })
            t += 0.1
            lines += meter.frame(at: t, interval: frame, place: { place })
        }
        lines += meter.frame(at: FrameMeter.period, interval: frame, place: { "today active" })
        #expect(lines.last?.hasPrefix("frames late 4 (today active 3, weather active 1)") == true)
    }

    @Test func countsOnlyStallsAtASlowRate() {
        // Four frames a second outside Active: 0.1 s late is no visible skip.
        var meter = FrameMeter()
        var lines: [String] = []
        for time in [0, 0.35, 0.6, 1.2, FrameMeter.period] {
            lines += meter.frame(at: time, interval: 0.25, place: { "today ambient" }, memory: { "71 MB" })
        }
        #expect(lines.first == "stall 0.35 s on today ambient")
        #expect(lines.last?.hasPrefix("frames late 2 (today ambient 2)") == true)
    }

    @Test func doesNotCountTheGapOverAPause() {
        var meter = FrameMeter()
        _ = run(&meter, [0, frame])
        meter.pause()
        let lines = run(&meter, [30, 30 + frame])
        #expect(lines.isEmpty)
    }
}
