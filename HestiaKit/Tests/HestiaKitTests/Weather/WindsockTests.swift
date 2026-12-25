import Foundation
import Testing
@testable import HestiaKit

/// The sign beside the wind's figure (#149).
struct WindsockTests {
    private static func sock(_ speed: Double?, gust: Double? = nil) throws -> Windsock {
        try #require(WeatherWind(speed: speed, gust: gust).flatMap(Windsock.init))
    }

    /// A stripe more with every 1.5 m/s, and all five level from 7.7.
    @Test(arguments: [(0.0, 0), (1.0, 0), (1.55, 1), (3.1, 2), (4.65, 3), (6.2, 4), (7.7, 5), (25, 5)])
    func aStripeLiftsWithEveryThreeKnots(speed: Double, level: Int) {
        let lifts = (0..<Windsock.stripes).map { Windsock.lift($0, at: speed) }
        #expect(lifts.filter { $0 > 0.999 }.count == level)
        #expect(lifts == lifts.sorted(by: >))
    }

    @Test func hangsStillInACalm() throws {
        let calm = try Self.sock(0)
        for moment in stride(from: 0.0, to: 1, by: 0.1) {
            #expect(calm.angles(at: moment).allSatisfy { abs($0 - 84) < 0.001 })
        }
    }

    @Test func movesBetweenTheWindAndItsGusts() throws {
        let sock = try Self.sock(3, gust: 9)
        let speeds = stride(from: 0.0, to: 1, by: 0.01).map(sock.speed)
        #expect(speeds.min() == 3)
        #expect(try #require(speeds.max()) > 7 && speeds.allSatisfy { $0 <= 9 })
        // It ends as it began, so it can go round.
        for (end, start) in zip(sock.angles(at: 1), sock.angles(at: 0)) { #expect(abs(end - start) < 0.001) }
    }

    @Test func aGustAloneIsEnough() throws {
        #expect(try Self.sock(nil, gust: 10).lull == 6)
        #expect(try Self.sock(4).gust == 4)
    }

    /// A figure a little further needs no new picture.
    @Test func smallChangesAreTheSameSock() throws {
        #expect(try Self.sock(4.1, gust: 7.1) == Self.sock(4, gust: 6.9))
        #expect(try Self.sock(4, gust: 7) != Self.sock(4, gust: 8))
    }
}
