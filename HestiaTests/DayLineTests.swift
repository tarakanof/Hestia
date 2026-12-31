import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// Day line under a finger (#146): what it chooses, and that it redraws only
/// what says something new. The wall iPad is ten years old.
@MainActor
@Suite(.serialized)
struct DayLineTests {
    private static let size = CGSize(width: 1024, height: 768)
    private static var now: Date { Calendar.current.date(bySettingHour: 14, minute: 35, second: 0, of: .now)! }

    private static func timeline(hours: Int = 150) -> WeatherTimeline {
        WeatherTimeline(SampleWeather.report(now: now, hours: hours), now: now, calendar: .current)
    }

    private static func layout(_ timeline: WeatherTimeline, _ day: Int = 0) -> DayLineLayout {
        DayLineLayout(
            size: CGSize(width: 980, height: 358), day: timeline.days[day], trace: timeline.temperature
        )
    }

    @Test func windAndRainFollowTheSameHourAsTheTemperature() throws {
        var report = SampleWeather.report(now: Self.now, hours: 30)
        report.hours[4].wind = WeatherWind(speed: 4, gust: 9)
        report.hours[4].precipitationChance = 0.35
        report.hours[5].wind = nil
        let timeline = WeatherTimeline(report, now: Self.now, calendar: .current)
        let layout = Self.layout(timeline)
        let selected = report.hours[4].date
        let index = try #require(layout.index(at: selected))
        #expect(timeline.days[0].hours[index].wind?.speed == 4)
        #expect(layout.bars[index] == 0.35)
        #expect(layout.date(at: layout.x(selected)) == selected)
        #expect(timeline.days[0].hours[index + 1].wind == nil)
        #expect(layout.base < layout.windY)
        #expect(layout.windY < layout.size.height - 16)
    }

    @Test func aMissingChanceKeepsAmountBarsAndMissingWindTakesNoRow() {
        var report = SampleWeather.report(now: Self.now, hours: 24)
        for i in report.hours.indices { report.hours[i].wind = nil }
        report.hours[4].precipitationChance = nil
        report.hours[5].precipitationAmount = nil
        let timeline = WeatherTimeline(report, now: Self.now, calendar: .current)
        let layout = Self.layout(timeline)
        #expect(!layout.usesChance)
        #expect(layout.bars[4] > 0)
        #expect(layout.bars[5] == 0)
        #expect(layout.base == layout.size.height - 34)
    }

    @Test func aThreeHourForecastCoversTheNamedHourInsideItsInterval() throws {
        var report = SampleWeather.report(now: Self.now, hours: 27)
        report.hours = stride(from: 0, to: 27, by: 3).map { report.hours[$0] }
        let layout = Self.layout(WeatherTimeline(report, now: Self.now, calendar: .current))
        let first = try #require(DayLineLayout.names(layout.window, calendar: .current).first)
        #expect(first > report.hours[0].date)
        #expect(layout.index(at: first) == 0)
        #expect(layout.index(at: report.hours[1].date) == 1)
    }

    // MARK: The finger

    @Test func theFingerChoosesInStepsAndTheHandleFollowsIt() {
        let (timeline, touch) = (Self.timeline(), DayLineTouch())
        let (layout, day) = (Self.layout(timeline), timeline.days[0])
        var steps = 0
        let watch = touch.chosen.objectWillChange.sink { steps += 1 }
        defer { watch.cancel() }
        let from = layout.x(day.window.start.addingTimeInterval(4 * 3600))
        for point in 0..<37 { touch.move(to: from + CGFloat(point), layout: layout, timeline: timeline, day: day) }
        // An hour is 37 points: six new readings, not 37.
        #expect((6...7).contains(steps))
        #expect(touch.finger.value == from + 36)
        #expect(touch.chosen.value == day.window.start.addingTimeInterval(5 * 3600))
    }

    @Test func theHandleStopsWhereTheForecastDoes() {
        let (timeline, touch) = (Self.timeline(hours: 7), DayLineTouch())
        let (layout, day) = (Self.layout(timeline), timeline.days[0])
        touch.move(to: 900, layout: layout, timeline: timeline, day: day)
        #expect(touch.chosen.value == day.window.start.addingTimeInterval(7 * 3600 - 600))
        #expect(touch.finger.value == touch.chosen.value.map(layout.x))
        // Back at the left edge it is now again, and goes on with the clock.
        touch.move(to: 0, layout: layout, timeline: timeline, day: day)
        #expect(touch.chosen.value == nil)
        #expect(touch.finger.value == layout.x(timeline.now))
    }

    @Test func aPlaceOnTheGraphIsATimeAndBack() {
        let layout = Self.layout(Self.timeline(), 1)
        let date = layout.window.start.addingTimeInterval(9 * 3600)
        #expect(abs(layout.date(at: layout.x(date)).timeIntervalSince(date)) < 1)
        #expect(layout.y(layout.range.upperBound) < layout.y(layout.range.lowerBound))
        #expect(DayLineLayout.names(layout.window, calendar: .current).count == 8)
    }

    @Test func aTapOnTheOpenDayGoesBackToWhereItOpens() {
        let (timeline, touch) = (Self.timeline(), DayLineTouch())
        #expect(touch.open(in: timeline).index == 0)
        touch.move(to: 500, layout: Self.layout(timeline), timeline: timeline, day: timeline.days[0])
        #expect(touch.chosen.value != nil)
        touch.choose(timeline.days[0])
        #expect(touch.chosen.value == nil && touch.finger.value == nil)
    }

    @Test func theDayOpenStaysTheSameDayPastMidnight() throws {
        let midnight = try #require(Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Self.now)))
        func timeline(_ now: Date) -> WeatherTimeline {
            WeatherTimeline(SampleWeather.report(now: Self.now, hours: 150), now: now, calendar: .current)
        }
        let (before, after) = (timeline(midnight.addingTimeInterval(-60)), timeline(midnight.addingTimeInterval(60)))
        let touch = DayLineTouch()
        touch.choose(before.days[2])
        #expect(touch.open(in: before).index == 2)
        #expect(touch.open(in: after).index == 1)
        #expect(touch.open(in: after).date == before.days[2].date)
        // Today is whichever day it is now.
        touch.choose(before.days[0])
        #expect(touch.open(in: after).index == 0)
    }

    // MARK: What a drag costs

    /// Across the whole day the graph isn't drawn again, and each look of the
    /// sky at most once, however often the finger comes back to it.
    @Test(.tags(.good), arguments: Theme.allCases)
    func aDragRedrawsNeitherTheGraphNorASkyItHasSeen(theme: Theme) async throws {
        let timeline = Self.timeline()
        let touch = DayLineTouch()
        let (window, view) = try showInWindow(
            DayLine(timeline: timeline, age: .fresh, calendar: .current, touch: touch)
                .environment(\.weatherLook, WeatherLook(theme))
                .frame(width: Self.size.width, height: Self.size.height).ignoresSafeArea(),
            size: Self.size
        )
        defer { window.isHidden = true }
        #expect(try await comesTrue { touch.store.drawn > 0 })
        try await Task.sleep(nanoseconds: 500_000_000)

        var graphs = 0
        DayLineGraph.draws.seen = { _ in graphs += 1 }
        defer { DayLineGraph.draws.seen = nil }
        let looks = touch.store.drawn
        let layout = Self.layout(timeline)
        let day = timeline.days[0]
        let xs = stride(from: CGFloat(60), to: 930, by: 12)
        func drag(_ xs: some Sequence<CGFloat>) async throws {
            for x in xs {
                touch.move(to: x, layout: layout, timeline: timeline, day: day)
                view.setNeedsLayout()
                view.layoutIfNeeded()
                try await Task.sleep(nanoseconds: 8_000_000)
            }
        }
        // First it rests on every look the day has (dusk starts mid-hour),
        // long enough to be drawn; then back and forth.
        var rested: [[HeaderArt.Part]] = []
        for instant in stride(from: day.window.start, to: day.window.end, by: WeatherTimeline.step) {
            let scene = timeline.scene(at: instant, in: day)
            let parts = theme == .frame ? scene.parts : theme == .paper ? scene.paperHomeParts : scene.sketchParts(theme)
            guard !rested.contains(parts) else { continue }
            rested.append(parts)
            touch.move(to: layout.x(instant), layout: layout, timeline: timeline, day: day)
            try await Task.sleep(nanoseconds: 600_000_000)
        }
        // More than the store keeps would draw some again; it doesn't count the Moon.
        #expect(Set(rested.map { Set($0.filter { !$0.isMoon }) }).count <= 10)
        // Include the city, trees and smoke retained by the real ten-look cache.
        #expect(touch.store.bytes < 100_000_000)
        let seen = touch.store.drawn
        #expect(seen > looks)
        try await drag(xs.reversed())
        try await drag(xs)
        #expect(graphs == 0)
        #expect(touch.store.drawn == seen)
        touch.finger.set(nil)
        try await Task.sleep(nanoseconds: 1_000_000_000)
        #expect(graphs == 0)
    }

    @Test func theSkysPicturesStayForTheDayAndNoMore() async {
        let store = HeaderArtStore(keeps: 3)
        func prepare(_ part: HeaderArt.Part) async -> Bool { await store.prepare([part], height: 246, scale: 1) }
        let looks: [HeaderArt.Part] = [.sun(.day), .sun(.dusk), .sun(.dawn), .stars]
        for look in looks.prefix(3) { _ = await prepare(look) }
        // Back and forth between looks draws nothing.
        for look in looks.prefix(3) { _ = await prepare(look) }
        #expect(store.drawn == 3 && store.count == 3)
        _ = await prepare(looks[3])
        #expect(store.count == 3)
        // One passed over isn't drawn at all.
        let passed = Task { await store.prepare([.gusts(onDark: true)], height: 246, scale: 1, settle: 0.2) }
        passed.cancel()
        #expect(await passed.value == false)
        #expect(store.drawn == 4)
    }

    /// A Moon that comes up is no new sky, and there are never many (#149).
    @Test func aMoonPushesNoSkyOut() async {
        let store = HeaderArtStore(keeps: 2)
        func prepare(_ parts: [HeaderArt.Part]) async { _ = await store.prepare(parts, height: 246, scale: 1) }
        await prepare([.sun(.day)])
        await prepare([.stars])
        await prepare([.stars, .moon(step: 1)])
        await prepare([.sun(.day)])
        #expect(store.drawn == 3)
        for step in 2..<30 { await prepare([.stars, .moon(step: step)]) }
        #expect(store.count == 4)
        let drawn = store.drawn
        await prepare([.sun(.day)])
        #expect(store.drawn == drawn)
    }

    /// The day's drawing reaches both edges of its card.
    @Test func theGraphReachesItsCardsEdges() throws {
        let timeline = Self.timeline(), day = timeline.days[1]
        let layout = DayLineLayout(size: CGSize(width: 988, height: 360), day: day, trace: timeline.temperature)
        let (start, end) = (day.window.start, day.window.end)
        #expect(layout.line(from: start, to: end) == (0, 988))
        #expect(layout.line(from: start.addingTimeInterval(3600), to: end).from == 0)
        // Hours the source doesn't cover stay empty at either end.
        let (late, early) = (start.addingTimeInterval(7200), end.addingTimeInterval(-3600))
        #expect(layout.line(from: late, to: early) == (layout.x(late), layout.x(early)))
        #expect(layout.line(from: start, to: late).to == layout.x(late))
        // The nights the day begins and ends in reach them too, but a sunrise
        // or sunset near an end stays at its own time.
        let (dawn, dusk) = (start.addingTimeInterval(3000), end.addingTimeInterval(-3000))
        #expect(layout.night(DateInterval(start: start, end: dawn)) == (0, layout.x(dawn)))
        #expect(layout.night(DateInterval(start: dusk, end: end)) == (layout.x(dusk), 988))
        #expect(layout.night(DateInterval(start: dawn, end: dusk)) == (layout.x(dawn), layout.x(dusk)))
    }

    // MARK: Data and words

    @Test func appleWeatherIsAskedForSixDaysOfHours() throws {
        let hours = AppleWeather.hours(from: Self.now, calendar: .current)
        #expect(hours.start <= Self.now && Self.now.timeIntervalSince(hours.start) < 3600)
        #expect(hours.contains(try #require(Self.timeline().days.last).window.end.addingTimeInterval(-1)))
        // Columns shows the night after the last day (#148).
        #expect(hours.contains(try #require(Self.timeline().days.last).window.end.addingTimeInterval(6 * 3600 - 1)))
        // Apple gives 240 at most.
        #expect(hours.duration <= 240 * 3600)
        // To 06:00 by the wall clock, on the night the clocks go back too.
        var berlin = Calendar(identifier: .gregorian)
        berlin.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        let autumn = try #require(berlin.date(from: DateComponents(year: 2026, month: 10, day: 19, hour: 14)))
        #expect(AppleWeather.hours(from: autumn, calendar: berlin).end == berlin.date(from: DateComponents(year: 2026, month: 10, day: 25, hour: 6)))
    }

    @Test(.tags(.good)) func whatFallsIsSaidOnlyWithAFigure() {
        #expect(DayLineText.rain(.wet(.rain, chance: 0.8, amount: 1.2))?.value == WeatherText.rain(1.2, locale: .app))
        #expect(DayLineText.rain(.wet(.rain, chance: 0.8, amount: nil))?.value == "80%")
        #expect(DayLineText.rain(.wet(.snow, chance: nil, amount: nil)) == nil)
        #expect(DayLineText.rain(nil) == nil && DayLineText.rain(.dry) != nil)
    }

    /// The words keep 4.5:1 over every sky, by the same measure as Home's.
    @Test(arguments: HeaderSceneryTests.looks)
    func theReadingStandsOutFromTheSky(light: HeaderScene.Light, condition: WeatherCondition) throws {
        let scene = HeaderSceneryTests.scene(light, condition)
        let renderer = ImageRenderer(content: DayLineSky(scene: scene, height: 246, look: WeatherLook(.frame))
            .environment(\.headerMotion, .snapshot).frame(width: 1024, height: 246))
        let shades = try HeaderSceneryTests.luminances(#require(renderer.cgImage), in: CGRect(x: 34, y: 24, width: 744, height: 156))
        #expect(HeaderSceneryTests.worst(Frame.ink, over: shades) >= 4.5)
    }

    // MARK: Paper and Dial (#147)

    private static func picture(_ theme: Theme) throws -> CGImage {
        let weather = WeatherModel(
            makeSource: { _, _ in SampleWeather() }, isSignedIn: { false },
            settingsStore: MemorySettings(), cache: MemoryCache(SampleWeather.report(now: Date(), hours: 150))
        )
        let renderer = ImageRenderer(content: ThemedWeather(theme: theme, weather: weather, fixedNow: now, close: {})
            .environment(\.headerMotion, .snapshot).frame(width: size.width, height: size.height))
        return try #require(renderer.cgImage)
    }

    /// Each theme has its own page behind the same content.
    @Test(arguments: Theme.allCases)
    func eachThemeDrawsItsOwnScreen(theme: Theme) throws {
        // Low in the margin beside the hours, where there are no words.
        let corner = try HeaderSceneryTests.luminances(Self.picture(theme), in: CGRect(x: 2, y: 580, width: 8, height: 8))
        let page = HeaderSceneryTests.luminance(WeatherLook(theme).page)
        // A line of Paper's river may cross it.
        #expect(corner.filter { abs($0 - page) < 0.01 }.count > corner.count / 2, "\(theme.rawValue)")
    }

    /// The words keep 4.5:1 over Paper's engraving and Dial's light too.
    @Test(.tags(.good), arguments: [Theme.paper, .dial], HeaderSceneryTests.looks.indices)
    func theReadingStandsOutFromAThemesSky(theme: Theme, index: Int) throws {
        let (light, condition) = HeaderSceneryTests.looks[index]
        let look = WeatherLook(theme)
        let renderer = ImageRenderer(content: DayLineSky(
            scene: HeaderSceneryTests.scene(light, condition, wind: 12), height: 246, look: look
        ).environment(\.headerMotion, .snapshot).frame(width: 1024, height: 246))
        let shades = try HeaderSceneryTests.luminances(#require(renderer.cgImage), in: CGRect(x: 34, y: 24, width: 620, height: 156))
        #expect(HeaderSceneryTests.worst(look.ink, over: shades) >= 4.5, "\(light.rawValue) \(condition)")
    }

    /// Paper's graph has no card, so a line that stopped at the margin looked cut off.
    @Test func papersLineRunsOffThePage() throws {
        let picture = try Self.picture(.paper)
        let width = CGFloat(picture.width)
        let page = HeaderSceneryTests.luminance(Paper.paper)
        for x in [1, width - 3] {
            // The line is far darker than the night, the river and the fill.
            let edge = try HeaderSceneryTests.luminances(picture, in: CGRect(x: x, y: 320, width: 2, height: 220))
            #expect(edge.contains { $0 < page * 0.45 }, "at \(x)")
        }
    }

    /// The small grey words lie on the river, clear of the plants.
    @Test func theDaysAreReadableOverPapersRiver() throws {
        let size = CGSize(width: 1024, height: 768)
        let renderer = ImageRenderer(content: PaperRiver(top: 298, days: 6, margin: DayLine.margin, gap: 10)
            .background(Paper.paper).frame(width: size.width, height: size.height))
        let picture = try #require(renderer.cgImage)
        let step = (size.width - 2 * DayLine.margin + 10) / 6
        for day in 0..<6 {
            let words = CGRect(x: DayLine.margin + CGFloat(day) * step, y: 624, width: 100, height: 112)
            let shades = try HeaderSceneryTests.luminances(picture, in: words)
            #expect(shades.contains { $0 < HeaderSceneryTests.luminance(Paper.paper) - 0.05 }, "no river")
            #expect(HeaderSceneryTests.worst(WeatherLook(.paper).mute, over: shades) >= 4.5, "day \(day)")
        }
    }

    /// Nothing pales Paper's sky, and the city stays under the words: a line
    /// of it through a figure can't be read.
    @Test(arguments: [HeaderScene.Light.day, .night], [false, true])
    func papersCityStandsUnderTheWords(light: HeaderScene.Light, warns: Bool) throws {
        let height = DayLine.skyHeight(.paper, warns: warns)
        let renderer = ImageRenderer(content: DayLineSky(
            scene: HeaderSceneryTests.scene(light, .cloudy, wind: 2), height: height, look: WeatherLook(.paper)
        ).environment(\.headerMotion, .snapshot).frame(width: 1024, height: height))
        let picture = try #require(renderer.cgImage)
        let ink = HeaderSceneryTests.luminance(Paper.ink)
        func inked(_ area: CGRect) throws -> Int { try HeaderSceneryTests.luminances(picture, in: area).filter { $0 < ink + 0.3 }.count }
        // From under the clouds, whose lines are dark where they cross, and as
        // far as the words reach: the sun and the Moon stand right of them.
        #expect(try inked(CGRect(x: 0, y: 110, width: 700, height: DayLineSky.words - 110)) == 0)
        // As dark on the left, under the words, as anywhere.
        #expect(try inked(CGRect(x: 0, y: height - 46, width: 400, height: 46)) > 200)
    }

    /// The sky alone, as used in Columns. Day line measures the live cache above.
    @Test(.tags(.good)) func allOfPapersPicturesAreSmall() throws {
        let scenes = [false, true].flatMap { isWindy in
            HeaderSceneryTests.looks.map { HeaderSceneryTests.scene($0.0, $0.1, wind: isWindy ? 12 : 1) }
        }
        let parts = Set(scenes.flatMap { $0.sketchParts(.paper) })
        let bytes = try parts.reduce(0) { sum, part in
            let image = try #require(HeaderArt.draw(part, height: 246, scale: 2)).image
            return sum + image.bytesPerRow * image.height
        }
        #expect(bytes <= 32_000_000, "\(bytes)")
    }
}
