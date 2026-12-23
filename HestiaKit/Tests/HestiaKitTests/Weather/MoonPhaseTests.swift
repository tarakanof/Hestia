import Foundation
import HestiaKit
import Testing

/// The lunar phase from an instant alone (#117).
struct MoonPhaseTests {
    private static func utc(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text + ":00Z")!
    }

    /// The tolerance the calculation claims for a principal phase.
    private static let tolerance: TimeInterval = 15 * 60

    /// US Naval Observatory principal phases, UT, and the ones either side of
    /// December 2026.
    static let observatory: [(String, MoonPhase.Principal.Kind)] = [
        ("2026-12-01T06:08", .lastQuarter), ("2026-12-09T00:52", .new), ("2026-12-17T05:42", .firstQuarter),
        ("2026-12-24T01:28", .full), ("2026-12-30T18:59", .lastQuarter), ("2027-01-07T20:24", .new),
    ]

    /// The next phases from the end of November: every one of December's, in
    /// order, across the month and the year.
    @Test func theNextPhasesMatchTheNavalObservatory() throws {
        let phases = MoonPhase.principals(Self.observatory.count, after: Self.utc("2026-11-30T12:00"))
        #expect(phases.map(\.kind) == Self.observatory.map(\.1))
        for (phase, expected) in zip(phases, Self.observatory) {
            #expect(abs(phase.date.timeIntervalSince(Self.utc(expected.0))) < Self.tolerance, "\(expected.0): \(phase.date)")
        }
    }

    /// Meeus, Astronomical Algorithms, examples 49.a and 49.b: far from today.
    @Test(arguments: [("1977-02-18T03:36", MoonPhase.Principal.Kind.new), ("2044-01-21T23:47", .lastQuarter)])
    func holdsDecadesAway(instant: String, kind: MoonPhase.Principal.Kind) throws {
        let expected = Self.utc(instant)
        let next = try #require(MoonPhase.principals(1, after: expected.addingTimeInterval(-3 * 86_400)).first)
        #expect(next.kind == kind)
        #expect(abs(next.date.timeIntervalSince(expected)) < Self.tolerance)
    }

    /// Just before a phase it is the next one; just after, the one following.
    @Test func thePhaseUnderwayIsNotListedOncePassed() throws {
        let full = try #require(MoonPhase.principals(1, after: Self.utc("2026-12-20T00:00")).first)
        #expect(MoonPhase.principals(1, after: full.date.addingTimeInterval(-60)).first?.kind == .full)
        #expect(MoonPhase.principals(1, after: full.date.addingTimeInterval(60)).first?.kind == .lastQuarter)
    }

    @Test func fourPhasesComeInTheirOrder() {
        for day in stride(from: 0.0, to: 400, by: 3.7) {
            let from = Self.utc("2026-10-01T00:00").addingTimeInterval(day * 86_400)
            let phases = MoonPhase.principals(4, after: from)
            #expect(phases.count == 4)
            #expect(Set(phases.map(\.kind)).count == 4)
            #expect(zip([from] + phases.map(\.date), phases.map(\.date)).allSatisfy { $0 < $1 && $1.timeIntervalSince($0) < 9 * 86_400 })
        }
    }

    @Test(arguments: [
        ("2026-12-09T00:52", MoonPhase.Name.new, 0.0), ("2026-12-13T00:00", .waxingCrescent, nil),
        ("2026-12-17T05:42", .firstQuarter, 0.5), ("2026-12-21T00:00", .waxingGibbous, nil),
        ("2026-12-24T01:28", .full, 1.0), ("2026-12-27T00:00", .waningGibbous, nil),
        ("2026-12-30T18:59", .lastQuarter, 0.5), ("2027-01-03T00:00", .waningCrescent, nil),
    ] as [(String, MoonPhase.Name, Double?)])
    func namesAndLightsThePhase(instant: String, name: MoonPhase.Name, lit: Double?) {
        let phase = MoonPhase(at: Self.utc(instant))
        #expect(phase.name == name)
        if let lit { #expect(abs(phase.illumination - lit) < 0.01) }
    }

    @Test func waxesUpToTheFullMoonAndWanesAfter() {
        #expect(MoonPhase(at: Self.utc("2026-12-23T00:00")).isWaxing)
        #expect(!MoonPhase(at: Self.utc("2026-12-25T00:00")).isWaxing)
    }
}
