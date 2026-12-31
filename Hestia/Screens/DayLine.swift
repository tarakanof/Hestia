import HestiaKit
import SwiftUI

/// A value that only the views watching it are drawn again for.
@MainActor
final class Live<Value: Equatable>: ObservableObject {
    @Published private(set) var value: Value

    init(_ value: Value) { self.value = value }

    func set(_ new: Value) {
        if new != value { value = new }
    }
}

/// Day line (#146, #147): one graph of the day under the finger, the reading and the
/// sky above it, and the days below.
///
/// Light enough for the wall iPad: a finger on the graph moves the handle and,
/// every ten minutes of forecast, changes the reading and the sky. The graph
/// and the days are drawn only for another day or report.
struct DayLine: View {
    @Environment(\.weatherLook) private var look
    /// What it opens at; the pictures for review open elsewhere.
    struct Opening {
        var day = 0
        /// Hours into the day's window.
        var hours: Double?
    }

    static let margin = PageLook.margin
    /// Paper's city has the room under the words to itself, and its river lies
    /// between it and the graph. A warning takes some of that room.
    static func skyHeight(_ theme: Theme, warns: Bool = false) -> CGFloat { theme == .paper && !warns ? 280 : 246 }
    private static let daysHeight: CGFloat = 126
    fileprivate static let dayGap: CGFloat = 10

    let timeline: WeatherTimeline
    let age: WeatherRefresh.Age?
    let calendar: Calendar
    let warnings: [WeatherWarning]
    let openWarnings: () -> Void
    @StateObject private var touch: DayLineTouch
    /// Also false when the system takes the touch away, which `onEnded` never
    /// hears of.
    @GestureState private var isTouched = false

    /// `touch`: a test's own finger.
    init(
        timeline: WeatherTimeline, age: WeatherRefresh.Age?, calendar: Calendar, warnings: [WeatherWarning] = [],
        openWarnings: @escaping () -> Void = {}, opensAt: Opening = Opening(),
        touch: DayLineTouch? = nil
    ) {
        self.timeline = timeline
        self.age = age
        self.calendar = calendar
        (self.warnings, self.openWarnings) = (warnings, openWarnings)
        let day = timeline.days.first { $0.index == opensAt.day }
        let chosen = opensAt.hours.flatMap { day?.window.start.addingTimeInterval($0 * 3600) }
        _touch = StateObject(wrappedValue: touch ?? DayLineTouch(day: opensAt.day == 0 ? nil : day?.date, chosen: chosen))
    }

    private var day: WeatherTimeline.Day { touch.open(in: timeline) }

    var body: some View {
        VStack(spacing: 14) {
            if let shown {
                WarningStrip(
                    warning: shown, others: warnings.filter { $0.id != shown.id },
                    when: WarningText.when(shown, now: timeline.now, calendar: calendar, besideAnotherDay: day.index > 0), open: openWarnings
                )
                .padding(.top, -10)
            }
            graph.padding(.horizontal, -bleed)
            DayLineDays(look: look, days: timeline.days, signs: signs, chosen: day.index, calendar: calendar) { touch.choose($0) }
                .equatable()
                .frame(height: Self.daysHeight)
        }
        .padding(.horizontal, Self.margin)
        .padding(.top, skyHeight + 2 + (look.theme == .paper ? DayLineSky.river : 0))
        .padding(.bottom, Self.margin)
        .background(alignment: .top) {
            DayLineHeader(
                chosen: touch.chosen, timeline: timeline, day: day, age: age, calendar: calendar, store: touch.store,
                height: skyHeight, widest: widest
            )
        }
        .background {
            if look.theme == .paper {
                PaperRiver(top: skyHeight + DayLineSky.river, days: timeline.days.count, margin: Self.margin, gap: Self.dayGap)
                    .equatable()
                    .ignoresSafeArea(edges: .bottom)
            }
        }
    }

    /// Paper's graph has no card: its line and its nights run off the page.
    private var bleed: CGFloat { look.isRuled ? Self.margin : 0 }

    private var skyHeight: CGFloat { Self.skyHeight(look.theme, warns: shown != nil) }

    /// The open day's worst warning, or the worst there is.
    private var shown: WeatherWarning? { warnings.first { $0.span(in: day.window) != nil } ?? warnings.first }

    /// The worst level of each day that has a warning.
    private var signs: [Int: WeatherWarning.Level] { WarningDays.levels(warnings, timeline: timeline, calendar: calendar) }

    /// The room for the day's widest temperature, so nothing beside it moves
    /// while a finger does.
    private var widest: String {
        let values = timeline.temperature.pieces(in: day.window, every: 3600).joined().map(\.value)
            + (timeline.reading(at: timeline.now).map { [$0.temperature] } ?? [])
        let ends = [values.min(), values.max()].compactMap { $0 }.map(degrees)
        return Frame.clockTemplate(ends.max { $0.count < $1.count } ?? "")
    }

    private var graph: some View {
        GeometryReader { page in
            let trace = timeline.temperature
            let layout = DayLineLayout(size: page.size, day: day, trace: trace, bleed: bleed)
            ZStack(alignment: .topLeading) {
                if !look.isRuled { RoundedRectangle(cornerRadius: look.radius).fill(look.card) }
                if day.hours.isEmpty {
                    Text(day.index == 0 ? "No hourly forecast from this source." : "No hourly forecast for this day from this source.")
                        .font(look.serif(24))
                        .foregroundColor(look.mute)
                        .multilineTextAlignment(.center)
                        .padding(40)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ZStack(alignment: .topLeading) {
                        DayLineGraph(
                            look: look, layout: layout, day: day, trace: trace, bands: WarningDays.bands(warnings, in: day.window),
                            calendar: calendar, locale: .app
                        ).equatable()
                        let names = DayLineLayout.names(day.window, calendar: calendar)
                        DayLineCovered(chosen: touch.chosen, timeline: timeline, day: day, names: names) { covered in
                            DayLineLabels(look: look, layout: layout, day: day, trace: trace, names: names, covered: covered, locale: .app)
                            .equatable()
                        }
                    }
                    // Another day fades in: its shape isn't animated.
                    .id(day.index)
                    .transition(.opacity)
                    DayLineHandle(
                        chosen: touch.chosen, finger: touch.finger, timeline: timeline, day: day, layout: layout, trace: trace
                    )
                }
            }
            .animation(.easeInOut(duration: Motion.tab), value: day.index)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { touch.move(to: $0.location.x, layout: layout, timeline: timeline, day: day) }
                    .onEnded { _ in touch.finger.set(nil) }
                    .updating($isTouched) { _, isTouched, _ in isTouched = true },
                including: day.hours.isEmpty ? .none : .all
            )
            .onChange(of: isTouched) { if !$0 { touch.finger.set(nil) } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Time of the forecast"))
        }
    }
}

/// The day that is open, where the finger is and what it chose.
@MainActor
final class DayLineTouch: ObservableObject {
    /// Its midnight, so the day stays the one opened when the date changes; nil
    /// is today, whichever day that is.
    @Published private var date: Date?
    /// In steps of ten minutes; nil is where the day opens (today that is now,
    /// and goes on with the clock).
    let chosen: Live<Date?>
    /// The handle follows the finger between the steps.
    let finger = Live<CGFloat?>(nil)
    /// The sky's pictures, let go with the screen. A changeable day has up to
    /// ten looks, so going back and forth can reuse the city and sky.
    let store = HeaderArtStore(keeps: 10)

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
        finger.set(nil)
        chosen.set(nil)
        let new = day.index == 0 ? nil : day.date
        guard new != date else { return }
        date = new
        Log.display.notice("weather day \(day.index, privacy: .public)")
    }

    func move(to x: CGFloat, layout: DayLineLayout, timeline: WeatherTimeline, day: WeatherTimeline.Day) {
        let instant = timeline.instant(near: layout.date(at: x), in: day)
        // Past the ends, and over hours nobody forecast, it stays where the
        // reading is.
        let place = layout.x(instant)
        finger.set(abs(place - x) <= layout.stepWidth ? x : place)
        chosen.set(day.index == 0 && instant <= timeline.now ? nil : instant)
    }
}

/// Where a graph's parts are in its card: Day line's, and Living sky's strip.
struct DayLineLayout: Equatable {
    static let side: CGFloat = 46
    static let rainHeight: CGFloat = 52
    /// Above the line there is room for a symbol and a figure.
    static let labelRoom: CGFloat = 92

    let size: CGSize
    /// How far each side goes past the page's margin, with no hours in it.
    let bleed: CGFloat
    let window: DateInterval
    let spans: [DateInterval]
    let usesChance: Bool
    let bars: [Double]

    func index(at date: Date) -> Int? {
        spans.firstIndex { $0.start <= date && date < $0.end }
    }

    var windY: CGFloat { base + 16 }
    let range: ClosedRange<Double>
    /// The hours run from here to here.
    let leading: CGFloat
    let trailing: CGFloat
    /// The line's highest and lowest, and where the bars stand.
    let top: CGFloat
    let bottom: CGFloat
    let base: CGFloat

    /// The strip has its own places for the same parts.
    struct Places {
        var leading, trailing, top, bottom, base: CGFloat
    }

    init(size: CGSize, day: WeatherTimeline.Day, trace: WeatherTrace, places: Places? = nil, bleed: CGFloat = 0) {
        (self.size, self.bleed) = (size, bleed)
        // Living sky supplies its own places and has no wind row.
        let hours = places == nil ? day.hours : []
        spans = places == nil ? day.spans : []
        let chances = hours.compactMap(\.precipitationChance)
        let hasAmounts = hours.contains { $0.precipitationAmount != nil }
        usesChance = (chances.count == hours.count || !hasAmounts) && chances.contains { $0 > 0 }
        if usesChance {
            bars = hours.map { $0.precipitationChance ?? 0 }
        } else {
            // The shared chart otherwise falls back to a probability per bar.
            bars = zip(hours, WeatherChart.rainBars(hours)).map { $0.precipitationAmount == nil ? 0 : $1 }
        }
        let base = size.height - (hours.contains { $0.wind?.speed != nil } ? 64 : 34)
        let places = places ?? Places(leading: Self.side + bleed, trailing: Self.side + bleed, top: Self.labelRoom, bottom: base - Self.rainHeight - 24, base: base)
        (leading, trailing, top, bottom, self.base) = (places.leading, places.trailing, places.top, places.bottom, places.base)
        window = day.window
        let values = trace.pieces(in: day.window, every: 3600).joined().map(\.value)
        let (low, high) = (values.min() ?? 0, values.max() ?? 0)
        // A swing of less than eight degrees isn't stretched to the full
        // height, so a still day looks still.
        let spare = max(2, (8 - (high - low)) / 2)
        range = (low - spare * 0.6)...(high + spare * 0.4)
    }

    private var width: CGFloat { max(size.width - leading - trailing, 1) }
    /// How far the handle goes for one step of the reading.
    var stepWidth: CGFloat { width * WeatherTimeline.step / window.duration }

    /// A night as drawn: one the day begins or ends in runs on to the card's
    /// edge, a sunrise or sunset stays at its own time however near that is.
    func night(_ night: DateInterval) -> (from: CGFloat, to: CGFloat) {
        (night.start <= window.start ? 0 : x(night.start), night.end >= window.end ? size.width : x(night.end))
    }

    /// The forecast's line runs on to the card's edges too, where its hours
    /// reach that end of the day. A source may begin with the hour after the
    /// one underway.
    func line(from start: Date, to end: Date) -> (from: CGFloat, to: CGFloat) {
        (start.timeIntervalSince(window.start) <= 3600 ? 0 : x(start), end >= window.end ? size.width : x(end))
    }

    func x(_ date: Date) -> CGFloat { leading + width * date.timeIntervalSince(window.start) / window.duration }

    func date(at x: CGFloat) -> Date {
        window.start.addingTimeInterval(Double((x - leading) / width) * window.duration)
    }

    func y(_ value: Double) -> CGFloat {
        let share = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
        return bottom - share * max(bottom - top, 1)
    }

    /// The named hours: every third by the clock.
    static func names(_ window: DateInterval, calendar: Calendar) -> [Date] {
        stride(from: window.start, to: window.end, by: 3600).filter { calendar.component(.hour, from: $0).isMultiple(of: 3) }
    }
}

// MARK: The graph

/// The day drawn once: night, the line, what falls, the hours.
struct DayLineGraph: View, Equatable {
    let look: WeatherLook
    /// Counts the drawings, for tests.
    static let draws = ScaleDayStrip.Draws()

    let layout: DayLineLayout
    let day: WeatherTimeline.Day
    let trace: WeatherTrace
    /// The hours of warnings.
    var bands: [WarningDays.Band] = []
    let calendar: Calendar
    /// For the words; another language draws it again.
    let locale: Locale

    var body: some View {
        Canvas { context, size in
            Self.draws.seen?(day.date)
            // The day reaches the card's edges, and its corners are round.
            context.clip(to: Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: look.isRuled ? 0 : look.radius))
            drawNights(in: context)
            drawWarnings(in: context)
            Self.drawLine(in: context, layout: layout, trace: trace, look: look)
            Self.drawGaps(in: context, layout: layout, trace: trace, look: look)
            drawHours(in: context)
            drawRain(in: context)
            drawWind(in: context)
        }
        .accessibilityHidden(true)
    }

    private func drawNights(in context: GraphicsContext) {
        for night in day.nights {
            let (from, to) = layout.night(night)
            let rect = CGRect(x: from, y: 0, width: to - from, height: layout.base)
            context.fill(Path(rect), with: .color(look.night))
        }
        for turn in day.turns {
            let x = layout.x(turn.date)
            // Too near an edge there is no room for the words.
            guard x > layout.leading + 30, x < layout.size.width - layout.trailing - 30 else { continue }
            context.draw(
                Text(verbatim: DayLineText.turn(turn)).font(look.text(15, weight: .medium)).foregroundColor(look.mute),
                at: CGPoint(x: x, y: layout.base - DayLineLayout.rainHeight - 12)
            )
        }
    }

    private func drawWarnings(in context: GraphicsContext) {
        for band in bands {
            let (from, to) = (layout.x(band.hours.start), layout.x(band.hours.end))
            context.fill(Path(CGRect(x: from, y: 8, width: to - from, height: layout.base - 8)), with: .color(band.level.color.opacity(0.17)))
            context.fill(Path(roundedRect: CGRect(x: from, y: 8, width: to - from, height: 6), cornerRadius: 3), with: .color(band.level.color))
        }
    }

    static func drawLine(in context: GraphicsContext, layout: DayLineLayout, trace: WeatherTrace, look: WeatherLook) {
        for piece in trace.pieces(in: layout.window) where piece.count > 1 {
            var line = Path()
            let (first, last) = (piece[0], piece[piece.count - 1])
            let (from, to) = layout.line(from: first.date, to: last.date)
            line.addLines(
                [CGPoint(x: from, y: layout.y(first.value))]
                    + piece.map { CGPoint(x: layout.x($0.date), y: layout.y($0.value)) }
                    + [CGPoint(x: to, y: layout.y(last.value))]
            )
            var fill = line
            fill.addLine(to: CGPoint(x: to, y: layout.bottom + 14))
            fill.addLine(to: CGPoint(x: from, y: layout.bottom + 14))
            context.fill(fill, with: .linearGradient(
                Gradient(colors: [look.line.opacity(0.24), look.line.opacity(0)]),
                startPoint: CGPoint(x: 0, y: layout.top), endPoint: CGPoint(x: 0, y: layout.bottom + 14)
            ))
            context.stroke(line, with: .color(look.line), style: StrokeStyle(lineWidth: look.lineWidth, lineCap: .round, lineJoin: .round))
        }
    }

    /// A long enough stretch the source says nothing about is named, not left
    /// to look like a drawing cut short.
    /// Returns where the words went.
    @discardableResult
    static func drawGaps(in context: GraphicsContext, layout: DayLineLayout, trace: WeatherTrace, look: WeatherLook) -> [CGRect] {
        trace.gaps(in: layout.window).filter { $0.duration >= 4 * 3600 }.map { gap in
            let words = context.resolve(Text(verbatim: ForecastText.unavailable).font(look.text(17, weight: .medium)).foregroundColor(look.mute))
            let size = words.measure(in: layout.size)
            let middle = CGPoint(x: (layout.x(gap.start) + layout.x(gap.end)) / 2, y: (layout.top + layout.bottom) / 2)
            context.draw(words, at: middle)
            return CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height)
        }
    }

    private func drawWind(in context: GraphicsContext) {
        guard day.hours.contains(where: { $0.wind?.speed != nil }) else { return }
        let symbol = context.resolve(Image(systemName: "wind"))
        let center = CGPoint(x: layout.bleed + 16, y: layout.windY)
        context.draw(symbol, at: center)
        let labelStart = center.x + symbol.size.width / 2 + 6
        for date in DayLineLayout.names(day.window, calendar: calendar) {
            guard let index = layout.index(at: date), let speed = day.hours[index].wind?.speed else { continue }
            let text = WeatherText.wind(speed, locale: locale)
            let label = context.resolve(Text(verbatim: text).font(look.text(16, weight: .medium)).foregroundColor(look.ink))
            let x = max(layout.x(date), labelStart + label.measure(in: layout.size).width / 2)
            context.draw(label, at: CGPoint(x: x, y: layout.windY))
        }
    }

    private func drawRain(in context: GraphicsContext) {
        let line = CGRect(x: 0, y: layout.base - 0.5, width: layout.size.width, height: 1)
        context.fill(Path(line), with: .color(look.hairline))
        let bars = layout.bars
        for (index, bar) in bars.enumerated() where bar > 0 {
            let hour = day.hours[index]
            let (from, to) = (layout.x(day.spans[index].start), layout.x(day.spans[index].end))
            let height = max(bar * (DayLineLayout.rainHeight - 14), 5)
            let rect = CGRect(x: from + 4, y: layout.base - height, width: max(to - from - 8, 3), height: height)
            context.fill(
                Path(roundedRect: rect, cornerRadius: min(4, height / 2)),
                with: .color(hour.expected == .snow ? look.snow : look.rain)
            )
        }
        if layout.usesChance {
            for date in DayLineLayout.names(day.window, calendar: calendar) {
                guard let index = layout.index(at: date), let chance = day.hours[index].precipitationChance else { continue }
                let x = layout.x(date)
                context.draw(
                    Text(verbatim: DayLineText.percent(chance)).font(look.text(15, weight: .semibold)).foregroundColor(look.ink),
                    at: CGPoint(x: x, y: layout.base - max(bars[index] * (DayLineLayout.rainHeight - 14), 5) - 12)
                )
            }
        } else if let peak = DayLineText.peak(day.hours, bars) {
            let span = day.spans[peak.index]
            let x = (layout.x(span.start) + layout.x(span.end)) / 2
            context.draw(
                Text(verbatim: peak.text).font(look.text(15, weight: .semibold)).foregroundColor(look.ink),
                at: CGPoint(x: min(max(x, layout.bleed + 70), layout.size.width - layout.bleed - 70), y: layout.base - bars[peak.index] * (DayLineLayout.rainHeight - 14) - 12)
            )
        }
    }

    private func drawHours(in context: GraphicsContext) {
        for date in DayLineLayout.names(day.window, calendar: calendar) {
            let isMidnight = date > layout.window.start && calendar.startOfDay(for: date) == date
            if isMidnight {
                // From the line down: its symbol and figure stand above.
                let top = trace.value(at: date).map(layout.y) ?? 8
                context.fill(Path(CGRect(x: layout.x(date) - 1, y: top, width: 2, height: layout.base + 6 - top)), with: .color(look.hairline))
            }
            context.draw(
                Text(verbatim: isMidnight ? DayLineText.shortDay(date) : date.formatted(.appDateTime.hour(.defaultDigits(amPM: .narrow))))
                    .font(look.text(17, weight: isMidnight ? .bold : .medium))
                    .foregroundColor(isMidnight ? look.ink : look.mute),
                at: CGPoint(x: layout.x(date), y: layout.size.height - 16)
            )
        }
    }
}

/// Tells which named hour is under the handle, and only when that changes.
private struct DayLineCovered<Content: View>: View {
    @ObservedObject var chosen: Live<Date?>
    let timeline: WeatherTimeline
    let day: WeatherTimeline.Day
    let names: [Date]
    @ViewBuilder let content: (Date?) -> Content

    var body: some View {
        let instant = timeline.shown(chosen.value, in: day)
        // A label is about as wide as an hour either way.
        content(names.first { abs($0.timeIntervalSince(instant)) < 57 * 60 })
    }
}

/// The sky and the figure over every third hour. The one under the handle
/// is left out: the reading above says it.
private struct DayLineLabels: View, Equatable {
    let look: WeatherLook
    let layout: DayLineLayout
    let day: WeatherTimeline.Day
    let trace: WeatherTrace
    let names: [Date]
    let covered: Date?
    let locale: Locale

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(names, id: \.self) { date in
                if let value = trace.value(at: date), let hour = day.hours.last(where: { $0.date <= date }) {
                    VStack(spacing: 2) {
                        look.symbol(hour.condition, isDaylight: isDaylight(date), date: date, size: 25)
                            .frame(height: 30)
                        Text(verbatim: degrees(value)).font(look.number(25))
                    }
                    .fixedSize()
                    .opacity(date == covered ? 0 : 1)
                    .position(x: layout.x(date), y: layout.y(value) - 46)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func isDaylight(_ date: Date) -> Bool? {
        guard !day.turns.isEmpty || !day.nights.isEmpty else { return day.hours.last { $0.date <= date }?.isDaylight }
        return !day.nights.contains { $0.start <= date && date < $0.end }
    }
}

private struct DayLineHandle: View {
    @Environment(\.weatherLook) private var look
    @ObservedObject var chosen: Live<Date?>
    @ObservedObject var finger: Live<CGFloat?>
    let timeline: WeatherTimeline
    let day: WeatherTimeline.Day
    let layout: DayLineLayout
    let trace: WeatherTrace

    var body: some View {
        let x = finger.value ?? layout.x(timeline.shown(chosen.value, in: day))
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 10)
                .fill(look.theme == .frame ? Frame.lit.opacity(0.35) : look.chosen.opacity(0.1))
                .frame(width: 44, height: max(layout.size.height - 8, 0))
                .offset(x: x - 22, y: 4)
            Rectangle().fill(look.ink)
                .frame(width: 2, height: max(layout.bottom - 8, 0))
                .offset(x: x - 1, y: 8)
            if let value = trace.value(at: layout.date(at: x)) {
                knob.offset(x: x - 22, y: layout.y(value) - 22)
            }
        }
        .allowsHitTesting(false)
    }

    private var knob: some View {
        ZStack {
            Circle().fill(look.card).frame(width: 34, height: 34)
            Circle().fill(look.ink).frame(width: 30, height: 30)
            HStack(spacing: 4) {
                Image(systemName: "chevron.left")
                Image(systemName: "chevron.right")
            }
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(look.card)
        }
        .frame(width: 44, height: 44)
    }
}

// MARK: Above and below it

struct DayLineSky: View {
    /// Clear of the close button.
    static let moonInset: CGFloat = 92
    /// Where the words end, in points.
    static let words: CGFloat = 178
    static let river: CGFloat = 18

    let scene: HeaderScene
    let height: CGFloat
    let look: WeatherLook
    var store = HeaderArtStore.shared

    var body: some View {
        ZStack {
            HeaderScenery(
                scene: scene, height: height, showsCity: look.theme != .dial, moonInset: Self.moonInset, theme: look.theme,
                // Kula Belgrade stands under the words, wherever they end.
                cityScale: min((height - Self.words - 2) / (PaperHomeArt.towerHeight * height / HeaderArt.designHeight), 1),
                riverHeight: Self.river,
                store: store, name: "weather sky", settle: 0.12
            )
                .ignoresSafeArea()
            // Frame's words are dark at night too. Paper's sky is pale enough to
            // read over: nothing hides it.
            if look.theme == .frame {
                LinearGradient(
                    stops: [
                        .init(color: look.page, location: 0),
                        .init(color: look.page.opacity(0.94), location: 0.69),
                        .init(color: look.page.opacity(0), location: 0.89),
                    ],
                    startPoint: .leading, endPoint: .trailing
                )
                .ignoresSafeArea()
            }
        }
    }
}

/// The sky of the chosen time and, over it, the screen's one reading.
private struct DayLineHeader: View {
    @Environment(\.weatherLook) private var look
    @ObservedObject var chosen: Live<Date?>
    let timeline: WeatherTimeline
    let day: WeatherTimeline.Day
    let age: WeatherRefresh.Age?
    let calendar: Calendar
    let store: HeaderArtStore
    let height: CGFloat
    let widest: String

    var body: some View {
        let instant = timeline.shown(chosen.value, in: day)
        let scene = timeline.scene(at: instant, in: day)
        ZStack(alignment: .topLeading) {
            DayLineSky(scene: scene, height: height, look: look, store: store)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 16) {
                    Text(verbatim: DayLineText.time(instant, in: day, now: timeline.now, calendar: calendar)).font(look.text(21))
                    WeatherAgeMark(age: age, font: look.text(16), tint: look.ink)
                }
                if day.index > 0, day.hours.isEmpty {
                    DayLineSummary(summary: day.summary)
                } else if let reading = timeline.reading(at: instant) {
                    DayLineReading(reading: reading, widest: widest)
                } else {
                    Text(verbatim: ForecastText.unavailable).font(look.heading(31))
                }
            }
            .lineLimit(1)
            .padding(.leading, 34)
            .padding(.top, 26)
            // Clear of the close button.
            .padding(.trailing, 90)
            .foregroundColor(look.ink)
        }
        .frame(height: height, alignment: .top)
        .skySigns(
            moon: scene.moon, wind: timeline.reading(at: instant)?.air, height: height, moonInset: DayLineSky.moonInset,
            look: look
        )
    }
}

private struct DayLineReading: View {
    @Environment(\.weatherLook) private var look
    let reading: WeatherReading
    let widest: String

    var body: some View {
        HStack(alignment: .top, spacing: 26) {
            Text(verbatim: widest).hidden()
                .overlay(alignment: .leading) { Text(verbatim: degrees(reading.temperature)).fixedSize() }
                .font(look.number(116))
                .fixedSize()
                .padding(.vertical, -26)
            VStack(alignment: .leading, spacing: 14) {
                Text(reading.condition.title).font(look.heading(31))
                HStack(alignment: .top, spacing: 30) {
                    if let feelsLike = reading.feelsLike {
                        DayLineFact(label: String(localized: "Feels like", bundle: .app, locale: .app), value: degrees(feelsLike))
                    }
                    if let wind = reading.wind {
                        DayLineFact(
                            label: reading.isGusts ? String(localized: "Gusts", bundle: .app, locale: .app) : String(localized: "Wind", bundle: .app, locale: .app),
                            value: WeatherText.wind(wind, locale: .app),
                            sock: reading.air.map { WindsockView(wind: $0, stripe: look.line, line: look.ink, height: 36, isFine: look.isRuled) }
                        )
                        .windSign()
                    }
                    if let rain = DayLineText.rain(reading.rain) { DayLineFact(label: rain.label, value: rain.value) }
                }
            }
            .padding(.top, 10)
        }
    }
}

/// A day the source gives no hours for. Its card has the temperatures and the
/// amount; here are its words and what the card leaves out.
private struct DayLineSummary: View {
    @Environment(\.weatherLook) private var look
    let summary: DayForecast?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(summary?.condition.title ?? ForecastText.unavailable).font(look.heading(40))
            if let summary, let chance = summary.precipitationChance {
                let falls = summary.condition.precipitation ?? .rain
                DayLineFact(label: DayLineText.chance(of: falls), value: DayLineText.percent(chance))
            }
        }
        .padding(.top, 10)
    }
}

private struct DayLineFact: View {
    @Environment(\.weatherLook) private var look
    let label: String
    let value: String
    /// The wind's own fact has one (#149).
    var sock: WindsockView?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(look.text(16, weight: .medium))
            HStack(spacing: 8) {
                sock
                Text(verbatim: value).font(look.theme == .frame ? Frame.text(28) : look.number(30)).monospacedDigit()
            }
        }
        .fixedSize()
        // Another figure mustn't push its neighbours.
        .frame(minWidth: sock == nil ? 112 : 150, alignment: .leading)
    }
}

/// Six days: the name, the sky, how much falls, high and low.
private struct DayLineDays: View, Equatable {
    let look: WeatherLook
    let days: [WeatherTimeline.Day]
    let signs: [Int: WeatherWarning.Level]
    let chosen: Int
    let calendar: Calendar
    let choose: (WeatherTimeline.Day) -> Void
    var locale = Locale.app

    nonisolated static func == (old: DayLineDays, new: DayLineDays) -> Bool {
        old.look == new.look && old.days == new.days && old.signs == new.signs && old.chosen == new.chosen && old.calendar == new.calendar && old.locale == new.locale
    }

    var body: some View {
        HStack(spacing: DayLine.dayGap) {
            ForEach(days) { day in
                Button { choose(day) } label: { card(day, isChosen: day.index == chosen) }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(day.index == chosen ? .isSelected : [])
            }
        }
    }

    private func card(_ day: WeatherTimeline.Day, isChosen: Bool) -> some View {
        // Paper's chosen day has a thick rule above it instead.
        let isFilled = isChosen && !look.isRuled
        return VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: day.index < 2 ? DayLineText.day(day.date, now: days[0].date, calendar: calendar) : DayLineText.shortDay(day.date))
                .font(look.text(19))
                .padding(.trailing, signs[day.index] == nil ? 0 : 24)
            Spacer(minLength: 4)
            if let summary = day.summary {
                HStack(spacing: 10) {
                    symbol(summary, isFilled: isFilled)
                    if let amount = summary.precipitationAmount, amount >= 0.1 {
                        Text(verbatim: WeatherText.rain(amount, locale: .app)).font(look.text(16, weight: .medium)).opacity(0.85)
                    }
                }
                .frame(height: 36)
                Spacer(minLength: 4)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: degrees(summary.high)).font(look.number(27))
                    if let low = summary.low {
                        Text(verbatim: degrees(low)).font(look.number(22)).foregroundColor(isFilled ? look.onChosen.opacity(0.85) : look.mute)
                    }
                }
            } else {
                Text(verbatim: "—").font(look.number(27)).foregroundColor(isFilled ? look.onChosen : look.mute)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, look.isRuled ? 8 : 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .overlay(alignment: .topTrailing) {
            if let level = signs[day.index] { WarningSign(level: level, size: 23).padding(.top, 12).padding(.trailing, look.isRuled ? 6 : 12) }
        }
        .foregroundColor(isFilled ? look.onChosen : look.ink)
        .background(look.isRuled ? .clear : isChosen ? look.chosen : look.card, in: RoundedRectangle(cornerRadius: look.radius))
        .overlay(alignment: .top) {
            if look.isRuled {
                Rectangle().fill(isChosen ? look.ink : look.hairline).frame(height: isChosen ? 4 : 1)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: look.radius))
    }

    @ViewBuilder private func symbol(_ summary: DayForecast, isFilled: Bool) -> some View {
        if isFilled {
            // The forecast's own colours are lost on the fill.
            Image(systemName: summary.condition.symbol()).font(.system(size: 28))
        } else {
            look.symbol(summary.condition, date: summary.date, size: 28)
        }
    }
}

// MARK: Words

extension String {
    /// For a weekday that starts its line: Russian writes them in lower case.
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

enum DayLineText {
    static func figure(_ rain: RainFigure) -> String {
        switch rain {
        case .millimetres(let amount): WeatherText.rain(amount, locale: .app)
        case .chance(let chance): percent(chance)
        }
    }

    static func percent(_ chance: Double) -> String { "\(Int((chance * 100).rounded()))%" }

    /// "Today", "Tomorrow" or "Sunday".
    static func day(_ date: Date, now: Date, calendar: Calendar) -> String {
        switch RelativeDay(date, now: now, calendar: calendar) {
        case .today: return String(localized: "Today", bundle: .app, locale: .app)
        case .tomorrow: return String(localized: "Tomorrow", bundle: .app, locale: .app)
        case .yesterday, .other: return date.formatted(.appDateTime.weekday(.wide)).capitalizedFirst
        }
    }

    /// "Now, 14:35", "Tomorrow, 03:00", "Sunday, 12:00"; a day without hours
    /// has no time to say.
    static func time(_ instant: Date, in day: WeatherTimeline.Day, now: Date, calendar: Calendar) -> String {
        if instant <= now {
            return "\(String(localized: "Now", bundle: .app, locale: .app)), \(hourText(now, timeZone: calendar.timeZone))"
        }
        let name = Self.day(instant, now: now, calendar: calendar)
        return day.hours.isEmpty ? name : "\(name), \(hourText(instant, timeZone: calendar.timeZone))"
    }

    /// "Sun 27".
    static func shortDay(_ date: Date) -> String { date.formatted(.appDateTime.weekday(.abbreviated).day()).capitalizedFirst }

    static func turn(_ turn: SunTurn) -> String {
        switch (turn.isSunrise, turn.isExact) {
        case (true, true): String(localized: "Sunrise \(hourText(turn.date))", bundle: .app, locale: .app)
        case (true, false): String(localized: "Sunrise", bundle: .app, locale: .app)
        case (false, true): String(localized: "Sunset \(hourText(turn.date))", bundle: .app, locale: .app)
        case (false, false): String(localized: "Sunset", bundle: .app, locale: .app)
        }
    }

    static func chance(of kind: Precipitation) -> String {
        kind == .snow ? String(localized: "Chance of snow", bundle: .app, locale: .app) : String(localized: "Chance of rain", bundle: .app, locale: .app)
    }

    /// The reading's last fact; nil when nobody knows a figure, and the sky's
    /// word has to do.
    static func rain(_ outlook: RainOutlook?) -> (label: String, value: String)? {
        switch outlook {
        case .dry:
            return (String(localized: "Rain or snow", bundle: .app, locale: .app), String(localized: "None", bundle: .app, locale: .app))
        case .wet(let kind, _, let amount?):
            let label = kind == .snow ? String(localized: "Snow an hour", bundle: .app, locale: .app) : String(localized: "Rain an hour", bundle: .app, locale: .app)
            return (label, WeatherText.rain(amount, locale: .app))
        case .wet(let kind, let likely?, nil): return (chance(of: kind), percent(likely))
        case .wet, nil: return nil
        }
    }

    /// The wettest hour's figure, over its bar.
    static func peak(_ hours: [HourForecast], _ bars: [Double]) -> (index: Int, text: String)? {
        guard let index = bars.indices.max(by: { bars[$0] < bars[$1] }), bars[index] > 0 else { return nil }
        return WeatherChart.rainFigure(hours[index]).map { (index, figure($0)) }
    }
}
