import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// Living sky under a finger (#154): what it chooses, what the day's play does,
/// and that neither draws a picture twice. The wall iPad is ten years old.
@MainActor
@Suite(.serialized)
struct LivingSkyTests {
    private static let size = CGSize(width: 1024, height: 768)

    /// Every look at a windy hour: the most pictures a scene has.
    private static func scenes(wind: Double = 12) -> [HeaderScene] {
        HeaderSceneryTests.looks.map { HeaderSceneryTests.scene($0.0, $0.1, wind: wind) }
    }

    private static func stage(_ theme: Theme) -> LivingStage {
        LivingLayout(size: size, theme: theme).stage(insets: EdgeInsets())
    }

    private static func seconds(_ work: () -> Void) -> Double {
        let start = CACurrentMediaTime()
        work()
        return CACurrentMediaTime() - start
    }

    /// The header's pictures blown up to the screen took Frame 0.6 s a look in
    /// the simulator and 1.4 s on the wall iPad; the screen's own, a seventh.
    @Test(arguments: [HeaderScene.Light.day, .night])
    func aFullScreenOfFramesSkyIsQuickToDraw(light: HeaderScene.Light) {
        let (scene, stage) = (HeaderSceneryTests.scene(light, .rain, wind: 12), Self.stage(.frame))
        let before = Self.seconds { for part in scene.parts { _ = HeaderArt.draw(part, height: 768, scale: 2) } }
        let after = Self.seconds { for part in scene.livingParts(.frame) { _ = HeaderArt.draw(stage.picture(part, scale: 2)) } }
        #expect(after < before / 2.5, "\(before) s, \(after) s")
    }

    /// What the store keeps can't fill the wall iPad's 2 GB, whatever the day:
    /// the looks that share the least, as many as it keeps.
    @Test(arguments: Theme.allCases)
    func theKeptPicturesStaySmall(theme: Theme) {
        let stage = Self.stage(theme)
        var bytes: [HeaderArt.Part: Int] = [:]
        var looks = Self.scenes().map { Set((theme == .dial ? DialHomeSky.shown($0) : $0).livingParts(theme)) }
        for part in looks.reduce(into: Set<HeaderArt.Part>(), { $0.formUnion($1) }) {
            let tile = HeaderArt.draw(stage.picture(part, scale: 2))
            bytes[part] = tile.map { $0.image.bytesPerRow * $0.image.height } ?? 0
        }
        func size(_ parts: Set<HeaderArt.Part>) -> Int { parts.reduce(0) { $0 + bytes[$1]! } }
        var kept: Set<HeaderArt.Part> = []
        for _ in 0..<LivingSkyTouch.keeps where !looks.isEmpty {
            let next = looks.indices.max { size(looks[$0].subtracting(kept)) < size(looks[$1].subtracting(kept)) }!
            kept.formUnion(looks.remove(at: next))
        }
        #expect(size(kept) < 90 * 1_048_576, "\(theme.rawValue): \(size(kept) / 1_048_576) MB")
    }
}

// MARK: The finger and the play

extension LivingSkyTests {
    private static var now: Date { Calendar.current.date(bySettingHour: 14, minute: 35, second: 0, of: .now)! }

    private static func timeline(hours: Int = 150) -> WeatherTimeline {
        WeatherTimeline(SampleWeather.report(now: now, hours: hours), now: now, calendar: .current)
    }

    /// Moves the time as the screen does.
    private static func move(_ touch: LivingSkyTouch, _ point: CGPoint, from start: CGPoint, _ timeline: WeatherTimeline, _ day: WeatherTimeline.Day, _ theme: Theme) {
        let layout = LivingLayout(size: size, theme: theme)
        let ring = DayRing(window: day.window, calendar: .current)
        if theme == .dial {
            touch.move(point, from: start, timeline: timeline, day: day, place: { layout.ringPlace(ring.turn($0)) }, date: { ring.date(turn: layout.turn(at: $0), now: timeline.now) })
        } else {
            touch.move(point, from: start, timeline: timeline, day: day, place: { layout.place($0, in: day, timeline: timeline) }, date: { layout.date(at: $0.x, in: day) })
        }
    }

    private static func place(_ date: Date, _ timeline: WeatherTimeline, _ day: WeatherTimeline.Day, _ theme: Theme) -> CGPoint {
        let layout = LivingLayout(size: size, theme: theme)
        return theme == .dial ? layout.ringPlace(DayRing(window: day.window, calendar: .current).turn(date)) : layout.place(date, in: day, timeline: timeline)
    }

    /// The handle keeps under the finger that took it, and the reading changes
    /// in steps of ten minutes.
    @Test(arguments: Theme.allCases)
    func theHandleIsDraggedAndTheReadingFollowsInSteps(theme: Theme) {
        let (timeline, touch) = (Self.timeline(), LivingSkyTouch())
        let day = timeline.days[0]
        var steps = 0
        let watch = touch.chosen.objectWillChange.sink { steps += 1 }
        defer { watch.cancel() }
        let from = Self.place(timeline.now, timeline, day, theme)
        let start = CGPoint(x: from.x + 12, y: from.y)
        // Taking hold beside its middle moves nothing.
        Self.move(touch, start, from: start, timeline, day, theme)
        #expect(touch.chosen.value == nil && touch.finger.value == nil)
        let slip = 12.0
        for minute in stride(from: 10, through: 180, by: 2) {
            let place = Self.place(timeline.now.addingTimeInterval(Double(minute) * 60), timeline, day, theme)
            Self.move(touch, CGPoint(x: place.x + slip, y: place.y), from: start, timeline, day, theme)
        }
        let chosen = touch.chosen.value?.timeIntervalSince(timeline.now) ?? 0
        #expect(abs(chosen - 3 * 3600) < 2400, "\(chosen / 60) min")
        #expect(steps <= 24)
    }

    /// The handle goes with the finger both ways from now, past the end of the
    /// day and round again: nowhere does it stand still (the wall iPad at
    /// 12:54, the sun at the foot of the ring).
    @Test(arguments: [(12, 54), (14, 35), (0, 5), (23, 59)], [1.0, -1])
    func theHandleGoesRoundTheRingWithTheFinger(time: (Int, Int), side: Double) {
        let now = Calendar.current.date(bySettingHour: time.0, minute: time.1, second: 0, of: .now)!
        let timeline = WeatherTimeline(SampleWeather.report(now: now, hours: 150), now: now, calendar: .current)
        let (day, touch) = (timeline.days[0], LivingSkyTouch())
        let (layout, ring) = (LivingLayout(size: Self.size, theme: .dial), DayRing(window: day.window, calendar: .current))
        let start = layout.ringPlace(ring.turn(now))
        for step in 1...150 {
            let turn = ring.turn(now) + side * Double(step) / 120
            Self.move(touch, layout.ringPlace(turn), from: start, timeline, day, .dial)
            let shown = touch.finger.value ?? timeline.shown(touch.chosen.value, in: day)
            let apart = abs((ring.turn(shown) - turn).remainder(dividingBy: 1))
            // Half of the hour that passed, and a step.
            #expect(apart <= 41.0 / 1440, "\(step): \(apart * 1440) min")
        }
    }

    /// Held beside its middle, it keeps as far from the finger all the way
    /// round, over the day's end too.
    @Test(arguments: [0, 1], [-34.0, 34])
    func aHandleHeldByItsEdgeGoesOverTheDaysEnd(index: Int, beside: Double) {
        let now = Calendar.current.date(bySettingHour: 12, minute: 54, second: 0, of: .now)!
        let timeline = WeatherTimeline(SampleWeather.report(now: now, hours: 150), now: now, calendar: .current)
        let day = timeline.days[index]
        for side in [1.0, -1] {
            let touch = LivingSkyTouch(day: index == 0 ? nil : day.date)
            let (layout, ring) = (LivingLayout(size: Self.size, theme: .dial), DayRing(window: day.window, calendar: .current))
            let first = ring.turn(timeline.shown(nil, in: day))
            let middle = layout.ringPlace(first)
            let start = layout.ringPlace(first + beside / (2 * .pi * layout.radius))
            for step in 1...150 {
                let point = layout.ringPlace(first + beside / (2 * .pi * layout.radius) + side * Double(step) / 120)
                Self.move(touch, point, from: start, timeline, day, .dial)
                guard touch.finger.value != nil || touch.chosen.value != nil else { continue }
                let shown = touch.finger.value ?? timeline.shown(touch.chosen.value, in: day)
                let wanted = layout.turn(at: CGPoint(x: point.x + middle.x - start.x, y: point.y + middle.y - start.y))
                let apart = abs((ring.turn(shown) - wanted).remainder(dividingBy: 1))
                // Today, half of what passed of the hour; else a step.
                #expect(apart <= (index == 0 ? 28.0 : 11) / 1440, "\(side) \(step): \(apart * 1440) min")
            }
        }
    }

    @Test func aTapOnTheMoonTellsAboutItAndOnTheSunDoesNot() {
        for (hour, isMoon) in [(14, false), (21, true)] {
            let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: hour, minute: 40))!
            var report = SampleWeather.report(now: now, hours: 150)
            report.now.isDaylight = !isMoon
            let timeline = WeatherTimeline(report, now: now, calendar: .current)
            let (day, touch) = (timeline.days[0], LivingSkyTouch())
            let handle = Self.place(now, timeline, day, .frame)
            Self.move(touch, handle, from: handle, timeline, day, .frame)
            touch.end(timeline: timeline, day: day)
            #expect(touch.tellsMoon == isMoon && touch.chosen.value == nil)
        }
    }

    /// The system can take a touch away, and then nothing ends it.
    @Test func aTouchTheSystemTookLeavesNothingToTheNext() {
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 21, minute: 40))!
        var report = SampleWeather.report(now: now, hours: 150)
        report.now.isDaylight = false
        let timeline = WeatherTimeline(report, now: now, calendar: .current)
        let (day, touch) = (timeline.days[0], LivingSkyTouch())
        let handle = Self.place(now, timeline, day, .frame)
        Self.move(touch, CGPoint(x: handle.x - 40, y: handle.y), from: handle, timeline, day, .frame)
        #expect(touch.finger.value != nil && touch.chosen.value == nil)
        touch.letGo()
        #expect(touch.finger.value == nil && !touch.tellsMoon)
        Self.move(touch, handle, from: handle, timeline, day, .frame)
        touch.end(timeline: timeline, day: day)
        #expect(touch.tellsMoon)
    }

    /// A report without hours takes the finger's place away, and the finger with it.
    @Test func aReportWithoutHoursLetsTheHandleGo() async throws {
        var bare = SampleWeather.report(now: Self.now, hours: 150)
        bare.hours = []
        let (timeline, touch) = (Self.timeline(), LivingSkyTouch())
        let show = try Self.show(.frame, timeline, touch)
        defer { show.window.isHidden = true }
        #expect(try await comesTrue { touch.hasHandles })
        let point = Self.place(Self.now.addingTimeInterval(3 * 3600), timeline, timeline.days[0], .frame)
        Self.move(touch, point, from: point, timeline, timeline.days[0], .frame)
        #expect(touch.finger.value != nil)
        let without = WeatherTimeline(bare, now: Self.now, calendar: .current)
        (show.window.rootViewController as? UIHostingController<AnyView>)?.rootView = Self.page(.frame, without, touch)
        #expect(try await comesTrue(within: 5) { touch.finger.value == nil })
    }

    /// The arrows are gone before the city cuts them (#171).
    @Test func theArrowsAreGoneWhereTheCityHidesTheHandle() {
        let timeline = Self.timeline()
        let day = timeline.days[0]
        let bodies = stride(from: day.window.start, to: day.window.end, by: 300).map { timeline.body(at: $0) }.filter { $0.kind != .none }
        #expect(bodies.contains { LivingHandle.arrows($0, fromTower: 200) == 1 })
        #expect(bodies.contains { LivingHandle.arrows($0, fromTower: 200) == 0 })
        for body in bodies {
            if body.height < 0.5 { #expect(LivingHandle.arrows(body, fromTower: 200) == 0) }
            // Kula Belgrade is higher than the sun gets.
            for beside in [-60.0, 0, 60] { #expect(LivingHandle.arrows(body, fromTower: beside) == 0) }
        }
    }

    /// The river is on the page, over the strip, and the sun keeps clear of a
    /// warning (#174).
    @Test(arguments: [Theme.frame, .paper], [CGSize(width: 1024, height: 768), CGSize(width: 1194, height: 834)])
    func theRiverLiesBetweenTheCityAndTheStrip(theme: Theme, size: CGSize) {
        let layout = LivingLayout(size: size, theme: theme)
        let stage = layout.stage(insets: EdgeInsets())
        #expect(layout.cardTop - layout.ground >= 30)
        #expect(layout.ground - LivingLayout.horizon - LivingLayout.climb - 30 >= layout.strip.maxY)
        let depth = theme == .paper ? PaperHomeArt.waterSize.height : HeaderArt.designHeight - HeaderArt.waterline
        #expect(depth * stage.city >= LivingLayout.river - 1)
        // The tower stands on the page and ends under the words.
        let height = (theme == .paper ? PaperHomeArt.towerHeight : HeaderArt.towerHeight + 2) * stage.city
        #expect(layout.ground - height >= layout.strip.maxY)
        #expect(LivingStage.tower(theme) > 60 && LivingStage.tower(theme) < layout.edge - 60)
    }

    @Test func theDaysPlayEndsAtItsEnd() async {
        let (timeline, touch) = (Self.timeline(hours: 3), LivingSkyTouch())
        let day = timeline.days[0]
        touch.play()
        await touch.run(timeline, day: day)
        #expect(!touch.isPlaying && touch.finger.value == nil)
        #expect(touch.chosen.value == timeline.instant(near: day.window.end, in: day))
    }

    @Test func aTouchOrAnotherDayStopsThePlay() async throws {
        let (timeline, touch) = (Self.timeline(), LivingSkyTouch())
        let day = timeline.days[0]
        touch.play()
        let run = Task { await touch.run(timeline, day: day) }
        #expect(try await comesTrue { touch.chosen.value != nil })
        #expect(touch.isPlaying)
        let point = Self.place(Self.now.addingTimeInterval(12 * 3600), timeline, day, .frame)
        Self.move(touch, point, from: point, timeline, day, .frame)
        #expect(!touch.isPlaying)
        await run.value
        let stopped = touch.chosen.value
        #expect(stopped.map { abs($0.timeIntervalSince(Self.now) - 12 * 3600) < 900 } == true)
        touch.play()
        touch.choose(timeline.days[1])
        #expect(!touch.isPlaying && touch.open(in: timeline).index == 1)
    }

    /// Closing the screen ends the play and lets its pictures go.
    @Test(.tags(.good)) func closingStopsThePlayAndFreesThePictures() async throws {
        weak var store: HeaderArtStore?
        weak var held: LivingSkyTouch?
        do {
            let (timeline, touch) = (Self.timeline(), LivingSkyTouch())
            (store, held) = (touch.store, touch)
            let show = try Self.show(.frame, timeline, touch)
            #expect(try await comesTrue { touch.store.count > 0 })
            touch.play()
            #expect(try await comesTrue { touch.chosen.value != nil })
            #expect(touch.isPlaying)
            show.window.rootViewController = UIViewController()
            #expect(try await comesTrue { !touch.isPlaying })
            // Stopped by the closing: left alone, it plays on to the day's end.
            let reached = try #require(touch.chosen.value)
            #expect(reached < timeline.days[0].window.end.addingTimeInterval(-3 * 3600))
            show.window.isHidden = true
        }
        #expect(try await comesTrue { store == nil && held == nil })
    }

    private static func page(_ theme: Theme, _ timeline: WeatherTimeline, _ touch: LivingSkyTouch) -> AnyView {
        AnyView(LivingSky(timeline: timeline, age: .fresh, calendar: .current, touch: touch)
            .environment(\.weatherLook, WeatherLook(theme))
            .frame(width: size.width, height: size.height).ignoresSafeArea())
    }

    private static func show(_ theme: Theme, _ timeline: WeatherTimeline, _ touch: LivingSkyTouch) throws -> (window: UIWindow, view: UIView) {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        let host = UIHostingController(
            rootView: page(theme, timeline, touch)
        )
        window.rootViewController = host
        window.isHidden = false
        return (window, host.view)
    }

    /// The graph and the days stand still under a finger and in the day's play, and a look seen before isn't drawn again.
    @Test(arguments: Theme.allCases)
    func neitherADragNorThePlayDrawsASeenPicture(theme: Theme) async throws {
        let (timeline, touch) = (Self.timeline(), LivingSkyTouch())
        let day = timeline.days[0]
        let show = try Self.show(theme, timeline, touch)
        defer { show.window.isHidden = true }
        #expect(try await comesTrue { touch.hasHandles && touch.store.drawn > 0 })
        // Rest on every look of the day.
        var rested: [[HeaderArt.Part]] = []
        for instant in stride(from: day.window.start, to: day.window.end, by: WeatherTimeline.step) {
            let scene = timeline.scene(at: instant, in: day)
            let parts = (theme == .dial ? DialHomeSky.shown(scene) : scene).livingParts(theme)
            guard !rested.contains(parts) else { continue }
            rested.append(parts)
            touch.chosen.set(instant)
            try await Task.sleep(nanoseconds: 450_000_000)
        }
        touch.blow(left: false, y: 260, with: timeline.scene(at: timeline.now, in: day))
        try await Task.sleep(nanoseconds: 500_000_000)
        // As the screen shows it, layers and all.
        if let folder = ProcessInfo.processInfo.environment["HESTIA_SNAPSHOT_DIR"] {
            let image = UIGraphicsImageRenderer(size: Self.size).image { _ in show.window.drawHierarchy(in: show.window.bounds, afterScreenUpdates: false) }
            try image.pngData()?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(theme.rawValue)-sky-live.png"))
        }
        var graphs = 0
        for draws in [LivingHours.draws, LivingRing.draws, LivingDays.draws] { draws.seen = { _ in graphs += 1 } }
        defer { for draws in [LivingHours.draws, LivingRing.draws, LivingDays.draws] { draws.seen = nil } }
        let seen = touch.store.drawn
        let handles = touch.handles.drawn
        #expect(touch.hasHandles && handles > 1)
        #expect(rested.count <= LivingSkyTouch.keeps)
        #expect(seen > 0)
        for minutes in (stride(from: 0.0, to: 1430, by: 11).map { $0 }).reversed() {
            let point = Self.place(day.window.start.addingTimeInterval(minutes * 60), timeline, day, theme)
            Self.move(touch, point, from: point, timeline, day, theme)
            show.view.setNeedsLayout()
            show.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 6_000_000)
        }
        touch.end(timeline: timeline, day: day)
        #expect(touch.store.drawn == seen)
        #expect(graphs == 0)
        touch.play()
        // Its start and its stop sometimes draw the graph and the days once
        // more (#183); its steps in between never may.
        try await Task.sleep(nanoseconds: 700_000_000)
        let started = graphs
        try await Task.sleep(nanoseconds: 1_800_000_000)
        #expect(touch.isPlaying)
        #expect(graphs == started)
        touch.stop()
        try await Task.sleep(nanoseconds: 400_000_000)
        #expect(touch.store.drawn == seen)
        #expect(graphs <= 4)
        #expect(touch.handles.drawn == handles)
    }

    /// Whatever the hour, the day's handles were drawn ahead, and stay when
    /// other days were looked at.
    @Test(arguments: Theme.allCases)
    func everyHandleOfTheDayIsDrawnAhead(theme: Theme) async {
        let (timeline, touch) = (Self.timeline(), LivingSkyTouch())
        func missing(_ day: WeatherTimeline.Day) -> Int {
            stride(from: day.window.start, through: day.window.end, by: 60).filter { instant in
                let kind = timeline.body(at: instant).kind
                let picture = LivingHandle.picture(kind, light: timeline.scene(at: instant, in: day).light, theme: theme, scale: 2)
                return picture.map { touch.handles.tile($0) == nil } ?? false
            }.count
        }
        for index in [0, 1, 2, 0] {
            await touch.prepare(timeline.days[index], of: timeline, theme: theme, scale: 2)
            #expect(missing(timeline.days[index]) == 0)
            for isDark in [true, false] { #expect(touch.handles.tile(LivingHandle.streaks(theme, isDark: isDark)) != nil) }
        }
        #expect(touch.handles.bytes < 8 * 1_048_576, "\(touch.handles.bytes)")
    }

    /// The next report may bring the place, and with it the Moon.
    @Test(.tags(.good)) func aNewReportsMoonIsDrawnWhileTheScreenIsOpen() async throws {
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 21, minute: 40))!
        let full = SampleWeather.report(now: now, hours: 150)
        let without = WeatherReport(now: full.now, hours: full.hours, days: full.days, provider: full.provider, fetchedAt: now, attribution: full.attribution)
        let (before, after) = (WeatherTimeline(without, now: now, calendar: .current), WeatherTimeline(full, now: now, calendar: .current))
        let touch = LivingSkyTouch()
        let show = try Self.show(.frame, before, touch)
        defer { show.window.isHidden = true }
        #expect(try await comesTrue { touch.hasHandles })
        guard case .moon = after.body(at: now).kind else { Issue.record("no Moon"); return }
        let picture = try #require(LivingHandle.picture(after.body(at: now).kind, light: .night, theme: .frame, scale: show.window.traitCollection.displayScale))
        #expect(touch.hasHandles && touch.handles.tile(picture) == nil)
        (show.window.rootViewController as? UIHostingController<AnyView>)?.rootView = Self.page(.frame, after, touch)
        #expect(try await comesTrue { touch.handles.tile(picture) != nil })
    }

    // MARK: The graph

    /// The reports the graph has to stay readable with (#171).
    nonisolated static let graphs = [
        "dry", "rain", "one-wet-hour", "snow", "frost", "flat", "chance-only", "amount-only", "missing-hours", "steep",
    ]

    private static func graph(_ name: String) -> WeatherTimeline {
        var report = SampleWeather.report(now: now, hours: 48)
        report.hours = report.hours.enumerated().map { index, found in
            var hour = found
            (hour.condition, hour.precipitationAmount, hour.precipitationChance) = (.cloudy, 0, 0)
            func wet(_ condition: WeatherCondition, _ amount: Double?, _ chance: Double?) {
                (hour.condition, hour.precipitationAmount, hour.precipitationChance) = (condition, amount, chance)
            }
            switch name {
            case "rain": wet(.rain, [2.4, 12.7, 0.4, 0, 8][index % 5], 0.9)
            case "one-wet-hour": if index == 5 { wet(.rain, 0.6, 0.7) }
            case "snow":
                wet(.snow, 1.3, 0.9)
                hour.temperature -= 12
            case "frost": hour.temperature -= 20
            case "flat": hour.temperature = 3
            case "chance-only": wet(.rain, nil, [1, 0.9, 0.6][index % 3])
            // What the owner's Home Assistant gives.
            case "amount-only": wet(index % 7 < 4 ? .rain : .cloudy, index % 7 < 4 ? 0.3 * Double(1 + index % 4) : 0, nil)
            // Three degrees an hour, up and down.
            case "steep": hour.temperature = Double(abs(index % 8 - 4)) * 3 - 6
            default: break
            }
            return hour
        }
        if name == "missing-hours" { report.hours.removeSubrange(4..<11) }
        return WeatherTimeline(report, now: now, calendar: .current)
    }

    /// Every word, bar and band of the strip, and the mark wherever it goes.
    @Test(.tags(.good), arguments: Theme.allCases.filter { $0 != .dial }, graphs)
    func nothingInTheGraphLiesOverAnother(theme: Theme, name: String) throws {
        let timeline = Self.graph(name)
        let day = timeline.days[0]
        let layout = LivingLayout(size: Self.size, theme: theme)
        let graph = layout.graph(day, trace: timeline.temperature)
        let band = WarningDays.Band(hours: DateInterval(start: day.window.start, duration: 6 * 3600), level: .orange)
        var found: [LivingHours.Placed] = []
        LivingHours.plan.seen = { found = $0 }
        defer {
            LivingHours.plan.seen = nil
            AppText.use(.system)
        }
        for (language, region) in [(AppLanguage.english, "RS"), (.russian, "RS"), (.english, "US"), (.russian, "US")] {
            let locale = language.locale(over: Locale(identifier: "en_\(region)"))
            let expectedUnit = WeatherText.rainParts(1, locale: locale).unit
            AppText.use(language)
            let strip = LivingHours(
                look: WeatherLook(theme), layout: layout, day: day, trace: timeline.temperature, falls: timeline.rain(of: day),
                dry: timeline.dryStretches(of: day),
                bands: [band], calendar: .current, locale: locale
            )
            found = []
            let renderer = ImageRenderer(content: strip.appLanguage(language).frame(width: layout.cardWidth, height: LivingLayout.cardHeight))
            #expect(renderer.uiImage != nil)
            let note = "\(theme.rawValue) \(name) \(language) \(region)"
            let card = CGRect(x: 0, y: 0, width: layout.cardWidth, height: LivingLayout.cardHeight)
            let words = found.filter { $0.kind != .bar && $0.kind != .band }
            #expect(words.contains { $0.kind == .temperature } && words.contains { $0.kind == .hour }, "\(note)")
            for (index, one) in found.enumerated() {
                #expect(card.contains(one.rect), "\(note): \(one.kind) \(one.text) \(one.rect)")
                for other in found.dropFirst(index + 1) where !(one.kind == .bar && other.kind == .bar) {
                    #expect(!one.rect.intersects(other.rect), "\(note): \(one.kind) \(one.text) over \(other.kind) \(other.text)")
                }
            }
            // The line, and the mark that runs along it.
            for instant in stride(from: day.window.start, to: day.window.end, by: 300) {
                guard let value = timeline.temperature.value(at: instant) else { continue }
                let mark = CGRect(x: graph.x(instant) - 7, y: graph.y(value) - 7, width: 14, height: 14)
                // A figure's box has its descender's room under the digits.
                for one in words where one.rect.insetBy(dx: 0, dy: 1).intersects(mark) {
                    Issue.record("\(note): the mark at \(instant) over \(one.kind) \(one.text)")
                }
                // The pointer's time, as wide as a 12-hour one (#174).
                let time = CGRect(
                    x: LivingPointer.capsuleLeft(graph.x(instant), width: 84, in: card.width), y: LivingPointer.capsuleTop,
                    width: 84, height: LivingPointer.capsuleHeight
                )
                #expect(card.insetBy(dx: 4, dy: 0).contains(time), "\(note)")
                #expect(time.minX <= graph.x(instant) && graph.x(instant) <= time.maxX, "\(note)")
                for one in found where one.rect.insetBy(dx: 0, dy: 1).intersects(time) {
                    Issue.record("\(note): the time at \(instant) over \(one.kind) \(one.text) \(one.rect)")
                }
                for one in found where one.kind == .bar || one.kind == .band {
                    #expect(!one.rect.intersects(mark), "\(note): the mark over a \(one.kind)")
                }
            }
            let dry = found.filter { $0.kind == .dry }.count
            let figures = found.filter { $0.kind == .figure }.map(\.text)
            let units = found.filter { $0.kind == .unit }.map(\.text)
            // Every bar and stub that has an amount or a chance says it.
            let bars = WeatherChart.rainBars(day.hours)
            let falls = timeline.rain(of: day)
            let named = day.hours.indices.filter { index in
                let isWet = if case .wet = falls[index] { true } else { false }
                return (bars[index] > 0 || isWet) && WeatherChart.rainFigure(day.hours[index]) != nil
            }.count
            #expect(figures.count == named, "\(note): \(figures.count) of \(named)")
            switch name {
            case "dry", "frost", "flat", "steep", "missing-hours": #expect(dry == 1 && figures.isEmpty && units.isEmpty, "\(note)")
            case "one-wet-hour": #expect(dry == 0 && figures.count == 1 && units.count == 1, "\(note): \(figures)")
            case "chance-only": #expect(dry == 0 && units == ["%"] && figures.count > 12, "\(note): \(figures)")
            default: #expect(dry == 0 && units == [expectedUnit] && figures.count > 8, "\(note): \(units) \(figures)")
            }
        }
    }

    // MARK: Data and words

    /// Without hours there is nothing to drag or to play.
    @Test(arguments: Theme.allCases)
    func aDayWithoutHoursOffersNoHandleAndNoPlay(theme: Theme) throws {
        func words(_ hours: Int) throws -> Set<String> {
            var report = SampleWeather.report(now: Self.now, hours: 150)
            report.hours = Array(report.hours.prefix(hours))
            let timeline = WeatherTimeline(report, now: Self.now, calendar: .current)
            let show = try Self.show(theme, timeline, LivingSkyTouch())
            defer { show.window.isHidden = true }
            show.view.layoutIfNeeded()
            RunLoop.main.run(until: .now + 0.3)
            return Set(AccessibilityTree.elements(in: show.view).compactMap(\.accessibilityLabel))
        }
        let tree = try AccessibilityTree()
        defer { tree.close() }
        let (without, with) = (try words(0), try words(150))
        let new = with.subtracting(without)
        #expect(new.contains(String(localized: "24 hours", bundle: .app, locale: .app)))
        #expect(new.contains(String(localized: "Time of the forecast", bundle: .app, locale: .app)))
    }

    /// The words keep 4.5:1 over every sky, by the same measure as Home's.
    @Test(arguments: Theme.allCases)
    func theReadingStandsOutFromEverySky(theme: Theme) throws {
        let layout = LivingLayout(size: Self.size, theme: theme)
        let words = theme == .dial
            ? CGRect(x: layout.center.x - 170, y: layout.center.y - 130, width: 340, height: 250)
            : CGRect(x: 38, y: 26, width: 520, height: 296)
        for (index, found) in Self.scenes().enumerated() {
            let scene = theme == .dial ? DialHomeSky.shown(found) : found
            let renderer = ImageRenderer(content: HeaderScenery(
                scene: scene, height: Self.size.height, showsCity: theme != .dial, theme: theme, stage: layout.stage(insets: EdgeInsets())
            ).environment(\.headerMotion, .snapshot).frame(width: Self.size.width, height: Self.size.height))
            let shades = try HeaderSceneryTests.luminances(#require(renderer.cgImage), in: words)
            let ink = theme == .frame ? scene.ink.text : WeatherLook(theme).ink
            let (light, condition) = HeaderSceneryTests.looks[index]
            let worst = HeaderSceneryTests.worst(ink, over: shades)
            #expect(worst >= 4.5, "\(theme.rawValue) \(light.rawValue) \(condition): \(worst)")
        }
    }

    @Test func aFingersGustIsFeltOnceAndCrossesOnce() async throws {
        let (touch, view) = (LivingSkyTouch(), SkyPushView(frame: CGRect(origin: .zero, size: Self.size)))
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.addSubview(view)
        window.isHidden = false
        defer { window.isHidden = true }
        touch.blow(left: true, y: 200, with: HeaderSceneryTests.scene(.day, .clear))
        let tile = HeaderArt.draw(LivingHandle.streaks(.frame, isDark: false))
        #expect(tile != nil && touch.push?.count == 1)
        view.show(touch.push, tile: tile)
        view.show(touch.push, tile: tile)
        #expect(view.crossing == 1)
        #expect(try await comesTrue { view.crossing == 0 })
    }

    /// The second gust starts anew; the first no longer slows it or speeds it up.
    @Test func aSecondGustTakesThePlaceOfTheFirst() async throws {
        let view = BeltView(frame: .zero)
        view.hurry(SkyPush(count: 1, left: true, y: 0, helps: true))
        #expect(try await comesTrue { view.belt.speed == 3 })
        view.hurry(SkyPush(count: 2, left: true, y: 0, helps: true))
        #expect(try await comesTrue { view.belt.speed == 5 })
        var paces: [Float] = [5]
        #expect(try await comesTrue {
            if view.belt.speed != paces.last { paces.append(view.belt.speed) }
            return view.belt.speed == 1
        })
        #expect(paces == paces.sorted(by: >), "\(paces)")
    }
}
