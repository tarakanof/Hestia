import Foundation
import HestiaKit
import Testing

/// The lunar phase from an instant alone (#117).
struct MoonPhaseTests {
    private static func utc(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text + ":00Z")!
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
