import Foundation
import Testing
@testable import HestiaKit

struct DisplayBrightnessTests {
    @Test func nightIsDarkerThanAmbientWhichIsDarkerThanActive() {
        let level = DisplayBrightness.defaults
        #expect(level.level(for: .night) < level.level(for: .ambient))
        #expect(level.level(for: .ambient) < level.level(for: .active))
        #expect(level.level(for: .night) <= 0.05)
    }

    /// Glance and Active are the same page: a touch changes no brightness.
    @Test func glanceHasActivesLevel() {
        var level = DisplayBrightness(active: 0.9, ambient: 0.3, night: 0.02)
        #expect(level.level(for: .glance) == 0.9)
        level[.active] = 0.5
        #expect(level[.glance] == 0.5)
    }

    @Test func theOthersHaveTheirOwnLevel() {
        let level = DisplayBrightness(active: 0.9, ambient: 0.3, night: 0.02)
        #expect(level.level(for: .active) == 0.9)
        #expect(level.level(for: .ambient) == 0.3)
        #expect(level.level(for: .night) == 0.02)
    }
}

struct ClockTextTests {
    private func text(_ locale: String) -> String {
        ClockText.time(
            at(21, 5), locale: Locale(identifier: locale), timeZone: utc.timeZone
        )
    }

    @Test func uses24HourTimeWhereTheLocaleDoes() {
        #expect(text("en_GB") == "21:05")
        #expect(text("ru_RU") == "21:05")
    }

    @Test func uses12HourTimeWhereTheLocaleDoes() {
        #expect(text("en_US").hasPrefix("9:05"))
        #expect(text("en_US").hasSuffix("PM"))
    }
}
