import HestiaKit
import SwiftUI

/// Living sky (#154): the screen is the sky over the city. The sun, or the
/// Moon at night, is the handle that moves the time; in Dial it goes round a
/// ring of 24 hours. The hours lie under the city, the days on the right.
///
/// Light enough for the wall iPad: a finger moves the handle and, every ten
/// minutes of forecast, changes the reading and the scene. The path, the hours
/// and the days are drawn only for another day or report.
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
            LivingHours(
                look: look, layout: layout, day: day, trace: timeline.temperature, bands: WarningDays.bands(warnings, in: day.window),
                calendar: calendar, locale: .app
            )
            .equatable()
            .frame(width: layout.cardWidth, height: LivingLayout.cardHeight)
            .offset(x: LivingLayout.margin, y: layout.cardTop)
            if !day.hours.isEmpty {
                finger(day, at: { layout.place($0, in: day, timeline: timeline) }) { point, _ in layout.date(at: point.x, in: day) }
                    .frame(width: layout.edge - 12, height: layout.cardTop + LivingLayout.cardHeight - layout.pathTop)
                    .offset(y: layout.pathTop)
                // Over the finger's zone: the Moon's words take their own tap.
                LivingHandle(chosen: touch.chosen, finger: touch.finger, touch: touch, timeline: timeline, day: day) { layout.place($0, in: day, timeline: timeline) }
            }
        }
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
    static let cardHeight: CGFloat = 112
    /// How high the sun gets over the horizon.
    static let climb: CGFloat = 160
    static let ringWidth: CGFloat = 26

    let size: CGSize
    let theme: Theme

    /// Where the days begin.
    var edge: CGFloat { size.width - Self.margin - Self.panel }
    var cardWidth: CGFloat { edge - 2 * Self.margin }
    var cardTop: CGFloat { size.height - Self.margin - Self.cardHeight }
    /// The city stands here.
    var ground: CGFloat { cardTop - 8 }
    /// Under the words and the warning; a finger from here down moves the time.
    var pathTop: CGFloat { ground - 20 - Self.climb - 44 }
    /// Where the words end.
    var words: CGFloat { 330 }
    var strip: CGRect {
        theme == .dial
            ? CGRect(x: Self.margin, y: size.height - 18 - WarningStrip.height, width: cardWidth, height: WarningStrip.height)
            : CGRect(x: 38, y: 340, width: edge - 60, height: WarningStrip.height)
    }
    var playRoom: CGFloat { cardWidth }

    private var left: CGFloat { 52 }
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
        CGPoint(x: x(date, in: day.window), y: ground - 20 - Self.climb * timeline.body(at: date).height)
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

/// The scene of the chosen instant with the path and the words over it.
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
                store: touch.store, name: "weather sky", settle: 0.12
            )
            .ignoresSafeArea()
            if motion != .snapshot {
                SkyPushStreaks(tile: touch.handles.tile(LivingHandle.streaks(look.theme, isDark: scene.palette.isDark)), push: touch.push).allowsHitTesting(false)
            }
            Color.clear.contentShape(Rectangle()).gesture(gust(scene))
            if look.theme != .dial, !day.hours.isEmpty {
                LivingPath(layout: layout, day: day, timeline: timeline)
                    .equatable()
                    .foregroundColor(ink.opacity(0.6))
            }
            words(instant, scene)
                .foregroundColor(ink)
        }
        .environment(\.skyPush, touch.push)
        .skySigns(moon: nil, wind: timeline.reading(at: instant)?.air, height: nil, moonInset: 0, look: look, isWindBelow: look.theme == .dial)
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
        let rain = reading.rain == .dry ? nil : DayLineText.rain(reading.rain)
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
    private func time(_ instant: Date) -> String {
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

/// The way of the sun and the Moon through the day; its colour is the words'.
private struct LivingPath: View, Equatable {
    @Environment(\.weatherLook) private var look
    let layout: LivingLayout
    let day: WeatherTimeline.Day
    let timeline: WeatherTimeline

    nonisolated static func == (old: LivingPath, new: LivingPath) -> Bool {
        old.layout == new.layout && old.day.window == new.day.window && old.timeline.report == new.timeline.report
    }

    var body: some View {
        var path = Path()
        path.addLines(stride(from: day.window.start, through: day.window.end, by: 900).map { layout.place($0, in: day, timeline: timeline) })
        return path
            .stroke(style: look.isRuled ? StrokeStyle(lineWidth: 1.5) : StrokeStyle(lineWidth: 3.5, lineCap: .round, dash: [0.1, 10]))
            .allowsHitTesting(false)
    }
}

/// The sun, the Moon or, while neither is up, a plain knob.
struct LivingHandle: View {
    @Environment(\.weatherLook) private var look
    @Environment(\.displayScale) private var scale
    @Environment(\.headerMotion) private var motion
    @ObservedObject var chosen: Live<Date?>
    @ObservedObject var finger: Live<Date?>
    @ObservedObject var touch: LivingSkyTouch
    let timeline: WeatherTimeline
    let day: WeatherTimeline.Day
    let place: (Date) -> CGPoint

    var body: some View {
        let instant = finger.value ?? timeline.shown(chosen.value, in: day)
        let kind = timeline.body(at: instant).kind
        let scene = timeline.scene(at: instant, in: day)
        let (at, ink) = (place(instant), look.theme == .frame ? scene.ink.text : look.ink)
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
                }
            }
            .frame(width: 220, height: 220)
            .offset(x: at.x - 110, y: at.y - 110)
            .allowsHitTesting(false)
            if touch.tellsMoon, case .moon(let phase) = kind {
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
                    // Its disc hides the path.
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

// MARK: The hours

/// Temperatures, rain and the hours under the city, drawn once a day.
struct LivingHours: View, Equatable {
    /// Counts the drawings, for tests.
    static let draws = ScaleDayStrip.Draws()

    let look: WeatherLook
    let layout: LivingLayout
    let day: WeatherTimeline.Day
    let trace: WeatherTrace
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
                draw(in: context, size)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    /// In the card's own points.
    private func x(_ date: Date) -> CGFloat { layout.x(date, in: day.window) - LivingLayout.margin }

    private func draw(in context: GraphicsContext, _ size: CGSize) {
        for band in bands {
            let (from, to) = (x(band.hours.start), x(band.hours.end))
            context.fill(Path(roundedRect: CGRect(x: from, y: 5, width: to - from, height: 6), cornerRadius: 3), with: .color(band.level.color))
        }
        let base = size.height - 28
        for (index, bar) in WeatherChart.rainBars(day.hours).enumerated() where bar > 0 {
            let (from, to) = (x(day.spans[index].start), x(day.spans[index].end))
            let height = max(bar * 25, 5)
            context.fill(
                Path(roundedRect: CGRect(x: from + 2, y: base - height, width: max(to - from - 4, 3), height: height), cornerRadius: min(3, height / 2)),
                with: .color(day.hours[index].expected == .snow ? look.snow : look.rain)
            )
        }
        for date in LivingLayout.names(day.window, calendar: calendar) {
            let isMidnight = date > day.window.start && calendar.startOfDay(for: date) == date
            // Clear of the card's edge.
            let x = max(x(date), 36)
            if let value = trace.value(at: date) {
                context.draw(Text(verbatim: degrees(value)).font(look.number(25)).foregroundColor(look.ink), at: CGPoint(x: x, y: 32))
            }
            context.draw(
                Text(verbatim: isMidnight ? DayLineText.shortDay(date) : date.formatted(.appDateTime.hour(.defaultDigits(amPM: .narrow))))
                    .font(look.text(16, weight: isMidnight ? .bold : .medium)).foregroundColor(isMidnight ? look.ink : look.mute),
                at: CGPoint(x: x, y: size.height - 13)
            )
        }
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
