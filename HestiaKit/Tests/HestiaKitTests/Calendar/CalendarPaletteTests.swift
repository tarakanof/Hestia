import Foundation
import Testing
@testable import HestiaKit

struct CalendarPaletteTests {
    @Test func prefersTheSameColourForAnEntityOnEveryLaunch() {
        // FNV-1a, not Swift's per-process seeded `Hasher`: these stay fixed.
        #expect(CalendarPalette.preferredIndex(for: "calendar.family") == CalendarPalette.preferredIndex(for: "calendar.family"))
        #expect(CalendarPalette.preferredIndex(for: "calendar.family") == 3)
        #expect(CalendarPalette.preferredIndex(for: "calendar.mila") == 2)
    }

    @Test func givesEveryCalendarItsOwnColourWhileThePaletteLasts() {
        let ids = (1...CalendarPalette.colors.count).map { "calendar.person_\($0)" }

        let assigned = CalendarPalette.assign(ids, chosen: [:])

        #expect(Set(assigned.values).count == ids.count)
    }

    @Test func assignsTheSameColoursWhateverOrderHomeAssistantListsThem() {
        let ids = ["calendar.mum", "calendar.dad", "calendar.mila", "calendar.family"]

        #expect(CalendarPalette.assign(ids, chosen: [:]) == CalendarPalette.assign(ids.reversed(), chosen: [:]))
    }

    @Test func keepsAColourPickedInSettingsAndGivesTheOthersDifferentOnes() {
        let ids = ["calendar.mum", "calendar.dad", "calendar.mila"]
        let auto = CalendarPalette.assign(ids, chosen: [:])
        // Pick for Dad the colour Mum would have had.
        let picked = auto["calendar.mum"]!

        let assigned = CalendarPalette.assign(ids, chosen: ["calendar.dad": picked])

        #expect(assigned["calendar.dad"] == picked)
        #expect(assigned["calendar.mum"] != picked)
        #expect(Set(assigned.values).count == 3)
    }

    @Test func ignoresAPickThatIsNotInThePalette() {
        let assigned = CalendarPalette.assign(["calendar.mum"], chosen: ["calendar.mum": 99])

        #expect(assigned["calendar.mum"] == CalendarPalette.preferredIndex(for: "calendar.mum"))
    }

    @Test func reusesColoursOnceThereAreMoreCalendarsThanColours() {
        let ids = (1...CalendarPalette.colors.count + 3).map { "calendar.c\($0)" }

        let assigned = CalendarPalette.assign(ids, chosen: [:])

        #expect(assigned.count == ids.count)
        #expect(Set(assigned.values).count == CalendarPalette.colors.count)
    }
}
