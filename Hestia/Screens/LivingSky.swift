import HestiaKit
import SwiftUI

/// Living sky (#154): the screen is the sky over the city. The sun, or the
/// Moon at night, is the handle that moves the time; in Dial it goes round a
/// ring of 24 hours. The hours lie under the city, the days on the right.
///
/// Light enough for the wall iPad: a finger moves the handle and the mark on the
/// graph and, every ten minutes of forecast, changes the reading and the scene.
/// The graph and the days are drawn only for another day or report.
struct LivingSky: View {
    /// What it opens at; the pictures for review open elsewhere.
    struct Opening {
        var day = 0
        /// Hours into the day's window.
        var hours: Double?
    }

    @Environment(\.weatherLook) private var look
    @Environment(\.headerMotion) private var motion
    @Environment(\.displayScale) private var scale
    let timeline: WeatherTimeline
    let age: WeatherRefresh.Age?
    let calendar: Calendar
    let warnings: [WeatherWarning]
    let openWarnings: () -> Void
    @StateObject private var touch: LivingSkyTouch

    /// `touch`: a test's own finger.
    init(
        timeline: WeatherTimeline, age: WeatherRefresh.Age?, calendar: Calendar, warnings: [WeatherWarning] = [],
        openWarnings: @escaping () -> Void = {}, opensAt: Opening = Opening(), touch: LivingSkyTouch? = nil
    ) {
        (self.timeline, self.age, self.calendar) = (timeline, age, calendar)
        (self.warnings, self.openWarnings) = (warnings, openWarnings)
        let day = timeline.days.first { $0.index == opensAt.day }
        let chosen = opensAt.hours.flatMap { day?.window.start.addingTimeInterval($0 * 3600) }
        _touch = StateObject(wrappedValue: touch ?? LivingSkyTouch(day: opensAt.day == 0 ? nil : day?.date, chosen: chosen))
    }

    var body: some View {
        let day = touch.open(in: timeline)
        let strip = WarningDays.Strip(warnings, on: day.date, now: timeline.now, calendar: calendar)
        GeometryReader { page in
            let layout = LivingLayout(size: page.size, theme: look.theme)
            ZStack(alignment: .topLeading) {
                LivingSkyNow(
                    chosen: touch.chosen, touch: touch, timeline: timeline, day: day, age: age, calendar: calendar,
                    layout: layout, insets: page.safeAreaInsets
                )
                if look.theme == .dial { ring(day, layout) } else { landscape(day, layout) }
                if let strip {
                    WarningStrip(warning: strip.warning, others: strip.others, when: strip.when, open: openWarnings)
                        .frame(width: layout.strip.width)
                        .offset(x: layout.strip.minX, y: layout.strip.minY)
                }
                // Paper has no card: its page hides the sky up to the edge.
                if look.isRuled {
                    look.page.frame(width: LivingLayout.panel + LivingLayout.margin).padding(.top, LivingLayout.top)
                        .offset(x: layout.edge).ignoresSafeArea(edges: .bottom)
                }
                LivingDays(
                    look: look, days: timeline.days, signs: WarningDays.levels(warnings, timeline: timeline, calendar: calendar),
                    chosen: day.index, calendar: calendar
                ) { touch.choose($0) }
                    .equatable()
                    .frame(width: LivingLayout.panel, height: page.size.height - LivingLayout.top - LivingLayout.margin)
                    .offset(x: layout.edge, y: LivingLayout.top)
            }
            .coordinateSpace(name: Self.space)
            // Any touch ends the play; its own button stands outside.
            .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in touch.stop() }, including: touch.isPlaying ? .all : .subviews)
            if !day.hours.isEmpty {
                LivingPlayButton(isPlaying: touch.isPlaying) { touch.isPlaying ? touch.stop() : touch.play() }
                    .frame(width: layout.playRoom, alignment: look.theme == .dial ? .leading : .trailing)
                    .offset(x: LivingLayout.margin, y: 20)
            }
        }
        // Ends with the screen.
        .task(id: touch.isPlaying) { await touch.run(timeline, day: day) }
        .task(id: Handles(window: day.window, report: timeline.report, theme: look.theme, scale: scale)) {
            if motion != .snapshot { await touch.prepare(day, of: timeline, theme: look.theme, scale: scale) }
        }
    }

    private func landscape(_ day: WeatherTimeline.Day, _ layout: LivingLayout) -> some View {
        ZStack(alignment: .topLeading) {
            if look.isRuled {
                Rectangle().fill(look.ink).frame(width: layout.edge, height: 1).offset(y: layout.ground)
            } else {
                RoundedRectangle(cornerRadius: look.radius).fill(look.card)
                    .frame(width: layout.cardWidth, height: LivingLayout.cardHeight)
                    .offset(x: LivingLayout.margin, y: layout.cardTop)
            }
            let falls = timeline.rain(of: day)
            if !day.hours.isEmpty { pointer(day, layout, falls: falls, layer: .under) }
            LivingHours(
                look: look, layout: layout, day: day, trace: timeline.temperature, falls: falls,
                dry: timeline.dryStretches(of: day), bands: WarningDays.bands(warnings, in: day.window), calendar: calendar, locale: .app
            )
            .equatable()
            .frame(width: layout.cardWidth, height: LivingLayout.cardHeight)
            .offset(x: LivingLayout.margin, y: layout.cardTop)
            if !day.hours.isEmpty {
                pointer(day, layout, falls: falls, layer: .over)
                finger(day, at: { layout.place($0, in: day, timeline: timeline) }) { point, _ in layout.date(at: point.x, in: day) }
                    .frame(width: layout.edge - 12, height: layout.cardTop + LivingLayout.cardHeight - layout.pathTop)
                    .offset(y: layout.pathTop)
                // Over the finger's zone: the Moon's words take their own tap.
                // The sun and the Moon themselves are in the sky, behind the city.
                LivingHandle(chosen: touch.chosen, finger: touch.finger, touch: touch, timeline: timeline, day: day, layer: .front) {
                    layout.place($0, in: day, timeline: timeline)
                }
            }
        }
    }

    private func pointer(_ day: WeatherTimeline.Day, _ layout: LivingLayout, falls: [RainOutlook?], layer: LivingPointer.Layer) -> some View {
        LivingPointer(
            chosen: touch.chosen, finger: touch.finger, timeline: timeline, day: day, graph: layout.graph(day, trace: timeline.temperature),
            isWet: LivingHours.isWet(day, falls: falls), timeZone: calendar.timeZone, layer: layer
        )
        .offset(x: LivingLayout.margin, y: layout.cardTop)
    }

    private func ring(_ day: WeatherTimeline.Day, _ layout: LivingLayout) -> some View {
        let ring = DayRing(window: day.window, calendar: calendar)
        return ZStack(alignment: .topLeading) {
            LivingRing(
                look: look, layout: layout, ring: ring, day: day, trace: timeline.temperature,
                bands: WarningDays.bands(warnings, in: day.window), locale: .app
            )
            .equatable()
            if !day.hours.isEmpty {
                finger(day, at: { layout.ringPlace(ring.turn($0)) }) { ring.date(turn: layout.turn(at: $0), from: $1) }
                    // The ring alone: inside it the sky is free.
                    .contentShape(layout.ringArea, eoFill: true)
                LivingHandle(chosen: touch.chosen, finger: touch.finger, touch: touch, timeline: timeline, day: day) { layout.ringPlace(ring.turn($0)) }
            }
        }
    }

    /// Where a finger moves the time. `date`: what lies at a point, seen from
    /// where the finger was before.
    private func finger(_ day: WeatherTimeline.Day, at place: @escaping (Date) -> CGPoint, date: @escaping (CGPoint, Date?) -> Date) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                    .onChanged { touch.move($0.location, from: $0.startLocation, timeline: timeline, day: day, place: place, date: date) }
                    .onEnded { _ in touch.end(timeline: timeline, day: day) }
            )
            .accessibilityElement()
            .accessibilityLabel(Text("Time of the forecast"))
            .accessibilityAdjustableAction { touch.step($0 == .increment ? 1 : -1, timeline: timeline, day: day) }
    }

    fileprivate static let space = "living sky"

    /// What the handle's pictures depend on.
    private struct Handles: Equatable {
        let window: DateInterval
        let report: WeatherReport
        let theme: Theme
        let scale: CGFloat
    }
}

// MARK: The finger

/// The day that is open, the instant a finger chose, and the day's play.
@MainActor
final class LivingSkyTouch: ObservableObject {
    /// Its midnight, so the day stays the one opened when the date changes; nil
    /// is today, whichever day that is.
    @Published private var date: Date?
    @Published private(set) var isPlaying = false
    /// The Moon's words, after a tap on it.
    @Published var tellsMoon = false
    @Published private(set) var push: SkyPush?
    /// In steps of ten minutes; nil is where the day opens.
    let chosen: Live<Date?>
    /// The handle follows the finger, and the play, between the steps.
    let finger = Live<Date?>(nil)
    /// The sky's pictures, let go with the screen. Looks share the city and
    /// the clouds, so a day's worth of them is far less than so many times one.
    let store = HeaderArtStore(keeps: keeps)
    /// The looks of a changeable day; Frame's take some 45 MB on the wall iPad.
    static let keeps = 10
    /// The handle's suns and Moons and the finger's streaks, drawn ahead for
    /// the open day; a few days of them.
    let handles = HeaderArtStore(keeps: 4)
    /// Set once the first day's are drawn: until then there is no handle yet.
    @Published private(set) var hasHandles = false

    /// What a finger that is down is doing.
    private struct Grip {
        /// How far from the handle's middle it took hold, in time.
        let slip: TimeInterval
        let isOnHandle: Bool
        var hasMoved = false
        var last: Date?
    }
    private var grip: Grip?

    /// Hours of the day in a second of play.
    static let pace = 2.4

    init(day: Date? = nil, chosen: Date? = nil) {
        date = day
        self.chosen = Live(chosen)
    }

    /// Midnight may take away the day that was open.
    func open(in timeline: WeatherTimeline) -> WeatherTimeline.Day {
        timeline.days.first { $0.date == date } ?? timeline.days[0]
    }

    /// The day already open goes back to where it opens: today, to now.
    func choose(_ day: WeatherTimeline.Day) {
        stop()
        finger.set(nil)
        chosen.set(nil)
        tellsMoon = false
        let new = day.index == 0 ? nil : day.date
        guard new != date else { return }
        date = new
        Log.display.notice("weather day \(day.index, privacy: .public)")
    }

    /// Takes the handle where it is touched; anywhere else the time jumps there.
    func move(
        _ point: CGPoint, from start: CGPoint, timeline: WeatherTimeline, day: WeatherTimeline.Day,
        place: (Date) -> CGPoint, date: (CGPoint, Date?) -> Date
    ) {
        stop()
        if grip == nil {
            let shown = timeline.shown(chosen.value, in: day)
            let handle = place(shown)
            let isOnHandle = hypot(start.x - handle.x, start.y - handle.y) < 44
            let slip = isOnHandle ? date(start, shown).timeIntervalSince(shown) : 0
            grip = Grip(slip: abs(slip) < 3 * 3600 ? slip : 0, isOnHandle: isOnHandle, last: isOnHandle ? shown : nil)
        }
        guard var grip else { return }
        // A tap on the handle isn't a drag yet.
        if grip.isOnHandle, !grip.hasMoved, hypot(point.x - start.x, point.y - start.y) < 6 { return }
        grip.hasMoved = true
        let wanted = date(point, grip.last).addingTimeInterval(-grip.slip)
        grip.last = wanted
        self.grip = grip
        if tellsMoon { tellsMoon = false }
        show(wanted, timeline: timeline, day: day)
    }

    func end(timeline: WeatherTimeline, day: WeatherTimeline.Day) {
        defer { grip = nil }
        finger.set(nil)
        guard let grip, grip.isOnHandle, !grip.hasMoved,
              case .moon = timeline.body(at: timeline.shown(chosen.value, in: day)).kind
        else { return }
        tellsMoon.toggle()
    }

    /// An hour on or back, for VoiceOver.
    func step(_ hours: Int, timeline: WeatherTimeline, day: WeatherTimeline.Day) {
        stop()
        show(timeline.shown(chosen.value, in: day).addingTimeInterval(Double(hours) * 3600), timeline: timeline, day: day)
        finger.set(nil)
    }

    /// The handle at `wanted` and the reading at the step nearest to it. Past
    /// the ends, and over hours nobody forecast, both stay at the reading.
    private func show(_ wanted: Date, timeline: WeatherTimeline, day: WeatherTimeline.Day) {
        let instant = timeline.instant(near: wanted, in: day)
        let isNear = abs(instant.timeIntervalSince(wanted)) <= WeatherTimeline.step
        finger.set(isNear ? wanted : instant)
        chosen.set(day.index == 0 && instant <= timeline.now ? nil : instant)
    }

    // MARK: The day's play

    func play() {
        tellsMoon = false
        isPlaying = true
        Log.display.notice("weather sky plays the day")
    }

    func stop() {
        guard isPlaying else { return }
        isPlaying = false
        finger.set(nil)
        Log.display.notice("weather sky stopped")
    }

    /// Goes through the day once, by the time that passed: a slow moment makes
    /// it jump, never longer. Ends when `stop` was called or the screen closed.
    func run(_ timeline: WeatherTimeline, day: WeatherTimeline.Day) async {
        guard isPlaying else { return }
        let first = timeline.instant(near: day.window.start, in: day)
        let last = timeline.instant(near: day.window.end, in: day)
        let began = CACurrentMediaTime()
        while isPlaying, !Task.isCancelled {
            let instant = min(first.addingTimeInterval((CACurrentMediaTime() - began) * Self.pace * 3600), last)
            show(instant, timeline: timeline, day: day)
            if instant == last { return stop() }
            try? await Task.sleep(nanoseconds: 33_000_000)
        }
        // The screen closed under it.
        if Task.isCancelled { stop() }
    }

    // MARK: A gust

    func blow(left: Bool, y: CGFloat, with scene: HeaderScene) {
        push = SkyPush(count: (push?.count ?? 0) + 1, left: left, y: y, helps: left == scene.blowsLeft)
        Log.display.notice("weather sky gust to the \(left ? "left" : "right", privacy: .public)")
    }

    /// Draws every handle and streak the day can show.
    func prepare(_ day: WeatherTimeline.Day, of timeline: WeatherTimeline, theme: Theme, scale: CGFloat) async {
        var (sky, moons) = (Array(Set([true, false].map { LivingHandle.streaks(theme, isDark: $0) })), [HeaderArt.Picture]())
        for instant in stride(from: day.window.start, through: day.window.end, by: WeatherTimeline.step) {
            let scene = timeline.scene(at: instant, in: day)
            guard let picture = LivingHandle.picture(timeline.body(at: instant).kind, light: scene.light, theme: theme, scale: scale) else { continue }
            if picture.part.isMoon {
                if !moons.contains(picture) { moons.append(picture) }
            } else if !sky.contains(picture) {
                sky.append(picture)
            }
        }
        // The store keeps Moons apart, one of a call.
        guard await handles.prepare(sky + moons.prefix(1)) else { return }
        for moon in moons.dropFirst() {
            guard await handles.prepare(sky + [moon]) else { return }
        }
        // Another day's may be new as well: the handle looks again.
        hasHandles = true
    }
}

// MARK: Where everything stands

struct LivingLayout: Equatable {
    static let margin: CGFloat = 22
    static let panel: CGFloat = 268
    /// The days start under the close button.
    static let top: CGFloat = 94
    /// The strip with the graph (#171).
    static let cardHeight: CGFloat = 220
    /// The water between the bank and the strip (#174).
    static let river: CGFloat = 31
    /// How high the sun gets over the horizon.
    static let climb: CGFloat = 68
    /// How far over the ground the handle's middle is at the horizon: among
    /// the roofs, so that the sun goes down behind the city.
    static let horizon: CGFloat = 10
    static let ringWidth: CGFloat = 26

    let size: CGSize
    let theme: Theme

    /// Where the days begin.
    var edge: CGFloat { size.width - Self.margin - Self.panel }
    var cardWidth: CGFloat { edge - 2 * Self.margin }
    var cardTop: CGFloat { size.height - Self.margin - Self.cardHeight }
    /// The city stands here.
    var ground: CGFloat { cardTop - Self.river }
    /// Under the words and the warning; a finger from here down moves the time.
    var pathTop: CGFloat { ground - Self.horizon - Self.climb - 30 }
    /// Where the words end.
    var words: CGFloat { 330 }
    var strip: CGRect {
        theme == .dial
            ? CGRect(x: Self.margin, y: size.height - 18 - WarningStrip.height, width: cardWidth, height: WarningStrip.height)
            : CGRect(x: 38, y: 330, width: edge - 60, height: WarningStrip.height)
    }
    var playRoom: CGFloat { cardWidth }

    /// The graph's first and last hour; on the left the bars' unit stands.
    private var left: CGFloat { 62 }
    private var right: CGFloat { edge - 46 }
    /// Of one hour.
    var hourWidth: CGFloat { (right - left) / 24 }

    func x(_ date: Date, in window: DateInterval) -> CGFloat {
        left + (right - left) * date.timeIntervalSince(window.start) / window.duration
    }

    func date(at x: CGFloat, in day: WeatherTimeline.Day) -> Date {
        day.window.start.addingTimeInterval(Double((x - left) / (right - left)) * day.window.duration)
    }

    func place(_ date: Date, in day: WeatherTimeline.Day, timeline: WeatherTimeline) -> CGPoint {
        CGPoint(x: x(date, in: day.window), y: ground - Self.horizon - Self.climb * timeline.body(at: date).height)
    }

    /// Day line's graph in the strip's own points, on the same hours as the handle.
    func graph(_ day: WeatherTimeline.Day, trace: WeatherTrace) -> DayLineLayout {
        DayLineLayout(
            size: CGSize(width: cardWidth, height: Self.cardHeight), day: day, trace: trace,
            places: .init(leading: left - Self.margin, trailing: cardWidth - (right - Self.margin), top: 56, bottom: 96, base: 136)
        )
    }

    // MARK: The ring

    var center: CGPoint { CGPoint(x: edge / 2, y: size.height * 0.458) }
    /// Its middle line; the hours stand outside.
    var radius: CGFloat { min(edge / 2 - 118, size.height / 2 - 144) }

    func ringPlace(_ turn: Double, radius: CGFloat? = nil) -> CGPoint {
        let (angle, radius) = (turn * 2 * .pi - .pi / 2, radius ?? self.radius)
        return CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
    }

    func turn(at point: CGPoint) -> Double {
        let turn = atan2(point.y - center.y, point.x - center.x) / (2 * .pi) + 0.25
        return turn - turn.rounded(.down)
    }

    /// Where a finger finds the ring: wider than it is drawn.
    var ringArea: Path {
        var path = Path()
        for radius in [radius - 48, radius + 48] {
            path.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
        }
        return path
    }

    func stage(insets: EdgeInsets) -> LivingStage {
        LivingStage(
            theme: theme, size: CGSize(width: size.width, height: size.height + insets.bottom), top: insets.top,
            ground: ground, words: words, edge: edge
        )
    }
}

// MARK: The sky and its reading

/// The scene of the chosen instant, the handle in it and the words over it.
private struct LivingSkyNow: View {
    @Environment(\.weatherLook) private var look
    @Environment(\.headerMotion) private var motion
    @Environment(\.headerEffects) private var effects
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var chosen: Live<Date?>
    @ObservedObject var touch: LivingSkyTouch
    let timeline: WeatherTimeline
    let day: WeatherTimeline.Day
    let age: WeatherRefresh.Age?
    let calendar: Calendar
    let layout: LivingLayout
    let insets: EdgeInsets

    @State private var hasBlown = false

    var body: some View {
        let instant = timeline.shown(chosen.value, in: day)
        let found = timeline.scene(at: instant, in: day)
        let scene = look.theme == .dial ? DialHomeSky.shown(found) : found
        let ink = look.theme == .frame ? scene.ink.text : look.ink
        let stage = layout.stage(insets: insets)
        ZStack(alignment: .topLeading) {
            HeaderScenery(
                scene: scene, height: stage.size.height, showsCity: look.theme != .dial, theme: look.theme, stage: stage,
                store: touch.store, name: "weather sky", settle: 0.12, behindCity: handle
            )
            .ignoresSafeArea()
            if motion != .snapshot {
                SkyPushStreaks(tile: touch.handles.tile(LivingHandle.streaks(look.theme, isDark: scene.palette.isDark)), push: touch.push).allowsHitTesting(false)
            }
            Color.clear.contentShape(Rectangle()).gesture(gust(scene))
            words(instant, scene)
                .foregroundColor(ink)
        }
        .environment(\.skyPush, touch.push)
        .skySigns(moon: nil, wind: timeline.reading(at: instant)?.air, height: nil, moonInset: 0, look: look, isWindBelow: look.theme == .dial)
    }

    private var handle: AnyView? {
        guard look.theme != .dial, !day.hours.isEmpty else { return nil }
        return AnyView(LivingHandle(chosen: chosen, finger: touch.finger, touch: touch, timeline: timeline, day: day, layer: .sky) {
            layout.place($0, in: day, timeline: timeline)
        })
    }

    /// Once for each time the finger goes across.
    private func gust(_ scene: HeaderScene) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { drag in
                guard !hasBlown, abs(drag.translation.width) > 60, abs(drag.translation.width) > abs(drag.translation.height) else { return }
                hasBlown = true
                guard HeaderScenery.moves(motion, reduceMotion: reduceMotion, savesPower: ProcessInfo.processInfo.isLowPowerModeEnabled, effects: effects)
                else { return }
                touch.blow(left: drag.translation.width < 0, y: drag.location.y, with: scene)
            }
            .onEnded { _ in hasBlown = false }
    }

    @ViewBuilder private func words(_ instant: Date, _ scene: HeaderScene) -> some View {
        let reading = timeline.reading(at: instant)
        let isSummary = day.index > 0 && day.hours.isEmpty
        if look.theme == .dial {
            VStack(spacing: 0) {
                Text(verbatim: time(instant)).font(look.text(22, weight: .medium))
                WeatherAgeMark(age: age, font: look.text(16, weight: .medium), tint: look.ink)
                if isSummary {
                    LivingSummary(summary: day.summary).padding(.top, 14)
                } else if let reading {
                    Text(verbatim: degrees(reading.temperature)).font(look.number(128)).padding(.vertical, -10)
                    Text(reading.condition.title).font(look.heading(26))
                    facts(reading, ink: look.ink).padding(.top, 14)
                } else {
                    Text(verbatim: ForecastText.unavailable).font(look.heading(28)).padding(.top, 14)
                }
                // The ring is narrow down here: two lines, not one.
                if day.hours.isEmpty { LivingNoHours(isToday: day.index == 0).frame(width: 250).padding(.top, isSummary ? 18 : -14) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(width: 2 * layout.radius - 84)
            .frame(width: layout.edge, height: 2 * layout.radius)
            .offset(y: layout.center.y - layout.radius)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 16) {
                    Text(verbatim: time(instant)).font(look.text(22))
                    WeatherAgeMark(age: age, font: look.text(16), tint: look.theme == .frame ? scene.ink.text : look.ink)
                }
                .frame(height: 28)
                if isSummary {
                    LivingSummary(summary: day.summary).padding(.top, 20)
                } else if let reading {
                    Text(verbatim: degrees(reading.temperature)).font(look.number(168)).frame(height: 176)
                    Text(reading.condition.title).font(look.heading(34)).frame(height: 44)
                    facts(reading, ink: look.theme == .frame ? scene.ink.text : look.ink).frame(height: 40).padding(.top, 2)
                } else {
                    Text(verbatim: ForecastText.unavailable).font(look.heading(34)).padding(.top, 20)
                }
            }
            .lineLimit(1)
            .frame(width: layout.edge - 76, alignment: .leading)
            .padding(.leading, 38)
            .padding(.top, 26)
        }
    }

    /// One line; round Dial's middle, what falls goes under it.
    @ViewBuilder private func facts(_ reading: WeatherReading, ink: Color) -> some View {
        // Frame's and Paper's graph names what falls by the hour (#171).
        let isInGraph = look.theme != .dial && !day.hours.isEmpty
        let rain = isInGraph || reading.rain == .dry ? nil : DayLineText.rain(reading.rain)
        if look.theme == .dial {
            VStack(spacing: 6) {
                HStack(spacing: 18) { feels(reading); wind(reading, ink) }
                if let rain { LivingFact(label: rain.label, value: rain.value) }
            }
            // Rain that starts mustn't move the figure.
            .frame(height: 64, alignment: .top)
        } else {
            HStack(spacing: 24) {
                feels(reading)
                wind(reading, ink)
                if let rain { LivingFact(label: rain.label, value: rain.value) }
            }
        }
    }

    @ViewBuilder private func feels(_ reading: WeatherReading) -> some View {
        if let feelsLike = reading.feelsLike {
            LivingFact(label: String(localized: "Feels like", bundle: .app, locale: .app), value: degrees(feelsLike))
        }
    }

    @ViewBuilder private func wind(_ reading: WeatherReading, _ ink: Color) -> some View {
        if let wind = reading.wind {
            HStack(spacing: 8) {
                if let air = reading.air { WindsockView(wind: air, stripe: look.line, line: ink, height: 30, isFine: look.isRuled) }
                LivingFact(
                    label: timeline.windIsGusts ? String(localized: "Gusts", bundle: .app, locale: .app) : String(localized: "Wind", bundle: .app, locale: .app),
                    value: WeatherText.wind(wind, locale: .app)
                )
            }
            .windSign()
        }
    }

    /// "Now, 14:35", "Tomorrow, 03:00"; a day without hours has no time to say.
    /// Where the pointer tells the time, the word alone (#174).
    private func time(_ instant: Date) -> String {
        if look.theme != .dial, !day.hours.isEmpty {
            return instant <= timeline.now ? String(localized: "Now", bundle: .app, locale: .app) : DayLineText.day(instant, now: timeline.now, calendar: calendar)
        }
        if instant <= timeline.now {
            return "\(String(localized: "Now", bundle: .app, locale: .app)), \(hourText(timeline.now, timeZone: calendar.timeZone))"
        }
        let name = DayLineText.day(instant, now: timeline.now, calendar: calendar)
        return day.hours.isEmpty ? name : "\(name), \(hourText(instant, timeZone: calendar.timeZone))"
    }
}

/// "Feels like 4°" on one line.
private struct LivingFact: View {
    @Environment(\.weatherLook) private var look
    let label: String
    let value: String

    var body: some View {
        (Text(verbatim: "\(label) ").font(look.text(18, weight: .medium)) + Text(verbatim: value).font(look.text(20)).monospacedDigit())
            .fixedSize()
    }
}

/// A day known only as a whole; the days on the right say how warm it gets.
private struct LivingSummary: View {
    @Environment(\.weatherLook) private var look
    let summary: DayForecast?

    var body: some View {
        VStack(alignment: look.theme == .dial ? .center : .leading, spacing: 12) {
            Text(summary?.condition.title ?? ForecastText.unavailable).font(look.heading(40))
            if let summary, let chance = summary.precipitationChance {
                LivingFact(label: DayLineText.chance(of: summary.condition.precipitation ?? .rain), value: DayLineText.percent(chance))
            }
        }
    }
}

private struct LivingNoHours: View {
    @Environment(\.weatherLook) private var look
    let isToday: Bool

    var body: some View {
        Text(isToday ? "No hourly forecast from this source." : "No hourly forecast for this day from this source.")
            .font(look.text(17, weight: .medium))
            // Dial's stands on its light, not on a card.
            .foregroundColor(look.theme == .dial ? DialHomeSky.mute : look.mute)
            .multilineTextAlignment(.center)
            .lineLimit(3)
    }
}

/// The sun, the Moon or, while neither is up, a plain knob.
struct LivingHandle: View {
    /// Frame's and Paper's sun and Moon are behind the city, so that they rise
    /// and set there; the knob and the Moon's words stay in front of it.
    enum Layer {
        case all, sky, front
    }

    @Environment(\.weatherLook) private var look
    @Environment(\.displayScale) private var scale
    @Environment(\.headerMotion) private var motion
    @ObservedObject var chosen: Live<Date?>
    @ObservedObject var finger: Live<Date?>
    @ObservedObject var touch: LivingSkyTouch
    let timeline: WeatherTimeline
    let day: WeatherTimeline.Day
    var layer = Layer.all
    let place: (Date) -> CGPoint

    var body: some View {
        let instant = finger.value ?? timeline.shown(chosen.value, in: day)
        let kind = timeline.body(at: instant).kind
        let scene = timeline.scene(at: instant, in: day)
        let (at, ink) = (place(instant), look.theme == .frame ? scene.ink.text : look.ink)
        let isShown = layer == .all || (layer == .sky) == (kind != .none)
        ZStack(alignment: .topLeading) {
            ZStack {
                if look.theme == .dial { Circle().fill(look.page).frame(width: 58, height: 58) }
                disc(kind, scene)
                if look.theme != .dial {
                    // Paper's rays leave room only inside the sun.
                    HStack(spacing: look.theme == .paper && kind == .sun ? 12 : 74) {
                        Image(systemName: "chevron.left")
                        Image(systemName: "chevron.right")
                    }
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(ink.opacity(0.85))
                    .opacity(Self.arrows(timeline.body(at: instant), fromTower: at.x - LivingStage.tower(look.theme)))
                }
            }
            .frame(width: 220, height: 220)
            .offset(x: at.x - 110, y: at.y - 110)
            .opacity(isShown ? 1 : 0)
            .allowsHitTesting(false)
            if layer != .sky, touch.tellsMoon, case .moon(let phase) = kind {
                SkySignWords(lines: SkySignText.moon(phase), look: look)
                    .alignmentGuide(.leading) { size in
                        // Beside it, on the side with room.
                        at.x < 380 ? -(at.x + 42) : size.width + 42 - at.x
                    }
                    .alignmentGuide(.top) { size in size.height / 2 - at.y }
                    .onTapGesture { touch.tellsMoon = false }
                    .transition(.opacity)
                    .task {
                        try? await Task.sleep(nanoseconds: 5_000_000_000)
                        if !Task.isCancelled { touch.tellsMoon = false }
                    }
            }
        }
        .accessibilityHidden(true)
    }

    /// How strong the arrows beside the handle are: gone before the city cuts
    /// them, as the sun and the Moon go down behind it, and beside the tower,
    /// which stands higher than they get. The knob is in front.
    nonisolated static func arrows(_ body: SkyBody, fromTower: CGFloat) -> Double {
        guard body.kind != .none else { return 1 }
        let overRoofs = LivingLayout.horizon + LivingLayout.climb * body.height - 56
        return min(max(min(overRoofs / 10, (abs(fromTower) - 70) / 16), 0), 1)
    }

    @ViewBuilder private func disc(_ kind: SkyBody.Kind, _ scene: HeaderScene) -> some View {
        // Clouds dim it, never so far that it can't be found.
        let strength = look.theme == .frame ? 0.7 + 0.3 * (1 - scene.clouds) : 1
        let picture = Self.picture(kind, light: scene.light, theme: look.theme, scale: scale)
        if kind == .sun, look.theme == .dial {
            Circle().fill(HeaderColor(0xFFD27A).color).frame(width: 44, height: 44)
        } else if let picture, let tile = motion == .snapshot ? HeaderArt.draw(picture) : touch.handles.tile(picture) {
            Image(decorative: tile.image, scale: CGFloat(tile.image.width) / tile.size.width)
                .opacity(strength)
                .background {
                    // Its disc hides the sky's lines behind the sun.
                    if kind == .sun {
                        Circle().fill(look.theme == .frame ? HeaderColor(0xE9D9A6).color : look.page)
                            .frame(width: look.theme == .frame ? 56 : 60, height: look.theme == .frame ? 56 : 60)
                    }
                }
        } else if picture == nil || touch.hasHandles {
            Circle().fill(look.card).overlay(Circle().strokeBorder(look.ink, lineWidth: 3))
                .frame(width: look.theme == .dial ? 36 : 44, height: look.theme == .dial ? 36 : 44)
        }
    }

    /// The handle's picture; none for a plain knob and for Dial's round sun.
    static func picture(_ kind: SkyBody.Kind, light: HeaderScene.Light, theme: Theme, scale: CGFloat) -> HeaderArt.Picture? {
        let part: HeaderArt.Part
        switch kind {
        case .none: return nil
        case .sun:
            guard theme != .dial else { return nil }
            part = theme == .frame ? .sun(light) : .sketch(.sun(.paper))
        case .moon(let phase):
            let step = Int((phase.elongation / HeaderArt.moonStep).rounded())
            part = theme == .frame ? .moon(step: step) : .sketch(.moon(theme, step: step))
        }
        return HeaderArt.picture(part, height: HeaderArt.designHeight * (theme == .dial ? 1.1 : 1.5), scale: scale)
    }

    /// What a finger's gust draws across the sky.
    static func streaks(_ theme: Theme, isDark: Bool) -> HeaderArt.Picture {
        let part: HeaderArt.Part = theme == .paper ? .sketch(.gusts) : .gusts(onDark: theme == .dial || isDark)
        return HeaderArt.picture(part, height: HeaderArt.designHeight * 1.7, scale: 1)
    }
}

/// "24 hours", and "Stop" while it plays.
private struct LivingPlayButton: View {
    @Environment(\.weatherLook) private var look
    let isPlaying: Bool
    let act: () -> Void

    var body: some View {
        Button(action: act) {
            HStack(spacing: 10) {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill").font(.system(size: 16, weight: .bold))
                Text(isPlaying ? "Stop" : "24 hours").font(look.text(18))
            }
            .lineLimit(1)
            .padding(.horizontal, 20)
            .frame(height: 54)
            .foregroundColor(look.isRuled ? look.ink : look.onChosen)
            .background(look.isRuled ? look.page : look.chosen, in: Capsule())
            .overlay { if look.isRuled { Capsule().strokeBorder(look.ink, lineWidth: 1) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: The graph

/// The day under the city (#171): the temperature's line with a figure at every
/// third hour, what falls with its figures, and the hours. Drawn once a day.
struct LivingHours: View, Equatable {
    /// Counts the drawings, for tests.
    static let draws = ScaleDayStrip.Draws()
    /// Between the two rows of figures.
    static let row: CGFloat = 18

    /// Where each thing went, for the test that nothing lies over another.
    struct Placed {
        enum Kind: Equatable {
            case temperature, figure, unit, hour, dry, gap, bar, band
        }

        let kind: Kind
        let text: String
        let rect: CGRect
    }

    @MainActor final class Plan { var seen: (([Placed]) -> Void)? }
    static let plan = Plan()

    let look: WeatherLook
    let layout: LivingLayout
    let day: WeatherTimeline.Day
    let trace: WeatherTrace
    /// What falls in each hour, and the stretches known to be dry.
    let falls: [RainOutlook?]
    let dry: [DateInterval]
    let bands: [WarningDays.Band]
    let calendar: Calendar
    /// For the words; another language draws it again.
    let locale: Locale

    var body: some View {
        if day.hours.isEmpty {
            LivingNoHours(isToday: day.index == 0).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Canvas { context, size in
                Self.draws.seen?(day.date)
                let placed = draw(in: context, layout.graph(day, trace: trace))
                Self.plan.seen?(placed)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    /// Whether anything falls: bars, or the words that it is dry.
    static func isWet(_ day: WeatherTimeline.Day, falls: [RainOutlook?]) -> Bool {
        falls.contains { if case .wet = $0 { true } else { false } } || WeatherChart.rainBars(day.hours).contains { $0 > 0 }
    }

    private func draw(in context: GraphicsContext, _ graph: DayLineLayout) -> [Placed] {
        var placed: [Placed] = []
        /// Its middle at `middle`, kept inside the card.
        func rect(_ words: GraphicsContext.ResolvedText, _ middle: CGPoint) -> CGRect {
            let size = words.measure(in: graph.size)
            let x = min(max(middle.x, size.width / 2 + 2), graph.size.width - size.width / 2 - 2)
            return CGRect(x: x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height)
        }
        func put(_ words: GraphicsContext.ResolvedText, _ kind: Placed.Kind, _ text: String, at rect: CGRect) {
            // The pointer's line passes behind the words under it, not through.
            if kind == .figure || kind == .dry { context.fill(Path(rect.insetBy(dx: -2, dy: 1)), with: .color(look.card)) }
            context.draw(words, at: CGPoint(x: rect.midX, y: rect.midY))
            placed.append(Placed(kind: kind, text: text, rect: rect))
        }

        for band in bands {
            let (from, to) = (graph.x(band.hours.start), graph.x(band.hours.end))
            let mark = CGRect(x: from, y: 5, width: to - from, height: 6)
            context.fill(Path(roundedRect: mark, cornerRadius: 3), with: .color(band.level.color))
            placed.append(Placed(kind: .band, text: "", rect: mark))
        }

        DayLineGraph.drawLine(in: context, layout: graph, trace: trace, look: look)
        placed += DayLineGraph.drawGaps(in: context, layout: graph, trace: trace, look: look)
            .map { Placed(kind: .gap, text: ForecastText.unavailable, rect: $0) }

        let names = LivingLayout.names(day.window, calendar: calendar)
        for date in names {
            guard let value = trace.value(at: date) else { continue }
            let text = degrees(value)
            let words = context.resolve(Text(verbatim: text).font(look.number(25)).foregroundColor(look.ink))
            var box = rect(words, CGPoint(x: graph.x(date), y: 0))
            // Over the highest the line gets under the figure.
            // Room for the mark as well, wherever it stands.
            let under = stride(from: box.minX - 8, through: box.maxX + 8, by: 2)
                .compactMap { trace.value(at: graph.date(at: $0)).map(graph.y) }
            box.origin.y = (under.min() ?? graph.y(value)) - 7 - box.height
            put(words, .temperature, text, at: box)
        }

        context.fill(
            Path(CGRect(x: graph.leading, y: graph.base - 0.5, width: graph.size.width - graph.leading - graph.trailing, height: 1)),
            with: .color(look.hairline)
        )
        drawRain(in: context, graph, rect: rect, put: put) { placed.append(Placed(kind: .bar, text: "", rect: $0)) }

        for date in names {
            let isMidnight = date > day.window.start && calendar.startOfDay(for: date) == date
            let text = isMidnight ? DayLineText.shortDay(date) : date.formatted(.appDateTime.hour(.defaultDigits(amPM: .narrow)))
            let words = context.resolve(
                Text(verbatim: text).font(look.text(16, weight: isMidnight ? .bold : .medium)).foregroundColor(isMidnight ? look.ink : look.mute)
            )
            put(words, .hour, text, at: rect(words, CGPoint(x: graph.x(date), y: graph.size.height - 13)))
        }
        return placed
    }

    /// The bars with their figures under them, the unit named once; or, over a
    /// day without any, the words that it is dry.
    private func drawRain(
        in context: GraphicsContext, _ graph: DayLineLayout,
        rect: (GraphicsContext.ResolvedText, CGPoint) -> CGRect,
        put: (GraphicsContext.ResolvedText, Placed.Kind, String, CGRect) -> Void,
        bar mark: (CGRect) -> Void
    ) {
        let bars = WeatherChart.rainBars(day.hours)
        let isWet = falls.map { rain in if case .wet = rain { true } else { false } }
        guard Self.isWet(day, falls: falls) else {
            // Over the longest dry stretch: hours nobody speaks of aren't in it.
            guard let longest = dry.max(by: { $0.duration < $1.duration }) else { return }
            let text = String(localized: "No rain or snow", bundle: .app, locale: .app)
            let words = context.resolve(Text(verbatim: text).font(look.text(17, weight: .medium)).foregroundColor(look.mute))
            let (from, to) = (graph.x(longest.start), graph.x(longest.end))
            let box = rect(words, CGPoint(x: (from + to) / 2, y: graph.base - 16))
            if box.width <= to - from { put(words, .dry, text, box) }
            return
        }
        for (index, bar) in bars.enumerated() where bar > 0 || isWet[index] {
            let kind: Precipitation? = if case .wet(let kind, _, _) = falls[index] { kind } else { day.hours[index].expected }
            let (from, to) = (graph.x(day.spans[index].start), graph.x(day.spans[index].end))
            // Rain under the sky's word alone, or too little to measure, is a stub.
            let height = bar > 0 ? max(bar * 28, 5) : 3
            let shape = CGRect(x: from + 2, y: graph.base - height, width: max(to - from - 4, 3), height: height)
            context.fill(
                Path(roundedRect: shape, cornerRadius: min(3, height / 2)),
                with: .color(kind == .snow ? look.snow : look.rain)
            )
            mark(shape)
        }
        let figures = day.hours.map(WeatherChart.rainFigure)
        let amounts = day.hours.indices.compactMap { index -> Double? in
            if case .millimetres(let amount) = figures[index] { amount } else { nil }
        }
        let unit = amounts.first.map { WeatherText.rainParts($0, locale: locale).unit } ?? "%"
        func words(_ text: String, _ color: Color) -> GraphicsContext.ResolvedText {
            context.resolve(Text(verbatim: text).font(look.text(15, weight: .medium)).foregroundColor(color))
        }
        let y = graph.base + 12
        // A wide unit (Russian inches, for example) can reach into the
        // first hour. Reserve it before choosing a row for each figure.
        let name = words(unit, look.mute)
        let unitBox = rect(name, CGPoint(x: graph.leading / 2 - 2, y: y))
        var taken = [unitBox]
        // In the hours' order, so that a wet spell steps down and up again.
        for index in bars.indices where bars[index] > 0 || isWet[index] {
            let text: String
            switch figures[index] {
            case .millimetres(let amount): text = WeatherText.rainParts(amount, locale: locale).figure
            // Among millimetres a chance says what it is.
            case .chance(let chance): text = amounts.isEmpty ? "\(Int((chance * 100).rounded()))" : DayLineText.percent(chance)
            case nil: continue
            }
            let figure = words(text, look.ink)
            let middle = (graph.x(day.spans[index].start) + graph.x(day.spans[index].end)) / 2
            // One that would stand close to its neighbour goes a row lower.
            var box = rect(figure, CGPoint(x: middle, y: y))
            if taken.contains(where: { $0.insetBy(dx: -6, dy: 0).intersects(box) }) { box.origin.y += Self.row }
            if taken.contains(where: { $0.intersects(box) }) { continue }
            taken.append(box)
            put(figure, .figure, text, box)
        }
        if taken.count > 1 { put(name, .unit, unit, unitBox) }
    }
}

/// The chosen time over the hours (#174): a mark on the graph's line and a line
/// down from it to the time in a capsule, as the cursor of Home's scale upside
/// down. A small layer that is moved; the graph under it isn't drawn again.
struct LivingPointer: View {
    /// The line goes behind the bars' figures and the words of a dry day, and
    /// in front of the bars.
    enum Layer { case under, over }

    /// In the strip's points: between the figures and the hours.
    static let capsuleTop: CGFloat = 176
    static let capsuleHeight: CGFloat = 20

    @Environment(\.weatherLook) private var look
    @ObservedObject var chosen: Live<Date?>
    @ObservedObject var finger: Live<Date?>
    let timeline: WeatherTimeline
    let day: WeatherTimeline.Day
    let graph: DayLineLayout
    let isWet: Bool
    let timeZone: TimeZone
    let layer: Layer

    var body: some View {
        // The place follows the finger, the time goes by the reading's steps.
        let shown = timeline.shown(chosen.value, in: day)
        let instant = finger.value ?? shown
        let x = graph.x(instant)
        let mark = timeline.temperature.value(at: instant).map(graph.y)
        ZStack(alignment: .topLeading) {
            switch layer {
            case .under:
                line(from: mark ?? graph.bottom, to: Self.capsuleTop + 2, x: x)
                Text(verbatim: hourText(max(shown, timeline.now), timeZone: timeZone))
                    .font(look.text(15))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundColor(look.card)
                    .padding(.horizontal, 9)
                    .frame(height: Self.capsuleHeight)
                    .background(look.ink, in: Capsule())
                    // Whole at both ends of the strip.
                    .alignmentGuide(.leading) { size in -Self.capsuleLeft(x, width: size.width, in: graph.size.width) }
                    .offset(y: Self.capsuleTop)
            case .over:
                if isWet { line(from: mark ?? graph.bottom, to: graph.base, x: x) }
                if let mark {
                    Circle().fill(look.ink)
                        .overlay(Circle().strokeBorder(look.card, lineWidth: 2))
                        .frame(width: 14, height: 14)
                        .offset(x: x - 7, y: mark - 7)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func line(from top: CGFloat, to bottom: CGFloat, x: CGFloat) -> some View {
        Rectangle().fill(look.ink).frame(width: 2, height: max(bottom - top, 0)).offset(x: x - 1, y: top)
    }

    nonisolated static func capsuleLeft(_ x: CGFloat, width: CGFloat, in strip: CGFloat) -> CGFloat {
        min(max(x - width / 2, 6), strip - 6 - width)
    }
}

extension LivingLayout {
    /// The named hours: every third by the clock.
    static func names(_ window: DateInterval, calendar: Calendar) -> [Date] {
        stride(from: window.start, to: window.end, by: 3600).filter { calendar.component(.hour, from: $0).isMultiple(of: 3) }
    }
}

/// Dial's day: daylight, rain and snow as arcs, warnings outside them, and
/// every third hour with its temperature. Drawn once a day.
struct LivingRing: View, Equatable {
    static let draws = ScaleDayStrip.Draws()

    let look: WeatherLook
    let layout: LivingLayout
    let ring: DayRing
    let day: WeatherTimeline.Day
    let trace: WeatherTrace
    let bands: [WarningDays.Band]
    let locale: Locale
    private var calendar: Calendar { ring.calendar }

    init(look: WeatherLook, layout: LivingLayout, ring: DayRing, day: WeatherTimeline.Day, trace: WeatherTrace, bands: [WarningDays.Band], locale: Locale) {
        (self.look, self.layout, self.ring, self.day) = (look, layout, ring, day)
        (self.trace, self.bands, self.locale) = (trace, bands, locale)
    }

    var body: some View {
        Canvas { context, _ in
            Self.draws.seen?(day.date)
            draw(in: context)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func arc(_ hours: DateInterval, radius: CGFloat? = nil) -> Path {
        let from = ring.turn(hours.start)
        var path = Path()
        path.addArc(
            center: layout.center, radius: radius ?? layout.radius, startAngle: .degrees(from * 360 - 90),
            endAngle: .degrees((from + min(ring.sweep(hours), 0.9999)) * 360 - 90), clockwise: false
        )
        return path
    }

    private func draw(in context: GraphicsContext) {
        let track = StrokeStyle(lineWidth: LivingLayout.ringWidth)
        context.stroke(arc(DateInterval(start: day.window.start, duration: 90_000)), with: .color(look.hairline), style: track)
        for light in daylight { context.stroke(arc(light), with: .color(look.line.opacity(0.72)), style: track) }
        for (falls, hours) in wet { context.stroke(arc(hours), with: .color(falls == .snow ? look.snow : look.rain), style: track) }
        for (_, hours) in wet { name(hours, in: context) }
        for band in bands {
            context.stroke(arc(band.hours, radius: layout.radius + 21), with: .color(band.level.color), style: StrokeStyle(lineWidth: 7, lineCap: .round))
        }
        for date in LivingLayout.names(day.window, calendar: calendar) {
            let place = layout.ringPlace(ring.turn(date), radius: layout.radius + 54)
            let value = day.hours.isEmpty ? nil : trace.value(at: date)
            context.draw(
                Text(verbatim: date.formatted(.appDateTime.hour(.defaultDigits(amPM: .narrow)))).font(look.text(16, weight: .medium)).foregroundColor(DialHomeSky.mute),
                at: CGPoint(x: place.x, y: place.y - (value == nil ? 0 : 11))
            )
            if let value {
                context.draw(Text(verbatim: degrees(value)).font(look.number(21)).foregroundColor(look.ink), at: CGPoint(x: place.x, y: place.y + 10))
            }
        }
    }

    /// The spell's largest figure on its arc, along the
    /// ring and never on its head.
    private func name(_ hours: DateInterval, in context: GraphicsContext) {
        let inside = day.spans.indices.filter { hours.start <= day.spans[$0].start && day.spans[$0].start < hours.end }
        guard let peak = WeatherChart.peakFigure(inside.map { day.hours[$0] }) else { return }
        let words = context.resolve(Text(verbatim: DayLineText.figure(peak)).font(look.text(15, weight: .semibold)).foregroundColor(look.page))
        let sweep = min(ring.sweep(hours), 1)
        let width = words.measure(in: layout.size).width
        guard width + 6 <= sweep * 2 * .pi * layout.radius else { return }
        var turn = ring.turn(hours.start) + sweep / 2
        turn -= turn.rounded(.down)
        var spot = context
        let place = layout.ringPlace(turn)
        spot.translateBy(x: place.x, y: place.y)
        spot.rotate(by: .degrees(turn * 360 + (turn > 0.25 && turn < 0.75 ? 180 : 0)))
        spot.draw(words, at: .zero)
    }

    /// Hours of the same rain or snow as one arc, without seams.
    private var wet: [(falls: Precipitation, hours: DateInterval)] {
        zip(day.hours, day.spans).reduce(into: []) { arcs, next in
            guard let falls = next.0.expected else { return }
            if let last = arcs.last, last.falls == falls, last.hours.end >= next.1.start {
                arcs[arcs.count - 1].hours.end = next.1.end
            } else {
                arcs.append((falls, next.1))
            }
        }
    }

    /// What of the day isn't night; nothing when nobody knows the sun's times.
    private var daylight: [DateInterval] {
        guard !day.turns.isEmpty || !day.nights.isEmpty else { return [] }
        var (from, light) = (day.window.start, [DateInterval]())
        for night in day.nights {
            if night.start > from { light.append(DateInterval(start: from, end: night.start)) }
            from = night.end
        }
        if from < day.window.end { light.append(DateInterval(start: from, end: day.window.end)) }
        return light
    }
}

// MARK: The days

/// Six days with their bars on one scale.
struct LivingDays: View, Equatable {
    static let draws = ScaleDayStrip.Draws()

    let look: WeatherLook
    let days: [WeatherTimeline.Day]
    let signs: [Int: WeatherWarning.Level]
    let chosen: Int
    let calendar: Calendar
    let choose: (WeatherTimeline.Day) -> Void
    var locale = Locale.app

    init(
        look: WeatherLook, days: [WeatherTimeline.Day], signs: [Int: WeatherWarning.Level], chosen: Int, calendar: Calendar,
        choose: @escaping (WeatherTimeline.Day) -> Void
    ) {
        (self.look, self.days, self.signs, self.chosen) = (look, days, signs, chosen)
        (self.calendar, self.choose) = (calendar, choose)
    }

    /// By what it shows: a day's hours change with every minute's timeline.
    nonisolated static func == (old: LivingDays, new: LivingDays) -> Bool {
        old.look == new.look && old.days.map(\.date) == new.days.map(\.date) && old.days.map(\.outline) == new.days.map(\.outline)
            && old.signs == new.signs && old.chosen == new.chosen && old.calendar == new.calendar && old.locale == new.locale
    }

    var body: some View {
        let _ = Self.draws.seen?(days[0].date)
        let range = WeatherReport.temperatureRange(days.compactMap(\.outline))
        VStack(spacing: 0) {
            ForEach(days) { day in
                let isChosen = day.index == chosen
                Button { choose(day) } label: { row(day, range: range) }
                    .buttonStyle(.plain)
                    .background {
                        if isChosen, !look.isRuled { RoundedRectangle(cornerRadius: look.radius - 4).fill(look.ink.opacity(0.07)).padding(5) }
                    }
                    .overlay(alignment: .leading) {
                        if isChosen, look.isRuled { Rectangle().fill(look.ink).frame(width: 4) }
                    }
                    .overlay(alignment: .top) {
                        if day.index != days[0].index { Rectangle().fill(look.hairline).frame(height: 1).padding(.horizontal, 16) }
                    }
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .background(look.card, in: RoundedRectangle(cornerRadius: look.radius))
        .overlay(alignment: .leading) { if look.isRuled { Rectangle().fill(look.ink).frame(width: 1) } }
    }

    private func row(_ day: WeatherTimeline.Day, range: ClosedRange<Double>?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(verbatim: DayLineText.day(day.date, now: days[0].date, calendar: calendar)).font(look.text(19)).minimumScaleFactor(0.8)
                if let level = signs[day.index] { WarningSign(level: level, size: 22) }
                Spacer(minLength: 0)
                if let outline = day.outline { look.symbol(outline.condition, date: outline.date, size: 28).frame(height: 32) }
            }
            if let outline = day.outline, let range {
                HStack(spacing: 10) {
                    Text(verbatim: outline.low.map(degrees) ?? "").font(look.number(22)).foregroundColor(look.mute).frame(width: 42, alignment: .leading)
                    LivingBar(low: outline.low ?? outline.high, high: outline.high, range: range, color: look.bar, track: look.ink.opacity(0.14))
                    Text(verbatim: degrees(outline.high)).font(look.number(22)).frame(width: 42, alignment: .trailing)
                }
            } else {
                Text(verbatim: "—").font(look.number(22)).foregroundColor(look.mute)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 18)
        .foregroundColor(look.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }
}

/// From the day's low to its high, on all the days' scale.
private struct LivingBar: View {
    let low: Double
    let high: Double
    let range: ClosedRange<Double>
    let color: Color
    let track: Color

    var body: some View {
        GeometryReader { bar in
            let span = max(range.upperBound - range.lowerBound, 1)
            let width = max(CGFloat((high - low) / span) * bar.size.width, 7)
            let x = min(CGFloat((low - range.lowerBound) / span) * bar.size.width, bar.size.width - width)
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(color).frame(width: width).offset(x: x)
            }
        }
        .frame(height: 7)
    }
}
