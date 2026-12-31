import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

private func on(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    utc.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour, minute: minute))!
}

/// Home's time scale (#112) on a page as the wall iPad shows it, moved through
/// the scroll view's own callbacks. Friday 11 September 2026; the plans are
/// made up.
@MainActor
@Suite(.serialized)
struct HomeScaleTests {
    /// What `GlanceScreen` and the display keep, without a calendar model.
    private final class Page: ObservableObject {
        @Published var reading = ReadingContext()
        @Published var now = on(11, 14, 35)
        @Published var width: CGFloat = 1024
        @Published var showsScale = true
        @Published var coverage = ScheduleCoverage.confirmed
        @Published var weather: WeatherReport?
        @Published var family = Family()
        var weatherOpened = 0
        /// Settings covers the page.
        @Published var isHeld = false
        /// Plans on top of the made-up ones.
        @Published var added: [CalendarEvent] = []
        /// The timelines built for the strip's days, by the day.
        var built: [Date] = []
        /// Every instant the page was given to read.
        var read: [Date] = []
        var rows: [String: CGRect] = [:]

        var day: Date { reading.day(now: now, calendar: utc) }
    }

    private static func event(_ id: String, _ start: Date, _ end: Date) -> CalendarEvent {
        CalendarEvent(
            id: id, title: id, start: start, end: end, isAllDay: false, calendarID: "home",
            color: EventColor(red: 0.2, green: 0.5, blue: 0.8)
        )
    }

    private static let events = [
        event("dentist", on(11, 9), on(11, 10)), event("work", on(11, 11), on(11, 17)),
        event("call", on(11, 13), on(11, 14)), event("swim", on(11, 18), on(11, 19)),
        event("train", on(12, 22), on(13, 6, 30)), event("market", on(14, 10), on(14, 11)),
    ] + (0..<14).map { event("busy \($0)", on(15, 8 + $0), on(15, 8 + $0, 40)) }
        + (0..<14).map { event("full \($0)", on(16, 8 + $0), on(16, 8 + $0, 40)) }

    private struct Screen: View {
        @ObservedObject var page: Page

        var body: some View {
            // As the panel under Settings is (#138).
            Held(isHeld: page.isHeld) {
                GlanceContent(
                    now: page.now, access: .granted, coverage: page.coverage,
                    days: Agenda.days(
                        page.family.events(HomeScaleTests.events, for: page.reading.member),
                        from: page.day, count: 1, now: page.now, calendar: utc
                    ),
                    calendar: utc, weather: page.weather,
                    family: page.family, members: page.family.members.map { MemberTile(member: $0) },
                    filter: page.reading.member,
                    openWeather: { page.weatherOpened += 1 },
                    tapMember: { page.reading.tap($0, in: page.family) },
                    step: { page.reading.step($0, now: page.now, calendar: utc) },
                    returnToToday: { page.reading.returnToToday() },
                    timeline: page.showsScale ? HomeTimeline(
                        HomeScaleTests.events + page.added, family: page.family, member: page.reading.member,
                        around: page.day, calendar: utc
                    ) { _, _ in .confirmed } : nil,
                    around: { day in
                        page.built.append(day)
                        return HomeTimeline(
                            HomeScaleTests.events + page.added, family: page.family, member: page.reading.member,
                            around: day, calendar: utc, margin: 0
                        ) { _, _ in .confirmed }
                    },
                    moment: page.reading.moment, selected: page.reading.selected,
                    scrub: {
                        page.read.append($0)
                        page.reading.scrub(to: $0, calendar: utc)
                    },
                    choose: { page.reading.select($0, at: $1, calendar: utc) }
                )
            }
            .equatable()
            .frame(width: page.width, height: 768)
            .frame(width: 1024, height: 768, alignment: .leading)
            .onPreferenceChange(HomeRowFrames.self) { page.rows = $0 }
            .ignoresSafeArea()
        }
    }

    private static func scale(in view: UIView) -> ScaleScrollView? {
        view as? ScaleScrollView ?? view.subviews.lazy.compactMap(scale).first
    }

    private static func show(_ body: @MainActor (Page, ScaleScrollView, UIView) async throws -> Void) async throws {
        let page = Page()
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1024, height: 768)
        let host = UIHostingController(rootView: Screen(page: page))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        try await settle { scale(in: host.view)?.bounds.width ?? 0 > 0 && !page.rows.isEmpty }
        try await body(page, try #require(scale(in: host.view)), host.view)
    }

    private static func settle(_ done: @MainActor () -> Bool) async throws {
        for _ in 0..<60 {
            try await Task.sleep(nanoseconds: 50_000_000)
            if done() { return }
        }
    }

    /// The instant really in the middle, by the offset.
    private static func middle(_ scale: ScaleScrollView) -> Date {
        scale.instant(at: scale.contentOffset.x + scale.bounds.width / 2)
    }

    private static func isAt(_ scale: ScaleScrollView, _ date: Date) -> Bool {
        // Offsets land on whole pixels, half a minute apart.
        abs(middle(scale).timeIntervalSince(date)) <= 60
    }

    /// A finger's drag by so many hours, in steps, without letting go.
    private static func drag(_ scale: ScaleScrollView, hours: Double, steps: Int = 20) {
        let from = scale.contentOffset.x
        let points = CGFloat(hours * TimeAxis.hourWidth(page: scale.bounds.width))
        for step in 1...steps { scale.contentOffset.x = from + points * CGFloat(step) / CGFloat(steps) }
    }

    /// Whether each point of a picture has a colour `matches` accepts.
    private static func pixels(
        _ image: CGImage, matches: @escaping (_ red: Int, _ green: Int, _ blue: Int) -> Bool
    ) throws -> (_ x: Int, _ y: Int) -> Bool {
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return { [pixels] x, y in
            let pixel = (y * width + x) * 4
            return pixels[pixel + 3] > 200 && matches(Int(pixels[pixel]), Int(pixels[pixel + 1]), Int(pixels[pixel + 2]))
        }
    }

    /// Whether each point of a picture has the plans' blue.
    private static func blues(_ image: CGImage) throws -> (_ x: Int, _ y: Int) -> Bool {
        try pixels(image) { red, _, blue in blue > red + 60 }
    }

    /// The share of the bars' lane that is drawn in an event's colour, on
    /// screen and not by `ImageRenderer`, which shows another view.
    private static func drawnBars(_ scale: ScaleScrollView) throws -> Double {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: scale.bounds.size, format: format).image { _ in
            scale.drawHierarchy(in: CGRect(origin: .zero, size: scale.bounds.size), afterScreenUpdates: false)
        }
        let image = try #require(picture.cgImage)
        let isBlue = try blues(image)
        let lane = Int(ScaleStrip.Layout(hasForecast: false).lane.top)..<min(Int(ScaleStrip.Layout(hasForecast: false).lane.top + ScaleStrip.Layout(hasForecast: false).lane.height), image.height)
        let blue = lane.reduce(0) { sum, y in sum + (0..<image.width).filter { isBlue($0, y) }.count }
        return Double(blue) / Double(lane.count * image.width)
    }

    /// The strip is drawn in pieces, and none paints over another, at
    /// whichever hour one ends.
    @Test(.tags(.good), arguments: [on(11, 6), on(11, 14), on(11, 22), on(12, 18), on(13, 2)])
    func everyPlanInSightIsDrawn(center: Date) throws {
        let width: CGFloat = 988
        let timeline = HomeTimeline(
            Self.events, family: Family(), member: nil, around: utc.startOfDay(for: center), calendar: utc
        ) { _, _ in .confirmed }
        let day = Agenda.days(Self.events, from: center, count: 1, now: center, calendar: utc)[0]
        let renderer = ImageRenderer(content: HomeScale(
            timeline: timeline, day: day, center: center, now: on(11, 14, 35), calendar: utc, scrub: HomeScrub(),
            read: { _ in }, choose: { _ in }
        ).environment(\.calendarScrolls, false).frame(width: width))
        renderer.scale = 2
        let isBlue = try Self.blues(try #require(renderer.cgImage))
        let axis = TimeAxis(origin: center, hourWidth: TimeAxis.hourWidth(page: width))
        var seen = 0
        for bar in timeline.bars {
            let x = width / 2 + axis.x(of: bar.start.addingTimeInterval(bar.end.timeIntervalSince(bar.start) / 2))
            // Clear of the faded edges, and of the cursor's line.
            guard x > 40, x < width - 40, abs(x - width / 2) > 4 else { continue }
            let y = ScaleStrip.Layout(hasForecast: false).lane.top + ScaleStrip.Layout(hasForecast: false).lane.height * (CGFloat(bar.row) + 0.5) / CGFloat(bar.rows)
            #expect(isBlue(Int(x * 2), Int(y * 2)), "\(bar.event.id)")
            seen += 1
        }
        #expect(seen > 0)
    }

    /// Drawn for real in the scroll view, on the wall's page and a wider one.
    @Test(arguments: [1024, 1180] as [CGFloat])
    func theBarsAreDrawnWhereverTheScaleGoes(width: CGFloat) async throws {
        try await Self.show { page, scale, _ in
            page.width = width
            try await Self.settle { scale.bounds.width > width - 60 }
            try await Task.sleep(nanoseconds: 400_000_000)
            #expect(try Self.drawnBars(scale) > 0.1)

            page.reading.scrub(to: on(13, 1), calendar: utc)
            try await Self.settle { Self.isAt(scale, on(13, 1)) }
            try await Task.sleep(nanoseconds: 400_000_000)
            #expect(try Self.drawnBars(scale) > 0.1)
        }
    }

    /// The strip runs under the page's side margins, to the screen's edges.
    @Test(arguments: [1024, 960] as [CGFloat])
    func theScaleReachesBothEdges(width: CGFloat) async throws {
        try await Self.show { page, scale, view in
            page.width = width
            try await Self.settle { scale.bounds.width == width }
            #expect(scale.convert(scale.bounds, to: view).minX == 0 && scale.bounds.width == width)
        }
    }

    /// A picture wider than a Metal texture is not drawn at all, though the
    /// test above still finds it.
    @Test(.tags(.good)) func noPictureOfTheScaleIsWiderThanATexture() async throws {
        try await Self.show { page, scale, _ in
            page.width = 1366
            try await Self.settle { scale.bounds.width > 1300 }
            try await Task.sleep(nanoseconds: 200_000_000)
            func below(_ layer: CALayer) -> [CALayer] {
                (layer.sublayers ?? []).flatMap { [$0] + below($0) }
            }
            // Below the strip's own view, which holds the pictures.
            let widths = scale.subviews.flatMap { below($0.layer) }.map { $0.bounds.width * 2 }
            #expect(widths.reduce(0, +) > 8192 && widths.allSatisfy { $0 <= 4096 }, "\(widths)")
        }
    }

    // MARK: The days drawn ahead

    /// The strip's days are drawn once the page has been still for a moment.
    private static func prepared(_ scale: ScaleScrollView, to day: Date) async throws {
        try await settle { scale.drawnDays.contains(day) }
        try await Task.sleep(nanoseconds: 700_000_000)
    }

    /// The days drawn while `body` ran.
    private static func draws(_ body: @MainActor () async throws -> Void) async throws -> [Date] {
        var drawn: [Date] = []
        ScaleDayStrip.draws.seen = { drawn.append($0) }
        defer { ScaleDayStrip.draws.seen = nil }
        try await body()
        try await Task.sleep(nanoseconds: 400_000_000)
        return drawn
    }

    @Test func aWeekEachSideIsDrawnWhileTheScaleRests() async throws {
        try await Self.show { _, scale, _ in
            try await Self.prepared(scale, to: on(18))
            #expect(scale.drawnDays == Set((4...18).map { on($0) }), "\(scale.drawnDays.sorted())")
        }
    }

    @Test func aDayCrossedInsideThemBuildsAndDrawsNothing() async throws {
        try await Self.show { page, scale, _ in
            page.weather = SampleWeather.report(now: page.now, calendar: utc)
            try await Self.prepared(scale, to: on(18))
            page.built = []
            let drawn = try await Self.draws {
                scale.scrollViewWillBeginDragging(scale)
                Self.drag(scale, hours: 24)
                try await Task.sleep(nanoseconds: 200_000_000)
                Self.drag(scale, hours: 48)
            }
            #expect(drawn.isEmpty, "\(drawn)")
            // Only past the far edge, a day at a time.
            #expect(page.built.allSatisfy { $0 > on(18) || $0 < on(4) }, "\(page.built)")
            #expect(page.read.isEmpty)
        }
    }

    @Test func aFlickPastTheDrawnDaysStillShowsItsDay() async throws {
        try await Self.show { _, scale, _ in
            try await Self.prepared(scale, to: on(18))
            scale.scrollViewWillBeginDragging(scale)
            Self.drag(scale, hours: 240, steps: 3)
            #expect(Set([20, 21, 22].map { on($0) }).isSubset(of: scale.drawnDays), "\(scale.drawnDays.sorted())")
            #expect(scale.drawnDays.count <= 15)
        }
    }

    /// A tap on Now or a row, after flings that went far off.
    @Test func comingBackFromFarOffFindsThePageDrawn() async throws {
        try await Self.show { page, scale, _ in
            try await Self.prepared(scale, to: on(18))
            scale.scrollViewWillBeginDragging(scale)
            Self.drag(scale, hours: 600, steps: 50)
            scale.go(to: on(11, 14, 35), animated: false)
            #expect(Set((9...13).map { on($0) }).isSubset(of: scale.drawnDays), "\(scale.drawnDays.sorted())")
            #expect(scale.markedDays == [on(10), on(11), on(12)], "\(scale.markedDays)")
        }
    }

    private static func late(_ day: Int) -> CalendarEvent {
        event("late \(day)", on(day, 20), on(day, 21))
    }

    @Test func plansThatChangeAtRestRedrawTheirDrawnDay() async throws {
        try await Self.show { page, scale, _ in
            try await Self.prepared(scale, to: on(18))
            let drawn = try await Self.draws {
                page.added = [Self.late(17)]
                try await Task.sleep(nanoseconds: 1_500_000_000)
            }
            #expect(Set(drawn) == [on(17)], "\(drawn)")
        }
    }

    @Test func plansThatChangeUnderAFingerShowAtOnce() async throws {
        try await Self.show { page, scale, _ in
            try await Self.prepared(scale, to: on(18))
            scale.scrollViewWillBeginDragging(scale)
            Self.drag(scale, hours: 120)
            let drawn = try await Self.draws { page.added = [Self.late(16)] }
            // Its own, and past the far edge one more for the way ahead.
            #expect(drawn.contains(on(16)) && drawn.allSatisfy { $0 == on(16) || $0 > on(18) }, "\(drawn)")
        }
    }

    /// The minute's tick mid-drag: no timeline is built in the same turn.
    @Test func aPageUpdateUnderAFingerBuildsNothingAtOnce() async throws {
        try await Self.show { _, scale, _ in
            try await Self.prepared(scale, to: on(18))
            scale.scrollViewWillBeginDragging(scale)
            Self.drag(scale, hours: 120)
            let old = scale.strip
            var built: [Date] = []
            let around = { (day: Date) -> HomeTimeline? in
                built.append(day)
                return HomeTimeline(
                    Self.events, family: Family(), member: nil, around: day, calendar: utc, margin: 0
                ) { _, _ in .confirmed }
            }
            scale.show(ScaleStrip(
                timeline: old.timeline, day: old.day, axis: old.axis, now: old.now.addingTimeInterval(60),
                calendar: old.calendar, locale: old.locale
            ), around: around)
            #expect(built.isEmpty, "\(built)")
            try await Self.settle { built.count >= 3 }
            #expect(built.count == 3, "\(built)")
        }
    }

    /// Drawn ahead or with the page, a day that begins as an event ends is
    /// the same picture, so it isn't drawn again.
    @Test func aDayIsTheSamePictureFromEitherTimeline() throws {
        let events = [Self.event("evening", on(11, 22), on(12, 0))]
        func strip(margin: Int) -> ScaleStrip {
            let timeline = HomeTimeline(
                events, family: Family(), member: nil, around: on(12, 0), calendar: utc, margin: margin
            ) { _, _ in .confirmed }
            return ScaleStrip(
                timeline: timeline, day: on(12, 0), axis: TimeAxis(origin: timeline.span.start, hourWidth: 20),
                now: on(20, 12), calendar: utc, locale: .app
            )
        }
        let page = strip(margin: 2)
        let single = strip(margin: 0)
        let fromPage = try #require(page.picture(of: on(12, 0), in: page.timeline))
        let alone = try #require(page.picture(of: on(12, 0), in: single.timeline))
        #expect(fromPage == alone)
    }

    /// A change `Held` keeps from the page under Settings (#138) reaches the
    /// days drawn ahead when it is let go: none keeps its old content.
    @Test func daysDrawnAheadFollowAChangeMadeWhileThePageWasHeld() async throws {
        try await Self.show { page, scale, _ in
            try await Self.prepared(scale, to: on(18))
            let held = try await Self.draws {
                page.isHeld = true
                // The draw on the way in has the days drawn again, one to a turn.
                try await Task.sleep(nanoseconds: 1_500_000_000)
                page.added = [Self.late(17)]
                try await Task.sleep(nanoseconds: 1_500_000_000)
            }
            #expect(held.isEmpty, "\(held)")
            let released = try await Self.draws {
                page.isHeld = false
                try await Task.sleep(nanoseconds: 1_500_000_000)
            }
            #expect(Set(released) == [on(17)], "\(released)")
        }
    }

    @Test func pastMidnightTheDrawnDaysGoOnWithToday() async throws {
        try await Self.show { page, scale, _ in
            try await Self.prepared(scale, to: on(18))
            page.now = on(12, 0, 1)
            try await Self.prepared(scale, to: on(19))
            #expect(scale.drawnDays == Set((5...19).map { on($0) }), "\(scale.drawnDays.sorted())")
        }
    }

    // MARK: What is known

    /// "Nothing later" is only for a day whose calendars are all known: the
    /// day's rows may be lessons alone.
    @Test func aDayNotReadYetIsNotSaidToBeOver() async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        try await Self.show { page, _, view in
            @MainActor func said() -> [String] {
                AccessibilityTree.elements(in: view).flatMap { [$0.accessibilityLabel, $0.accessibilityValue].compactMap { $0 } }
            }
            let nothing = String(localized: "Nothing later this day", bundle: .app, locale: .app)
            let unread = String(localized: "Not loaded yet", bundle: .app, locale: .app)
            page.reading.scrub(to: on(11, 21), calendar: utc)
            try await Self.settle { said().contains { $0.contains(nothing) } }
            // The list's line, and the scale's value after the day and time.
            #expect(said().contains(nothing))
            #expect(said().contains { $0.hasSuffix(", \(nothing)") })

            page.coverage = ScheduleCoverage(parts: [.init(name: "", standing: .checking)])
            try await Self.settle { !said().contains { $0.contains(nothing) } }
            #expect(!said().contains { $0.contains(nothing) })
            #expect(said().contains(unread))
            #expect(said().contains { $0.hasSuffix(", \(unread)") })
        }
    }

    /// A lane whose plans may be missing has no track at all, and no line
    /// either: only a known one looks like a free day.
    @Test(arguments: [ScheduleCoverage.Standing.confirmed, .missing, .old(asOf: nil)])
    func onlyAKnownLaneHasATrack(standing: ScheduleCoverage.Standing) throws {
        let day = on(11, 0)
        let coverage = standing == .confirmed
            ? ScheduleCoverage.confirmed : ScheduleCoverage(parts: [.init(name: "", standing: standing)])
        let timeline = HomeTimeline(
            [], family: Family(), member: nil, around: day, calendar: utc
        ) { _, _ in coverage }
        let strip = ScaleStrip(
            timeline: timeline, day: day, axis: TimeAxis(origin: timeline.span.start, hourWidth: 20),
            now: on(20, 12), calendar: utc, locale: .app
        )
        let renderer = ImageRenderer(content: strip.frame(width: strip.width, height: strip.layout.height))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        // Also the faint ones: any ink at all on the lane's edge or middle.
        var alpha = [UInt8](repeating: 0, count: image.width * image.height * 4)
        try alpha.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(
                data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        let top = Int(strip.layout.lane.top)
        for y in [top, top + Int(strip.layout.rowHeight) / 2, top + Int(strip.layout.rowHeight) - 1] {
            // Between two hours' ticks, away from any midnight.
            let inked = (0..<30).filter { alpha[(y * image.width + 985 + $0) * 4 + 3] > 0 }
            if standing == .confirmed {
                #expect(inked.count == 30, "row \(y)")
            } else {
                #expect(inked.isEmpty, "row \(y)")
            }
        }
    }

    // MARK: Lanes (#113)

    /// Made-up people; the first has the sample plans' calendar.
    private static func members(_ count: Int) -> Family {
        Family(members: (0..<count).map {
            FamilyMember(name: "Person \($0 + 1)", color: $0, picture: .default, calendars: [$0 == 0 ? "home" : "none \($0)"])
        })
    }

    /// Eight lanes and the household's still leave the agenda on the wall's page.
    @Test func eightLanesKeepTheAgendaInReach() async throws {
        try await Self.show { page, scale, _ in
            page.weather = SampleWeather.report(now: page.now, calendar: utc)
            page.family = Self.members(8)
            try await Self.settle { scale.bounds.height > 200 }
            let top = try #require(page.rows["work"]?.minY)
            // Nine lanes under the forecast.
            #expect(scale.bounds.height == 222)
            #expect(top < 768 - 150, "\(top)")
        }
    }

    @Test func aPersonalViewIsOneLaneAtTheSameTime() async throws {
        try await Self.show { page, scale, _ in
            page.family = Self.members(3)
            try await Self.settle { scale.bounds.height > 100 }
            let everyone = scale.bounds.height
            page.reading.scrub(to: on(11, 16), calendar: utc)
            try await Self.settle { Self.isAt(scale, on(11, 16)) }

            page.reading.tap(page.family.members[0].id, in: page.family)
            try await Self.settle { scale.bounds.height < everyone }
            #expect(scale.bounds.height < everyone)
            #expect(page.reading.moment == on(11, 16) && Self.isAt(scale, on(11, 16)))

            page.reading.tap(page.family.members[0].id, in: page.family)
            try await Self.settle { scale.bounds.height == everyone }
            #expect(scale.bounds.height == everyone && Self.isAt(scale, on(11, 16)))
        }
    }

    /// A day opened by an arrow stands at its first plan, which is another
    /// for each person: the switch keeps the time instead.
    @Test func aSwitchOnAnOpenedDayKeepsTheTime() async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        try await Self.show { page, scale, view in
            page.family = Self.members(2)
            page.reading.show(on(14), now: page.now, calendar: utc)
            try await Self.settle { Self.isAt(scale, on(14, 10)) }
            // The second person has nothing that day.
            let name = try #require(AccessibilityTree.elements(in: view).first {
                $0.accessibilityLabel?.contains("Person 2") == true && $0.accessibilityTraits.contains(.button)
            })
            #expect(name.accessibilityActivate())
            try await Self.settle { page.reading.member != nil && scale.bounds.height < 60 }
            #expect(page.reading.member == page.family.members[1].id)
            #expect(Self.isAt(scale, on(14, 10)) && page.day == on(14))
        }
    }

    /// The only lane under Everyone is still somebody's.
    /// Read just after a midnight, a name still stands over the day before:
    /// what is under it is that day's track.
    @Test func aNameStandsOnTheTrackOfTheDayUnderIt() {
        let known = [DateInterval(start: on(12), end: on(13))]
        // 1200 points are 30 hours, so 01:00 has the midnight 40 left of the middle.
        #expect(LaneGround.tracks(known, at: on(12, 1), page: 1200) == [560 ... 1520])
        #expect(LaneGround.tracks(known, at: on(12, 20), page: 1200) == [-200 ... 760])
    }

    @Test func aSoleMembersLaneUnderEveryoneIsNamed() {
        let family = Self.members(1)
        let timeline = HomeTimeline(
            [], family: family, member: nil, around: on(11), calendar: utc
        ) { owner, _ in owner == .household ? ScheduleCoverage(parts: []) : .confirmed }
        #expect(timeline.lanes.count == 1)
        let said = ScaleLaneText.spoken(
            timeline.lanes, day: 2, at: on(11, 12), family: family, now: on(11, 14), calendar: utc
        )
        #expect(said?.hasPrefix("Person 1: ") == true)
    }

    /// An all-day plan is a recorded one, and a bell with no length is on for
    /// its minute, as in the agenda.
    @Test func aLaneSpeaksAllDayPlansAndOnesWithoutALength() throws {
        let family = Self.members(2)
        let trip = CalendarEvent(
            id: "trip", title: "trip", start: on(11), end: on(12), isAllDay: true, calendarID: "none 1",
            color: EventColor(red: 0, green: 0, blue: 0)
        )
        let timeline = HomeTimeline(
            [trip, Self.event("bell", on(11, 12), on(11, 12))], family: family, member: nil,
            around: on(11), calendar: utc
        ) { owner, _ in owner == .household ? ScheduleCoverage(parts: []) : .confirmed }
        let locale = Locale(identifier: "en")
        func said(_ day: Int, _ time: Date) -> String? {
            ScaleLaneText.spoken(
                timeline.lanes, day: day, at: time, family: family, now: on(11, 14), calendar: utc, locale: locale
            )
        }
        let nothing = String(localized: "Nothing recorded", bundle: .app, locale: locale)
        let allDay = String(localized: "all day", bundle: .app, locale: locale)
        #expect(said(2, on(11, 12)) == "Person 1: bell; Person 2: trip (\(allDay))")
        #expect(said(3, on(12, 12)) == "Person 1: \(nothing); Person 2: \(nothing)")
    }

    /// In a break, with an all-day plan too, a student is still at school.
    @Test func aBreakIsSchoolWhateverElseTheDayHolds() throws {
        let family = FamilySample.school()
        let mila = FamilySample.mila
        let day = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 11))!
        let party = CalendarEvent(
            id: "party", title: "party", start: day, end: day.addingTimeInterval(86_400), isAllDay: true,
            calendarID: mila.calendars[0], color: EventColor(red: 0, green: 0, blue: 0)
        )
        let timeline = HomeTimeline(
            [party], family: family, member: nil, around: day, calendar: .current
        ) { _, _ in .confirmed }
        let lessons = family.lessons(on: day, for: mila.id, calendar: .current)
        let locale = Locale(identifier: "en")
        let said = try #require(ScaleLaneText.spoken(
            timeline.lanes, day: 2, at: lessons[0].end.addingTimeInterval(60), family: family, now: day,
            calendar: .current, locale: locale
        ))
        let school = String(localized: "School", bundle: .app, locale: locale)
        let allDay = String(localized: "all day", bundle: .app, locale: locale)
        #expect(said.contains("Mila: \(school), party (\(allDay))"))
    }

    /// Colour and place alone don't say whose a lane is.
    @Test func eachLaneIsSpokenByName() async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        try await Self.show { page, _, view in
            @MainActor func said() -> [String] {
                AccessibilityTree.elements(in: view).compactMap(\.accessibilityValue)
            }
            page.family = Self.members(2)
            page.reading.scrub(to: on(11, 12), calendar: utc)
            let nothing = String(localized: "Nothing recorded", bundle: .app, locale: .app)
            try await Self.settle { said().contains { $0.contains("Person 2") } }
            #expect(said().contains { $0.contains("Person 1: work; Person 2: \(nothing)") })
        }
    }

    /// A lane that couldn't be read is never said to hold nothing.
    @Test func anUnreadLaneSaysWhoseInsteadOfNothing() throws {
        let family = Self.members(2)
        let timeline = HomeTimeline(
            [], family: family, member: nil, around: on(11), calendar: utc
        ) { owner, _ in
            owner == .member(family.members[1].id)
                ? ScheduleCoverage(parts: [.init(name: "Person 2", standing: .missing)])
                : owner == .household ? ScheduleCoverage(parts: []) : .confirmed
        }
        let locale = Locale(identifier: "en")
        let said = try #require(ScaleLaneText.spoken(
            timeline.lanes, day: 2, at: on(11, 12), family: family, now: on(11, 14), calendar: utc, locale: locale
        ))
        let line = try #require(CoverageText.line(
            timeline.lanes[1].coverage[2], now: on(11, 14), calendar: utc, locale: locale
        ))
        let nothing = String(localized: "Nothing recorded", bundle: .app, locale: locale)
        #expect(said == "Person 1: \(nothing); Person 2: \(line)")
    }

    // MARK: Following the clock

    @Test func opensAtNowAndFollowsTheClock() async throws {
        try await Self.show { page, scale, _ in
            #expect(Self.isAt(scale, page.now))
            page.now = on(11, 14, 36)
            try await Self.settle { Self.isAt(scale, on(11, 14, 36)) }
            #expect(abs(Self.middle(scale).timeIntervalSince(on(11, 14, 36))) < 60)
            #expect(page.read.isEmpty)

            page.now = on(12, 0, 1)
            try await Self.settle { Self.isAt(scale, on(12, 0, 1)) }
            #expect(Self.isAt(scale, on(12, 0, 1)))
        }
    }

    @Test(.tags(.good)) func theClockDoesNotMoveABrowsedScale() async throws {
        try await Self.show { page, scale, _ in
            scale.scrollViewWillBeginDragging(scale)
            Self.drag(scale, hours: -4)
            page.now = on(11, 14, 36)
            try await Task.sleep(nanoseconds: 100_000_000)
            // Held by the finger.
            #expect(Self.isAt(scale, on(11, 10, 35)))
            scale.scrollViewDidEndDragging(scale, willDecelerate: false)
            let moment = try #require(page.reading.moment)

            for minute in 37..<40 {
                page.now = on(11, 14, minute)
                try await Task.sleep(nanoseconds: 60_000_000)
            }
            #expect(page.reading.moment == moment)
            #expect(Self.isAt(scale, moment))
        }
    }

    /// The rail puts the scale away while it still glides. What the glide had
    /// not told the page yet is dropped, and the scale comes back with the page.
    @Test func aScalePutAwayMidGlideComesBackWithThePage() async throws {
        try await Self.show { page, scale, view in
            scale.scrollViewWillBeginDragging(scale)
            Self.drag(scale, hours: 5)
            let read = page.read
            page.showsScale = false
            try await Self.settle { Self.scale(in: view) == nil }
            // UIKit may still say that the glide is over.
            scale.scrollViewDidEndDecelerating(scale)
            #expect(page.read == read)

            page.showsScale = true
            try await Self.settle { Self.scale(in: view)?.bounds.width ?? 0 > 0 }
            let back = try #require(Self.scale(in: view))
            #expect(page.reading == ReadingContext())
            #expect(Self.isAt(back, page.now))
            page.reading.scrub(to: on(12, 9), calendar: utc)
            try await Self.settle { Self.isAt(back, on(12, 9)) }
            #expect(Self.isAt(back, on(12, 9)))
        }
    }

    // MARK: Dragging

    /// Friday to Monday and back past where it began: the page is given
    /// nothing while the scale moves, and one instant where it ends.
    @Test func aDragReadsOnlyWhereItEnds() async throws {
        try await Self.show { page, scale, _ in
            scale.scrollViewWillBeginDragging(scale)
            for _ in 0..<36 {
                Self.drag(scale, hours: 2, steps: 12)
                try await Task.sleep(nanoseconds: 4_000_000)
            }
            // Straight back, faster than the page can follow.
            Self.drag(scale, hours: -96, steps: 60)
            scale.scrollViewDidEndDragging(scale, willDecelerate: true)
            #expect(page.read.isEmpty)
            scale.scrollViewDidEndDecelerating(scale)
            #expect(page.read.count == 1)
            #expect(page.reading.day(now: page.now, calendar: utc) == on(10))
        }
    }

    @Test func todayIsReadWholeOnceTheScaleLeavesNow() async throws {
        try await Self.show { page, scale, _ in
            #expect(page.rows["dentist"] == nil && page.rows["work"] != nil)
            scale.scrollViewWillBeginDragging(scale)
            Self.drag(scale, hours: -5)
            scale.scrollViewDidEndDragging(scale, willDecelerate: false)
            try await Self.settle { page.rows["dentist"] != nil }
            #expect(Set(page.rows.keys) == ["dentist", "work", "call", "swim"])
        }
    }

    // MARK: The list waits (#118)

    private static func labels(_ view: UIView) -> [String] {
        AccessibilityTree.elements(in: view).compactMap(\.accessibilityLabel)
    }

    private static func heading(_ day: Date, _ page: Page) -> String {
        HomeDayText.heading(day, now: page.now, calendar: utc, locale: .app)
    }

    private static func button(_ label: String, in view: UIView) throws -> NSObject {
        try #require(AccessibilityTree.elements(in: view).first {
            $0.accessibilityLabel == label && $0.accessibilityTraits.contains(.button)
        })
    }

    private static func pause() async throws {
        try await Task.sleep(nanoseconds: 400_000_000)
    }

    /// The date follows the finger across a midnight; the rows wait, and come
    /// to the date once the scale is at rest.
    @Test func aDragAcrossAMidnightMovesTheDateAndHoldsTheList() async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        try await Self.show { page, scale, view in
            try await Self.pause()
            let rows = Set(page.rows.keys)
            scale.scrollViewWillBeginDragging(scale)
            Self.drag(scale, hours: 24)
            try await Self.settle { Self.labels(view).contains(Self.heading(on(12), page)) }
            try await Self.pause()
            #expect(Self.labels(view).contains(Self.heading(on(12), page)))
            #expect(Set(page.rows.keys) == rows && page.read.isEmpty)
            #expect(page.reading == ReadingContext())

            scale.scrollViewDidEndDragging(scale, willDecelerate: false)
            try await Self.settle { Set(page.rows.keys) == ["train"] }
            #expect(Set(page.rows.keys) == ["train"])
            #expect(page.day == on(12) && page.read.count == 1)
            #expect(Self.labels(view).contains(Self.heading(on(12), page)))
        }
    }

    @Test func aFlickAcrossTwoMidnightsReadsOnceWhereItStops() async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        try await Self.show { page, scale, view in
            scale.scrollViewWillBeginDragging(scale)
            Self.drag(scale, hours: 72)
            scale.scrollViewDidEndDragging(scale, willDecelerate: true)
            try await Self.pause()
            #expect(page.read.isEmpty)
            #expect(Self.labels(view).contains(Self.heading(on(14), page)))

            scale.scrollViewDidEndDecelerating(scale)
            try await Self.settle { Set(page.rows.keys) == ["market"] }
            #expect(Set(page.rows.keys) == ["market"])
            #expect(page.day == on(14) && page.read.count == 1)
        }
    }

    /// The system can take away the touch that stopped a glide.
    @Test func aCancelledTouchThatStoppedTheGlideEndsTheMovement() async throws {
        try await Self.show { page, scale, _ in
            scale.scrollViewWillBeginDragging(scale)
            Self.drag(scale, hours: 24)
            scale.scrollViewDidEndDragging(scale, willDecelerate: true)

            scale.touchesCancelled([], with: nil)
            try await Self.settle { page.day == on(12) && !scale.isDriven }
            #expect(page.day == on(12) && page.read.count == 1 && !scale.isDriven)
        }
    }

    /// A finger back on a gliding scale takes it on; one that only stops it
    /// ends the movement too, and the list comes then.
    @Test(arguments: [true, false])
    func aTouchBeforeTheScaleHasSettled(dragsOn: Bool) async throws {
        try await Self.show { page, scale, _ in
            scale.scrollViewWillBeginDragging(scale)
            Self.drag(scale, hours: 24)
            scale.scrollViewDidEndDragging(scale, willDecelerate: true)
            if dragsOn {
                scale.scrollViewWillBeginDragging(scale)
                Self.drag(scale, hours: 48)
                #expect(page.read.isEmpty)
                scale.scrollViewDidEndDragging(scale, willDecelerate: false)
            } else {
                scale.touchesEnded([], with: nil)
            }
            let day = dragsOn ? on(14) : on(12)
            try await Self.settle { page.day == day && !scale.isDriven }
            try await Self.pause()
            #expect(page.day == day && page.read.count == 1 && !scale.isDriven)
            #expect(Set(page.rows.keys) == [dragsOn ? "market" : "train"])
        }
    }

    /// The menu opening narrows the page, which stops a gliding scale without
    /// a word from UIKit: the list comes all the same.
    @Test(.tags(.good)) func aPageNarrowedMidGlideEndsTheMovement() async throws {
        try await Self.show { page, scale, _ in
            scale.scrollViewWillBeginDragging(scale)
            Self.drag(scale, hours: 24)
            scale.scrollViewDidEndDragging(scale, willDecelerate: true)
            try await Self.pause()
            #expect(page.read.isEmpty)

            page.width = 1024 - RailMetrics.width(screen: 1024)
            try await Self.settle { page.day == on(12) && !scale.isDriven }
            try await Self.pause()
            #expect(page.day == on(12) && page.read.count == 1 && !scale.isDriven)
            #expect(Set(page.rows.keys) == ["train"])
        }
    }

    /// An arrow steps from the day the date shows, not the one the list holds.
    @Test func anArrowMidGlideStepsFromTheDayShown() async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        try await Self.show { page, scale, view in
            scale.scrollViewWillBeginDragging(scale)
            Self.drag(scale, hours: 48)
            scale.scrollViewDidEndDragging(scale, willDecelerate: true)
            try await Self.pause()
            let next = String(localized: "Next day", bundle: .app, locale: .app)
            #expect(try Self.button(next, in: view).accessibilityActivate())
            try await Self.settle { Set(page.rows.keys) == ["market"] }
            #expect(page.day == on(14) && !scale.isDriven)
            #expect(Self.labels(view).contains(Self.heading(on(14), page)))
            #expect(Set(page.rows.keys) == ["market"])
        }
    }

    /// A row of the held list, chosen mid-glide, takes the date back with it.
    @Test func aChoiceMidGlideWinsOverTheGlide() async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        try await Self.show { page, scale, view in
            scale.scrollViewWillBeginDragging(scale)
            Self.drag(scale, hours: 48)
            scale.scrollViewDidEndDragging(scale, willDecelerate: true)
            try await Self.pause()
            scale.tapped(on(11, 11), 10)
            try await Self.settle { Self.isAt(scale, on(11, 11)) }
            try await Self.pause()
            #expect(page.day == on(11) && page.reading.moment == on(11, 11))
            #expect(Self.isAt(scale, on(11, 11)) && !scale.isDriven)
            #expect(Self.labels(view).contains(Self.heading(on(11), page)))
            #expect(page.rows["work"] != nil)
        }
    }

    @Test func aPersonPickedMidGlideStaysOnTheDayShown() async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        try await Self.show { page, scale, view in
            page.family = Self.members(2)
            try await Self.pause()
            let scale = try #require(Self.scale(in: view))
            scale.scrollViewWillBeginDragging(scale)
            Self.drag(scale, hours: 24)
            scale.scrollViewDidEndDragging(scale, willDecelerate: true)
            try await Self.pause()
            let name = try #require(AccessibilityTree.elements(in: view).first {
                $0.accessibilityLabel?.hasPrefix("Person 1") == true && $0.accessibilityTraits.contains(.button)
            })
            #expect(name.accessibilityActivate())
            try await Self.settle { page.reading.member != nil && Set(page.rows.keys) == ["train"] }
            #expect(page.reading.member != nil && page.day == on(12))
            #expect(Self.labels(view).contains(Self.heading(on(12), page)))
            #expect(Set(page.rows.keys) == ["train"])
        }
    }

    /// Midnight passes while the scale is held: at rest the date and the list
    /// are on the day under the cursor.
    @Test func theDayRollingOverMidGlideKeepsTheListWithTheDate() async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        try await Self.show { page, scale, view in
            scale.scrollViewWillBeginDragging(scale)
            Self.drag(scale, hours: 24)
            page.now = on(12, 0, 1)
            try await Self.pause()
            scale.scrollViewDidEndDragging(scale, willDecelerate: false)
            try await Self.settle { Set(page.rows.keys) == ["train"] }
            #expect(page.day == on(12) && Set(page.rows.keys) == ["train"])
            #expect(Self.labels(view).contains(Self.heading(on(12), page)))
        }
    }

    /// Today, pressed on a scale still gliding, wins over it.
    @Test func whateverTakesThePageElsewhereStopsAGlide() async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        try await Self.show { page, scale, view in
            scale.scrollViewWillBeginDragging(scale)
            Self.drag(scale, hours: 30)
            scale.scrollViewDidEndDragging(scale, willDecelerate: true)
            try await Self.pause()

            let back = String(localized: "Today", bundle: .app, locale: .app)
            #expect(try Self.button(back, in: view).accessibilityActivate())
            try await Self.settle { Self.isAt(scale, page.now) }
            #expect(Self.isAt(scale, page.now) && !scale.isDriven)

            // The glide's end, late, changes nothing.
            scale.scrollViewDidEndDecelerating(scale)
            try await Self.pause()
            #expect(page.reading == ReadingContext())
            #expect(Self.labels(view).contains(Self.heading(page.now, page)))
        }
    }

    // MARK: Choosing

    @Test func aRowCentresItsStartAndABarItsRow() async throws {
        try await Self.show { page, scale, view in
            let tree = try AccessibilityTree()
            defer { tree.close() }
            let row = try #require(AccessibilityTree.elements(in: view).first {
                $0.accessibilityLabel?.contains("work") == true && $0.accessibilityTraits.contains(.button)
            })
            #expect(row.accessibilityActivate())
            try await Self.settle { Self.isAt(scale, on(11, 11)) }
            #expect(Self.isAt(scale, on(11, 11)))
            #expect(page.reading.moment == on(11, 11) && page.reading.selected == "work")

            // The two on at one: the lower bar is the call's.
            scale.tapped(on(11, 13, 30), 25)
            try await Self.settle { Self.isAt(scale, on(11, 13)) }
            #expect(page.reading.selected == "call" && page.reading.moment == on(11, 13))
            #expect(Self.isAt(scale, on(11, 13)))

            // Nothing there: that hour.
            scale.tapped(on(11, 21, 10), 14)
            #expect(page.reading.selected == nil && page.reading.moment == on(11, 21, 10))
            // Moving the scale for a tap is no drag of its own.
            try await Task.sleep(nanoseconds: 500_000_000)
            #expect(page.read == [on(11, 21, 10)])
        }
    }

    /// Above the bars lies the forecast: a tap there opens the weather screen
    /// and leaves the time alone. The bars keep their taps under it.
    @Test func aTapOnTheForecastOpensTheWeather() async throws {
        try await Self.show { page, scale, _ in
            page.weather = SampleWeather.report(now: page.now, calendar: utc)
            try await Self.settle { scale.bounds.height > 100 }
            scale.tapped(on(11, 13, 30), -28)
            #expect(page.weatherOpened == 1 && page.reading.moment == nil)
            scale.tapped(on(11, 13, 30), 25)
            #expect(page.weatherOpened == 1 && page.reading.selected == "call")
            // The row of the days' names, between the two, is the scale's.
            let layout = ScaleStrip.Layout(hasForecast: true)
            let names = layout.dayNameY - layout.lane.top
            scale.tapped(on(12, 1), names)
            #expect(page.weatherOpened == 1 && page.day == on(12))
        }
    }

    /// A kept report passing its limit takes the forecast away while the
    /// scale stands elsewhere: nothing is left to drag up or down.
    @Test func losingTheForecastLeavesNothingToDragUpOrDown() async throws {
        try await Self.show { page, scale, _ in
            page.weather = SampleWeather.report(now: page.now, calendar: utc)
            page.reading.scrub(to: on(12, 9), calendar: utc)
            try await Self.settle { scale.bounds.height > 100 && Self.isAt(scale, on(12, 9)) }
            #expect(scale.contentSize.height == scale.bounds.height)
            page.weather = nil
            try await Self.settle { scale.bounds.height < 100 && scale.contentSize.height == scale.bounds.height }
            #expect(scale.contentSize.height == scale.bounds.height)
            #expect(Self.isAt(scale, on(12, 9)))
        }
    }

    @Test func aWetHourIsSpokenWithItsChance() {
        let cloudy = HourForecast(date: on(11, 18), temperature: 6, condition: .cloudy, precipitationChance: 0.7)
        let report = WeatherReport(
            now: WeatherNow(temperature: 6, condition: .cloudy), hours: [cloudy], days: [],
            provider: .sample, fetchedAt: on(11, 18)
        )
        let spoken = ForecastText.spoken(HomeForecastTrack(report, now: on(11, 18), calendar: utc).hour(at: on(11, 18)))
        #expect(spoken.contains(WeatherCondition.rain.title) && spoken.contains("70"))
    }

    /// The symbols are views laid over the drawing, which `ImageRenderer`'s
    /// pictures don't prove the scroll view shows.
    @Test func theForecastsSymbolsAreDrawnInTheScrollView() async throws {
        try await Self.show { page, scale, _ in
            page.weather = SampleWeather.report(now: page.now, calendar: utc)
            try await Self.settle { scale.bounds.height > 100 }
            try await Task.sleep(nanoseconds: 400_000_000)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let picture = UIGraphicsImageRenderer(size: scale.bounds.size, format: format).image { _ in
                scale.drawHierarchy(in: CGRect(origin: .zero, size: scale.bounds.size), afterScreenUpdates: false)
            }
            if let folder = ProcessInfo.processInfo.environment["HESTIA_SNAPSHOT_DIR"] {
                try picture.pngData()?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("scale-scrollview.png"))
            }
            let image = try #require(picture.cgImage)
            // The clouds' grey-blue, which nothing else on the strip has.
            let isCloud = try Self.pixels(image) { red, green, blue in
                abs(red - 130) < 14 && abs(green - 151) < 14 && abs(blue - 168) < 14
            }
            let row = Int(ScaleStrip.Layout.symbolY - 6)..<Int(ScaleStrip.Layout.symbolY + 6)
            #expect(row.reduce(0) { sum, y in sum + (0..<image.width).filter { isCloud($0, y) }.count } > 100)
        }
    }

    /// Without any weather the strip has no forecast to tap.
    @Test func withoutWeatherATapAboveTheBarsIsTheBars() async throws {
        try await Self.show { page, scale, _ in
            scale.tapped(on(11, 13, 30), -28)
            #expect(page.weatherOpened == 0 && page.reading.selected != nil)
        }
    }

    /// The night train on the morning it ends: choosing it keeps the day.
    @Test func anOvernightRowKeepsItsDay() async throws {
        try await Self.show { page, scale, _ in
            page.reading.scrub(to: on(13, 9), calendar: utc)
            try await Self.settle { Set(page.rows.keys) == ["train"] }
            scale.tapped(on(13, 3), 14)
            #expect(page.reading.moment == on(13) && page.reading.selected == "train")
            #expect(page.day == on(13))
        }
    }

    /// The last of a long day's rows comes into view, and the first again.
    @Test func theAgendaFollowsTheScale() async throws {
        try await Self.show { page, _, _ in
            page.reading.scrub(to: on(15, 20, 10), calendar: utc)
            func isInView(_ id: String) -> Bool {
                guard let row = page.rows[id] else { return false }
                return row.minY > 270 && row.maxY < 754
            }
            try await Self.settle { isInView("busy 12") }
            #expect(isInView("busy 12"))
            #expect(!isInView("busy 0"))

            page.reading.scrub(to: on(15, 8, 10), calendar: utc)
            try await Self.settle { isInView("busy 0") }
            #expect(isInView("busy 0"))
        }
    }

    // MARK: The page around it

    /// The rail opening narrows the page: the same instant and row stay.
    @Test func aNarrowerPageKeepsTheInstantAndTheRow() async throws {
        try await Self.show { page, scale, _ in
            page.reading.select("work", at: on(11, 11), calendar: utc)
            try await Self.settle { Self.isAt(scale, on(11, 11)) }
            let width = scale.bounds.width
            page.width = 1024 - RailMetrics.width(screen: 1024)
            try await Self.settle { scale.bounds.width < width }
            try await Task.sleep(nanoseconds: 100_000_000)
            #expect(scale.bounds.width < width)
            #expect(Self.isAt(scale, on(11, 11)))
            #expect(page.reading.moment == on(11, 11) && page.reading.selected == "work")
        }
    }

    @Test func anArrowOpensADayAtItsFirstEvent() async throws {
        try await Self.show { page, scale, _ in
            page.reading.step(3, now: page.now, calendar: utc)
            try await Self.settle { Self.isAt(scale, on(14, 10)) }
            #expect(Self.isAt(scale, on(14, 10)))
            // A free day, at noon; and a day far off.
            page.reading.step(3, now: page.now, calendar: utc)
            try await Self.settle { Self.isAt(scale, on(17, 12)) }
            #expect(Self.isAt(scale, on(17, 12)))
            page.reading.step(400, now: page.now, calendar: utc)
            let far = utc.date(byAdding: .day, value: 400, to: on(17, 12))!
            try await Self.settle { Self.isAt(scale, far) }
            #expect(Self.isAt(scale, far))
        }
    }

    /// The agenda keeps its one scroll view across days: making a new one at
    /// each day crossed held the wall's iPad up (#118).
    @Test func anotherDayStartsAtTheTopOfTheSameAgenda() async throws {
        try await Self.show { page, _, view in
            func agenda(_ view: UIView) -> UIScrollView? {
                if let scroll = view as? UIScrollView, !(scroll is ScaleScrollView) { return scroll }
                return view.subviews.lazy.compactMap(agenda).first
            }
            page.showsScale = false
            page.reading.open(CountdownDay(on(15, 0), calendar: utc), now: page.now, calendar: utc)
            try await Self.settle { page.rows["busy 0"] != nil }
            try await Task.sleep(nanoseconds: 300_000_000)
            let first = try #require(agenda(view))
            first.setContentOffset(CGPoint(x: 0, y: 250), animated: false)
            try await Task.sleep(nanoseconds: 200_000_000)
            #expect(first.contentOffset.y == 250)

            page.reading.step(1, now: page.now, calendar: utc)
            try await Self.settle { page.rows["full 0"] != nil && agenda(view)?.contentOffset.y == 0 }
            #expect(agenda(view) === first)
            #expect(agenda(view)?.contentOffset.y == 0)
        }
    }

    @Test func putAwayItLeavesTheDayAndTheAgenda() async throws {
        try await Self.show { page, _, view in
            page.reading.scrub(to: on(11, 9, 30), calendar: utc)
            try await Self.settle { page.rows["dentist"] != nil }
            page.showsScale = false
            try await Self.settle { Self.scale(in: view) == nil }
            #expect(Self.scale(in: view) == nil)
            #expect(page.rows["dentist"] != nil)
            #expect(page.reading.moment == on(11, 9, 30))
        }
    }

    /// VoiceOver steps by the half hour, through midnight.
    @Test func stepsWithoutADrag() async throws {
        try await Self.show { page, _, view in
            let tree = try AccessibilityTree()
            defer { tree.close() }
            @MainActor func scale() throws -> NSObject {
                let name = String(localized: "Time scale", bundle: .app, locale: .app)
                let found = AccessibilityTree.elements(in: view).first { $0.accessibilityLabel == name }
                return try #require(found)
            }
            #expect(try scale().accessibilityTraits.contains(.adjustable))
            #expect(try #require(try scale().accessibilityValue).contains("work"))
            try scale().accessibilityIncrement()
            #expect(page.reading.moment == on(11, 15))
            page.reading.scrub(to: on(11, 23, 40), calendar: utc)
            try await Task.sleep(nanoseconds: 100_000_000)
            try scale().accessibilityIncrement()
            #expect(page.day == on(12))
            try await Task.sleep(nanoseconds: 100_000_000)
            try scale().accessibilityDecrement()
            #expect(page.reading.moment == on(11, 23, 30))
        }
    }
}

/// The rail puts the scale away and brings it back.
@MainActor
struct ScaleSessionTests {
    private func model(_ defaults: UserDefaults? = nil) -> DisplayModel {
        DisplayModel(calendar: utc, now: { on(11, 12) }, defaults: defaults, onChange: { _ in })
    }

    @Test func isThereUntilPutAwayAndKeepsWhatIsRead() {
        let model = model()
        model.send(.touch)
        #expect(model.showsScale && model.scaleOnScreen)
        model.reading.tap(FamilySample.mila.id, in: FamilySample.family)
        model.reading.scrub(to: on(14, 9), calendar: utc)
        let reading = model.reading

        model.toggleScale()
        #expect(!model.showsScale)
        #expect(model.reading == reading)
        model.toggleScale()
        #expect(model.showsScale)
        #expect(model.reading == reading)
    }

    /// From another screen, or under the school week, the item brings it up.
    @Test func isBroughtUpFromElsewhere() {
        let model = model()
        model.show(.calendar)
        model.toggleScale()
        #expect(model.screen == .today && model.scaleOnScreen)

        model.toggleSchoolWeek(in: FamilySample.school())
        #expect(!model.scaleOnScreen)
        model.toggleScale()
        #expect(!model.reading.showsSchoolWeek && model.scaleOnScreen)

        model.openMember(FamilySample.mila.id)
        model.toggleScale()
        #expect(model.member == nil && model.scaleOnScreen)
    }

    @Test func theChoiceOutlivesALaunch() throws {
        let name = "HomeScaleTests"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(model(defaults).showsScale)
        model(defaults).toggleScale()
        #expect(!model(defaults).showsScale)
    }
}
