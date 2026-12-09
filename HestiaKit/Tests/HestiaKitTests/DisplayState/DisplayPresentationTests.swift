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

    @Test func glanceStartsAtTheActiveLevel() {
        let level = DisplayBrightness.defaults
        #expect(level.level(for: .glance) == level.level(for: .active))
    }

    @Test func eachStateHasItsOwnLevel() {
        let level = DisplayBrightness(active: 0.9, glance: 0.6, ambient: 0.3, night: 0.02)
        #expect(level.level(for: .active) == 0.9)
        #expect(level.level(for: .glance) == 0.6)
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
