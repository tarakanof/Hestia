import Foundation
import HestiaKit
import Testing

/// Where the Moon stands over a place (#149), against JPL Horizons
/// (https://ssd.jpl.nasa.gov/horizons/, read on 2026-12-25): the rise and set
/// of the Moon's upper edge with refraction, and its place in the sky without,
/// all in UT, seen from Greenwich and from Sydney.
struct MoonPositionTests {
    enum Site: Sendable {
        case greenwich, sydney

        var location: WeatherLocation {
            switch self {
            case .greenwich: WeatherLocation(latitude: 51.48, longitude: 0)!
            case .sydney: WeatherLocation(latitude: -33.87, longitude: 151.21)!
            }
        }
    }

    private static func utc(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text + ":00Z")!
    }

    private static func moon(_ date: Date, _ site: Site) -> MoonPosition { MoonPosition(at: date, from: site.location) }

    static let turns: [(Site, String, Bool)] = [
        (.greenwich, "2026-03-10T01:31", true), (.greenwich, "2026-03-10T08:32", false),
        (.greenwich, "2026-07-20T11:55", true), (.greenwich, "2026-07-20T22:16", false),
        (.greenwich, "2026-12-24T08:57", false), (.greenwich, "2026-12-24T16:08", true),
        (.greenwich, "2026-12-25T09:39", false), (.greenwich, "2026-12-25T17:40", true),
        (.greenwich, "2027-06-14T00:42", false), (.greenwich, "2027-06-14T15:59", true),
        (.sydney, "2026-03-10T02:11", false), (.sydney, "2026-03-10T11:53", true),
        (.sydney, "2026-07-20T00:19", true), (.sydney, "2026-07-20T13:28", false),
        (.sydney, "2026-12-24T09:37", true), (.sydney, "2026-12-24T19:26", false),
        (.sydney, "2027-06-14T03:17", true), (.sydney, "2027-06-14T17:12", false),
    ]

    /// Within three minutes of the published time it comes up or goes down.
    @Test(arguments: turns)
    func risesAndSetsWhenPublished(site: Site, time: String, rises: Bool) {
        let (before, after) = (Self.utc(time).addingTimeInterval(-180), Self.utc(time).addingTimeInterval(180))
        #expect(Self.moon(before, site).isUp == !rises)
        #expect(Self.moon(after, site).isUp == rises)
    }

    @Test(arguments: [
        (Site.greenwich, "2026-12-24T00:00", 182.36, 65.46), (.greenwich, "2026-12-24T05:00", 275.18, 30.54),
        (.greenwich, "2026-12-24T15:00", 32.01, -7.01), (.greenwich, "2026-12-24T20:00", 86.23, 29.87),
        (.sydney, "2026-12-24T05:00", 88.04, -52.47), (.sydney, "2026-12-24T10:00", 53.84, 2.93),
        (.sydney, "2026-12-24T15:00", 352.55, 28.51), (.sydney, "2026-12-25T16:00", 353.21, 32.04),
    ])
    func standsWherePublished(site: Site, time: String, azimuth: Double, altitude: Double) {
        let moon = Self.moon(Self.utc(time), site)
        #expect(abs(moon.altitude - altitude) < 0.2, "\(moon.altitude)")
        #expect(abs((moon.azimuth - azimuth).remainder(dividingBy: 360)) < 0.4, "\(moon.azimuth)")
    }

    /// Up from the left and down on the right, north and south of the equator.
    @Test(arguments: [(Site.greenwich, "2026-12-24T16:30", "2026-12-25T09:00"), (.sydney, "2026-12-24T10:00", "2026-12-24T19:00")])
    func crossesFromTheLeft(site: Site, rising: String, setting: String) {
        #expect(Self.moon(Self.utc(rising), site).across < 0.2)
        #expect(Self.moon(Self.utc(setting), site).across > 0.8)
    }
}
