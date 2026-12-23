import HestiaKit
import SwiftUI
import UIKit

/// Where a finger has Home's time scale. While it moves, only the strip and
/// the date over it follow, by watching this: the page reads the instant when
/// the scale comes to rest, so the list and the cards don't hold up the drag
/// (#118).
@MainActor
final class HomeScrub: ObservableObject {
    /// The cursor's own time, by the minute.
    @MainActor
    final class Stamp: ObservableObject {
        @Published fileprivate(set) var instant: Date?
    }

    let stamp = Stamp()
    /// Nil while nothing moves the scale.
    var instant: Date? { stamp.instant }
    /// The day under the cursor while the scale moves.
    @Published private(set) var day: Date?

    /// Whether `instant` is on another day than the strip was drawn for.
    func move(to instant: Date, calendar: Calendar) -> Bool {
        if instant != stamp.instant { stamp.instant = instant }
        let new = calendar.startOfDay(for: instant)
        guard new != day else { return false }
        day = new
        return true
    }

    func stop() {
        guard stamp.instant != nil else { return }
        stamp.instant = nil
        day = nil
    }
}

/// Home's time scale (#112): the hours and the day's events on one axis that
/// slides under a red cursor. A drag moves the time read, through midnight
/// either way; a tap on a bar chooses its event.
struct HomeScale: View {
    @Environment(\.calendarScrolls) private var scrolls
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let timeline: HomeTimeline
    /// The day the page reads.
    let day: AgendaDay
    /// Whether all of that day's plans are known.
    var coverage = ScheduleCoverage.confirmed
    /// The instant under the cursor when nothing moves it.
    let center: Date
    /// The event chosen by a tap.
    var selected: String?
    /// Whose each lane is.
    var family = Family()
    let now: Date
    let calendar: Calendar
    @ObservedObject var scrub: HomeScrub
    /// The days around another one, for the strip while it moves; without it
    /// the strip keeps the page's.
    var around: ((Date) -> HomeTimeline?)?
    /// The scale has moved on to another day, and not yet come to rest.
    var crossed: (Date) -> Void = { _ in }
    /// The forecast over the same hours (#116); nil without any weather, and
    /// the strip is then its hours and bars alone.
    var forecast: HomeForecastTrack?
    /// A tap on the forecast.
    var openWeather: (() -> Void)?
    /// Glance's scale stands still: the first touch only wakes the panel.
    var moves = true
    /// A new instant to read: the one a drag or glide ends on, a tap's, or a
    /// step.
    let read: (Date) -> Void
    let choose: (CalendarEvent) -> Void

    /// The day the strip stands on: the one under the finger while it moves,
    /// else the page's.
    private var shownDay: Date { scrub.day ?? day.day }
    /// Where the page's day is among its timeline's.
    private var readDay: Int? { timeline.days.firstIndex { $0.start == day.day } }

    var body: some View {
        let timeline = scrub.day.flatMap { around?($0) } ?? self.timeline
        let layout = ScaleStrip.Layout(hasForecast: forecast != nil, lanes: timeline.lanes.count)
        // Where that day is among the timeline's.
        let shown = timeline.days.firstIndex { $0.start == shownDay }
        return GeometryReader { page in
            let width = page.size.width
            let axis = TimeAxis(origin: timeline.span.start, hourWidth: TimeAxis.hourWidth(page: width))
            let strip = ScaleStrip(
                timeline: timeline, forecast: forecast, day: shownDay, axis: axis, now: now, calendar: calendar, locale: .app
            )
            ZStack(alignment: .top) {
                if width <= 0 {
                    EmptyView()
                } else if scrolls {
                    ScaleScroller(
                        strip: strip, center: center, scrub: scrub, animates: !reduceMotion,
                        moved: moved, ended: ended,
                        tapped: { tapped(at: $0, y: $1, hourWidth: axis.hourWidth, in: timeline) }
                    )
                } else {
                    // Snapshots: `ImageRenderer` draws no UIKit view.
                    strip
                        .frame(width: strip.width, height: layout.height)
                        .offset(x: width / 2 - axis.x(of: center))
                        .frame(width: width, alignment: .leading)
                        .clipped()
                }
                HStack {
                    fade(from: .leading)
                    Spacer()
                    fade(from: .trailing)
                }
                if let shown {
                    ScaleLaneLabels(lanes: timeline.lanes, day: shown, family: family, layout: layout)
                }
                ScaleCursor(stamp: scrub.stamp, center: center, timeZone: calendar.timeZone)
                    .padding(.top, layout.cursorTop)
            }
        }
        .frame(height: layout.height)
        // Put away while it glides: the page is where it was last told.
        .onDisappear { scrub.stop() }
        .allowsHitTesting(moves)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Time scale"))
        .accessibilityValue(Text(verbatim: spoken))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(forward: true)
            case .decrement: step(forward: false)
            @unknown default: break
            }
        }
        .accessibilityActions {
            if forecast != nil, let openWeather {
                Button("Weather", action: openWeather)
            }
        }
    }

    private func fade(from edge: UnitPoint) -> some View {
        LinearGradient(
            colors: [Frame.paper, Frame.paper.opacity(0)], startPoint: edge, endPoint: edge == .leading ? .trailing : .leading
        )
        .frame(width: 28)
        .allowsHitTesting(false)
    }

    /// The day, the time, and what is on then or comes next.
    private var spoken: String {
        let focus = HomeFocus(at: center, in: day, selected: selected)
        let event = day.timed.first { $0.event.id == focus.row }?.event
        return [
            HomeDayText.heading(day.day, now: now, calendar: calendar),
            ClockText.time(center, locale: .app, timeZone: calendar.timeZone),
            HomeFocusText.place(focus.place, coverage: coverage), event?.schoolTitle,
            readDay.flatMap { ScaleLaneText.spoken(
                timeline.lanes, day: $0, at: center, family: family, now: now, calendar: calendar
            ) },
            forecast.map { ForecastText.spoken($0.hour(at: center)) },
        ].compactMap { $0 }.joined(separator: ", ")
    }

    private func step(forward: Bool) {
        scrub.stop()
        read(HomeTimeline.step(from: center, forward: forward, calendar: calendar))
    }

    private func moved(to instant: Date) {
        if scrub.move(to: instant, calendar: calendar) { crossed(instant) }
    }

    private func ended(at instant: Date) {
        read(instant)
        scrub.stop()
    }

    /// `y` is from the first lane's top: above it are the days' names and the
    /// forecast.
    private func tapped(at instant: Date, y: CGFloat, hourWidth: Double, in timeline: HomeTimeline) {
        let layout = ScaleStrip.Layout(hasForecast: forecast != nil, lanes: timeline.lanes.count)
        // The forecast ends above the days' names, which are the scale's.
        if forecast != nil, y + layout.lane.top < ScaleStrip.Layout.forecastBottom, let openWeather {
            openWeather()
            return
        }
        if let event = timeline.event(
            at: instant, y: y, rowHeight: layout.rowHeight, gap: ScaleStrip.Layout.laneGap, hourWidth: hourWidth
        ) {
            choose(event)
        } else {
            read(instant)
        }
    }
}

enum HomeFocusText {
    /// What a lit row says beside its title, or the day after its last one:
    /// that nothing more comes only when that is known.
    static func place(_ place: HomeFocus.Place, coverage: ScheduleCoverage) -> String? {
        switch place {
        case .on: String(localized: "At this time", bundle: .app, locale: .app)
        case .next: String(localized: "Up next", bundle: .app, locale: .app)
        case .after:
            CoverageText.empty(coverage, free: String(localized: "Nothing later this day", bundle: .app, locale: .app))
        case .empty: nil
        }
    }
}

/// The red line that stays in the middle, under the time it stands at.
private struct ScaleCursor: View {
    @ObservedObject var stamp: HomeScrub.Stamp
    let center: Date
    let timeZone: TimeZone

    var body: some View {
        VStack(spacing: 0) {
            Text(verbatim: ClockText.time(stamp.instant ?? center, locale: .app, timeZone: timeZone))
                .font(Frame.text(14, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                .foregroundColor(.white)
                .padding(.horizontal, 9)
                .frame(height: 20)
                .background(Frame.alert, in: Capsule())
                // An hour's name half under it isn't left as a stray digit.
                .padding(.horizontal, 16)
                .background(LinearGradient(
                    stops: [
                        .init(color: Frame.paper.opacity(0), location: 0), .init(color: Frame.paper, location: 0.14),
                        .init(color: Frame.paper, location: 0.86), .init(color: Frame.paper.opacity(0), location: 1),
                    ], startPoint: .leading, endPoint: .trailing
                ))
            Rectangle().fill(Frame.alert).frame(width: 2.5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
    }
}

/// The part that slides: a few days' hours, forecast, midnights and bars.
/// Each day is its own picture, drawn once and then only moved, so that
/// sliding costs nothing and a day crossed draws one day: the one coming in.
/// The scroll view hosts each on its own; the body, for snapshots, lays them
/// side by side.
struct ScaleStrip: View, Equatable {
    let timeline: HomeTimeline
    var forecast: HomeForecastTrack?
    /// The day being read: only the ones beside it are named.
    let day: Date
    let axis: TimeAxis
    let now: Date
    let calendar: Calendar
    /// For the words; another language draws it again.
    let locale: Locale

    /// Where the strip's rows lie: the hours, then with a forecast its
    /// symbols and temperatures, then the bars.
    struct Layout: Equatable {
        let hasForecast: Bool
        /// One, or with members a lane each and the household's (#113).
        var lanes = 1

        static let laneGap: CGFloat = 2
        /// What several lanes share, so that the agenda stays in reach.
        private static let lanesBudget: CGFloat = 112

        static let hourY: CGFloat = 10
        static let symbolY: CGFloat = 27
        static let temperatureY: CGFloat = 46
        /// The temperature trace runs between these, behind the symbols.
        static let trace = (top: CGFloat(20), bottom: CGFloat(38))
        /// Where the trace's fill and the rain's shading end.
        static let forecastBottom: CGFloat = 57

        var rowHeight: CGFloat {
            guard lanes > 1 else { return 28 }
            let share = (Self.lanesBudget - CGFloat(lanes - 1) * Self.laneGap) / CGFloat(lanes)
            return min(max(share.rounded(.down), 14), 24)
        }
        func rowTop(_ index: Int) -> CGFloat { lane.top + CGFloat(index) * (rowHeight + Self.laneGap) }
        /// The bars' part of the height, all the lanes of it.
        var lane: (top: CGFloat, height: CGFloat) {
            let count = CGFloat(max(lanes, 1))
            return (hasForecast ? 78 : 38, count * rowHeight + (count - 1) * Self.laneGap)
        }
        var height: CGFloat { lane.top + lane.height + 2 }
        /// The names of the days beside a midnight.
        var dayNameY: CGFloat { hasForecast ? 67 : 28 }
        /// Clear of the cursor's time when the midnight is under it.
        var dayNameGap: CGFloat { hasForecast ? 42 : 6 }
        /// The cursor starts under the forecast, not across it.
        var cursorTop: CGFloat { hasForecast ? 58 : 0 }
        var midnightTop: CGFloat { hasForecast ? 0 : 20 }
    }

    var layout: Layout { Layout(hasForecast: forecast != nil, lanes: timeline.lanes.count) }

    var width: CGFloat { axis.length(of: timeline.span) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(days, id: \.day.start) { day in
                day.offset(x: CGFloat(axis.x(of: day.day.start)))
            }
            marks
        }
        .frame(width: width, height: layout.height, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    /// What lies over the days and moves from one to another.
    var marks: ScaleMarks {
        ScaleMarks(
            midnights: timeline.days.map(\.start), day: day, axis: axis, now: now,
            calendar: calendar, locale: locale, layout: layout
        )
    }

    /// Each day with only what shows on it, so that one no plan or forecast
    /// has changed is left as it was drawn.
    var days: [ScaleDayStrip] {
        let samples = forecast?.samples(calendar: calendar) ?? []
        let temperatures = forecast?.temperatures
        return timeline.days.enumerated().map { index, day in
            // What reaches over a midnight is drawn on both its days.
            let near = DateInterval(start: day.start.addingTimeInterval(-4 * 3600), end: day.end.addingTimeInterval(4 * 3600))
            return ScaleDayStrip(
                day: day,
                lanes: timeline.lanes.map { lane in
                    ScaleDayStrip.Lane(
                        isKnown: lane.coverage[index].isConfirmed,
                        bars: lane.bars.filter { $0.start < day.end && $0.end >= day.start }
                    )
                },
                forecast: forecast?.slice(near),
                samples: samples.filter { near.contains($0.date) },
                temperatures: temperatures,
                hourNames: forecast?.unsampled(day.hours, calendar: calendar) ?? day.hours,
                hourWidth: axis.hourWidth, layout: layout, timeZone: calendar.timeZone, locale: locale
            )
        }
    }
}

/// The names of the days beside the one read, and the real time. A few views,
/// so a day crossed costs no picture for them.
struct ScaleMarks: View, Equatable {
    let midnights: [Date]
    let day: Date
    let axis: TimeAxis
    let now: Date
    let calendar: Calendar
    let locale: Locale
    let layout: ScaleStrip.Layout

    var width: CGFloat {
        guard let first = midnights.first, let last = midnights.last else { return 0 }
        return CGFloat(axis.x(of: calendar.date(byAdding: .day, value: 1, to: last) ?? last) - axis.x(of: first))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            dayNames
            nowMarker
        }
        .frame(width: width, height: layout.height, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    private func x(_ date: Date) -> CGFloat { CGFloat(axis.x(of: date)) }

    /// The two midnights around the day read name the day across them.
    @ViewBuilder private var dayNames: some View {
        ForEach(Array(midnights.indices.dropFirst()), id: \.self) { index in
            if midnights[index] == day {
                name("‹ " + ScaleText.day(midnights[index - 1], now: now, calendar: calendar), before: midnights[index])
            } else if midnights[index - 1] == day {
                name(ScaleText.day(midnights[index], now: now, calendar: calendar) + " ›", after: midnights[index])
            }
        }
    }

    private func name(_ text: String, before midnight: Date) -> some View {
        name(text, alignment: .trailing)
            .position(x: x(midnight) - layout.dayNameGap - Self.nameWidth / 2, y: layout.dayNameY)
    }

    private func name(_ text: String, after midnight: Date) -> some View {
        name(text, alignment: .leading)
            .position(x: x(midnight) + layout.dayNameGap + Self.nameWidth / 2, y: layout.dayNameY)
    }

    private static let nameWidth: CGFloat = 200

    private func name(_ text: String, alignment: Alignment) -> some View {
        Text(verbatim: text)
            .font(Frame.text(12, weight: .semibold))
            .foregroundColor(Frame.teal)
            .lineLimit(1)
            .frame(width: Self.nameWidth, alignment: alignment)
    }

    /// The real time, wherever the scale has gone.
    @ViewBuilder private var nowMarker: some View {
        if let first = midnights.first, now >= first, CGFloat(axis.x(of: now)) <= width {
            let x = x(now), top = layout.lane.top
            Rectangle()
                .fill(Frame.ink)
                .frame(width: 2, height: layout.lane.height + 3)
                .offset(x: x - 1, y: top - 3)
            Circle()
                .fill(Frame.ink)
                .frame(width: 7, height: 7)
                .offset(x: x - 3.5, y: top - 7)
        }
    }
}

/// One day of the strip, its own picture: from its midnight to the next.
struct ScaleDayStrip: View, Equatable {
    struct Lane: Equatable {
        var isKnown: Bool
        var bars: [HomeTimeline.Bar]
    }

    /// Counts the days drawn, for tests.
    final class Draws: @unchecked Sendable {
        var seen: ((Date) -> Void)?
    }

    static let draws = Draws()

    let day: HomeTimeline.Day
    let lanes: [Lane]
    /// The forecast's hours on and beside the day.
    let forecast: HomeForecastTrack?
    let samples: [HomeForecastTrack.Hour]
    /// The whole forecast's, so that every day's line has one scale.
    let temperatures: ClosedRange<Double>?
    let hourNames: [Date]
    let hourWidth: Double
    let layout: ScaleStrip.Layout
    let timeZone: TimeZone
    /// For the words; another language draws it again.
    let locale: Locale

    private typealias Layout = ScaleStrip.Layout

    private var width: CGFloat { x(day.end) }

    private func x(_ date: Date) -> CGFloat {
        CGFloat(TimeAxis(origin: day.start, hourWidth: hourWidth).x(of: date))
    }

    var body: some View {
        Canvas { context, size in
            Self.draws.seen?(day.start)
            // Or it could paint over the day before.
            context.clip(to: Path(CGRect(origin: .zero, size: size)))
            draw(in: context)
        }
        .frame(width: width, height: layout.height)
        .overlay(alignment: .topLeading) { symbols }
        // In its own host, which is snapped to whole pixels.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frame(height: layout.height)
        .accessibilityHidden(true)
    }

    /// One view to a named hour, over the drawing: what stands for an hour's
    /// sky is chosen in `ForecastSymbol` (#117's moon among them).
    private var symbols: some View {
        ZStack(alignment: .topLeading) {
            ForEach(samples.filter { $0.date >= day.start && $0.date < day.end }, id: \.date) { hour in
                ForecastSymbol(condition: hour.condition, isDaylight: hour.isDaylight, date: hour.date, size: 16)
                    .position(x: x(hour.date), y: Layout.symbolY)
            }
        }
        .frame(width: width, height: layout.height, alignment: .topLeading)
    }

    private func draw(in context: GraphicsContext) {
        if let forecast {
            drawForecast(forecast, in: context)
            drawSamples(in: context)
            drawGaps(of: forecast, in: context)
        }
        drawLanes(in: context)
        drawHours(in: context)
        drawBars(in: context)
        drawMidnights(in: context)
    }

    /// Soft blue over the hours something falls in, one patch to a spell.
    private func drawRain(of forecast: HomeForecastTrack, in context: GraphicsContext) {
        var spells: [(start: Date, end: Date)] = []
        for hour in forecast.hours where hour.wet != nil {
            if let last = spells.last, hour.date <= last.end {
                spells[spells.count - 1].end = hour.end
            } else {
                spells.append((hour.date, hour.end))
            }
        }
        for spell in spells {
            let rect = CGRect(x: x(spell.start), y: 16, width: x(spell.end) - x(spell.start), height: Layout.forecastBottom - 16)
            context.fill(Path(rect), with: .linearGradient(
                Gradient(colors: [Frame.rainFill.opacity(0.3), Frame.rainFill, Frame.rainFill.opacity(0.7)]),
                startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.minX, y: rect.maxY)
            ))
        }
    }

    /// The warm fill, the rain over it so its blue stays blue, and the line on
    /// top of both.
    private func drawForecast(_ forecast: HomeForecastTrack, in context: GraphicsContext) {
        let lines = traces(of: forecast)
        for line in lines {
            var fill = line.path
            fill.addLine(to: CGPoint(x: line.end, y: Layout.forecastBottom))
            fill.addLine(to: CGPoint(x: line.start, y: Layout.forecastBottom))
            context.fill(fill, with: .linearGradient(
                Gradient(colors: [Frame.warm.opacity(0.16), Frame.warm.opacity(0)]),
                startPoint: CGPoint(x: 0, y: Layout.trace.top), endPoint: CGPoint(x: 0, y: Layout.forecastBottom)
            ))
        }
        drawRain(of: forecast, in: context)
        for line in lines {
            context.stroke(line.path, with: .color(Frame.warm.opacity(0.75)), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }
    }

    /// The thin warm line, level at each hour so it never overshoots, and only
    /// within a run of known hours.
    private func traces(of forecast: HomeForecastTrack) -> [(path: Path, start: CGFloat, end: CGFloat)] {
        guard let range = temperatures else { return [] }
        let band = Layout.trace
        func point(_ hour: HomeForecastTrack.Hour) -> CGPoint {
            let span = range.upperBound - range.lowerBound
            let share = span > 0 ? (hour.temperature - range.lowerBound) / span : 0.5
            return CGPoint(x: x(hour.date), y: band.bottom - (band.bottom - band.top) * CGFloat(share))
        }
        return forecast.runs.filter { $0.count > 1 }.map { run in
            let points = run.map(point)
            var line = Path()
            line.move(to: points[0])
            for (from, to) in zip(points, points.dropFirst()) {
                let middle = (from.x + to.x) / 2
                line.addCurve(to: to, control1: CGPoint(x: middle, y: from.y), control2: CGPoint(x: middle, y: to.y))
            }
            return (line, points[0].x, points[points.count - 1].x)
        }
    }

    /// Each named hour's time over its symbol, its temperature under.
    private func drawSamples(in context: GraphicsContext) {
        for hour in samples {
            drawName(of: hour.date, in: context)
            context.draw(
                Text(verbatim: degrees(hour.temperature)).font(Frame.number(17)).foregroundColor(Frame.ink),
                at: CGPoint(x: x(hour.date), y: Layout.temperatureY)
            )
        }
    }

    /// A long enough stretch of the day without a forecast says so.
    private func drawGaps(of forecast: HomeForecastTrack, in context: GraphicsContext) {
        for gap in forecast.gaps(in: DateInterval(start: day.start, end: day.end)) where gap.duration >= 6 * 3600 {
            context.draw(
                Text(verbatim: ForecastText.unavailable).font(Frame.text(13, weight: .medium)).foregroundColor(Frame.mute),
                at: CGPoint(x: x(gap.start.addingTimeInterval(gap.duration / 2)), y: Layout.symbolY + 8)
            )
        }
    }

    private func drawName(of hour: Date, in context: GraphicsContext) {
        context.draw(
            Text(verbatim: hourText(hour, timeZone: timeZone)).font(Frame.text(11.5, weight: .semibold)).foregroundColor(Frame.mute),
            at: CGPoint(x: x(hour), y: Layout.hourY)
        )
    }

    /// A track where every plan of its own is known. None where some may be
    /// missing: a free day must not look like one then.
    private func drawLanes(in context: GraphicsContext) {
        for (number, lane) in lanes.enumerated() where lane.isKnown {
            let rect = CGRect(x: 0, y: layout.rowTop(number), width: width, height: layout.rowHeight)
            context.fill(Path(rect), with: .color(Frame.fill))
        }
    }

    private func drawHours(in context: GraphicsContext) {
        // With a forecast its samples name the hours they cover.
        for hour in hourNames {
            drawName(of: hour, in: context)
        }
        for hour in day.hours {
            let tick = CGRect(x: x(hour) - 0.5, y: layout.lane.top, width: 1, height: layout.lane.height)
            context.fill(Path(tick), with: .color(Frame.mute.opacity(0.22)))
        }
    }

    private func drawBars(in context: GraphicsContext) {
        for (number, lane) in lanes.enumerated() {
            for bar in lane.bars {
                let start = x(bar.start), end = x(bar.end)
                let height = layout.rowHeight / CGFloat(bar.rows)
                // A thin lane keeps its rows apart by less.
                let inset = min(1, height / 8)
                let rect = CGRect(
                    x: start + 0.5, y: layout.rowTop(number) + height * CGFloat(bar.row) + inset,
                    width: max(end - start - 1, 3), height: max(height - 2 * inset, 2)
                )
                context.fill(
                    Path(roundedRect: rect, cornerRadius: min(4, rect.height / 2)),
                    // The school day is faint under its lessons.
                    with: .color(bar.event.color.color.opacity(bar.isSchoolDay ? 0.35 : bar.event.shade))
                )
            }
        }
    }

    /// The midnights at both ends, half of each line on either day.
    private func drawMidnights(in context: GraphicsContext) {
        for edge in [0, width] {
            context.fill(
                Path(CGRect(
                    x: edge - 0.5, y: layout.midnightTop,
                    width: 1, height: layout.lane.top + layout.lane.height - layout.midnightTop
                )),
                with: .color(Frame.mute)
            )
        }
    }
}

enum ScaleText {
    /// "Yesterday", "Tomorrow", or "Fri, Dec 25".
    static func day(_ day: Date, now: Date, calendar: Calendar, locale: Locale = .app) -> String {
        switch RelativeDay(day, now: now, calendar: calendar) {
        case .yesterday: return String(localized: "Yesterday", bundle: .app, locale: locale)
        case .today: return String(localized: "Today", bundle: .app, locale: locale)
        case .tomorrow: return String(localized: "Tomorrow", bundle: .app, locale: locale)
        case .other:
            let date = day.formatted(
                Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
                    .weekday(.abbreviated).day().month(.abbreviated)
            )
            return date.prefix(1).uppercased() + date.dropFirst()
        }
    }
}

/// The strip in a scroll view, for iPadOS's own drag, fling and slow-down.
private struct ScaleScroller: UIViewRepresentable {
    let strip: ScaleStrip
    let center: Date
    let scrub: HomeScrub
    let animates: Bool
    let moved: (Date) -> Void
    let ended: (Date) -> Void
    let tapped: (Date, CGFloat) -> Void

    func makeUIView(context: Context) -> ScaleScrollView {
        ScaleScrollView(strip: strip, center: center)
    }

    func updateUIView(_ view: ScaleScrollView, context: Context) {
        view.moved = moved
        view.ended = ended
        view.tapped = tapped
        view.show(strip)
        // While a finger has it, the page follows the scale and not the
        // other way round; whatever takes the page elsewhere stops the scrub.
        if scrub.instant == nil { view.go(to: center, animated: animates) }
    }

    static func dismantleUIView(_ view: ScaleScrollView, coordinator: ()) {
        view.retire()
    }
}

/// Turns points into instants. The content is a long empty stretch of time
/// with the strip laid where its days are.
final class ScaleScrollView: UIScrollView, UIScrollViewDelegate {
    /// How far the content reaches each side of `anchor`: farther than anyone
    /// drags in one go.
    private static let reach: TimeInterval = 200 * 86_400

    var moved: (Date) -> Void = { _ in }
    var ended: (Date) -> Void = { _ in }
    /// The instant, and how far down from the first lane's top: under 0 is
    /// above the lanes.
    var tapped: (Date, CGFloat) -> Void = { _, _ in }

    /// A host to each day, by its midnight, and one over them.
    private var dayHosts: [Date: UIHostingController<ScaleDayStrip>] = [:]
    private let marks: UIHostingController<ScaleMarks>
    private var strip: ScaleStrip
    /// The instant in the middle of the content.
    private var anchor: Date
    /// The instant under the cursor, or on its way there.
    private(set) var current: Date
    /// A finger moves the scale, or did and it still glides.
    private(set) var isDriven = false
    /// Its size changes, which is no drag.
    private var isPlacing = false
    /// The size and scale the content was last laid out for.
    private var laid: (size: CGSize, hourWidth: Double) = (.zero, 0)
    private let tapGuard = ScaleTapGuard()

    init(strip: ScaleStrip, center: Date) {
        self.strip = strip
        marks = UIHostingController(rootView: strip.marks)
        anchor = center
        current = center
        super.init(frame: .zero)
        Self.place(marks, in: self)
        showDays()
        backgroundColor = .clear
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        alwaysBounceVertical = false
        scrollsToTop = false
        contentInsetAdjustmentBehavior = .never
        delegate = self
        let tap = UITapGestureRecognizer(target: self, action: #selector(tap(_:)))
        tapGuard.isStill = { [weak self] in self.map { !$0.isDecelerating && !$0.isDriven } ?? false }
        tap.delegate = tapGuard
        addGestureRecognizer(tap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private var hourWidth: Double { strip.axis.hourWidth }
    private var origin: Date { anchor.addingTimeInterval(-Self.reach) }
    private var axis: TimeAxis { TimeAxis(origin: origin, hourWidth: hourWidth) }

    private func offset(for date: Date) -> CGPoint {
        CGPoint(x: axis.x(of: date) - bounds.width / 2, y: 0)
    }

    func instant(at x: CGFloat) -> Date { axis.date(at: x) }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }
        // The rail opened, say, or a forecast came or went: the same instant
        // stays under the cursor, and nothing is left to drag up or down.
        if laid != (bounds.size, hourWidth) {
            laid = (bounds.size, hourWidth)
            place()
            // That ends a glide, and UIKit may not say so (the menu opening
            // during one).
            if isDriven { restIfLetGo() }
        }
        for (start, host) in dayHosts {
            move(host.view, from: start, to: host.rootView.day.end)
        }
        move(marks.view, from: strip.timeline.span.start, to: strip.timeline.span.end)
    }

    /// Edges on whole pixels, so two days meet without a seam and text stays
    /// sharp.
    private func move(_ view: UIView, from start: Date, to end: Date) {
        let scale = max(traitCollection.displayScale, 1)
        func pixel(_ date: Date) -> CGFloat { (CGFloat(axis.x(of: date)) * scale).rounded() / scale }
        let frame = CGRect(x: pixel(start), y: 0, width: pixel(end) - pixel(start), height: bounds.height)
        if view.frame != frame { view.frame = frame }
    }

    private static func place<Content>(_ host: UIHostingController<Content>, in scroll: UIScrollView) {
        host.view.backgroundColor = .clear
        host.view.isUserInteractionEnabled = false
        scroll.addSubview(host.view)
    }

    /// Leaves a day as it was drawn unless something on it has changed; one
    /// that has left the strip gives its host to the one coming in.
    private func showDays() {
        let days = strip.days
        let starts = Set(days.map(\.day.start))
        var spare = dayHosts.filter { !starts.contains($0.key) }.map(\.value)
        dayHosts = dayHosts.filter { starts.contains($0.key) }
        for day in days {
            if let host = dayHosts[day.day.start] {
                if host.rootView != day { host.rootView = day }
            } else if let host = spare.popLast() {
                host.rootView = day
                dayHosts[day.day.start] = host
            } else {
                let host = UIHostingController(rootView: day)
                Self.place(host, in: self)
                dayHosts[day.day.start] = host
            }
        }
        spare.forEach { $0.view.removeFromSuperview() }
        bringSubviewToFront(marks.view)
    }

    /// Puts `current` under the cursor at once.
    private func place() {
        isPlacing = true
        contentSize = CGSize(width: 2 * Self.reach / 3600 * hourWidth, height: bounds.height)
        setContentOffset(offset(for: current), animated: false)
        isPlacing = false
    }

    func show(_ strip: ScaleStrip) {
        guard strip != self.strip else { return }
        self.strip = strip
        showDays()
        marks.rootView = strip.marks
        setNeedsLayout()
    }

    func go(to date: Date, animated: Bool) {
        if isDriven { letGo() }
        let distance = abs(date.timeIntervalSince(current))
        guard distance >= 1 else { return }
        current = date
        guard laid.size.width > 0 else {
            anchor = date
            return
        }
        // A minute of the clock isn't worth a glide, and a far day has no
        // strip to glide over.
        let glides = animated && window != nil && distance > 120 && distance < TimeAxis.hoursShown * 3600
        if glides {
            setContentOffset(offset(for: date), animated: true)
        } else {
            if abs(date.timeIntervalSince(anchor)) > Self.reach / 2 { anchor = date }
            place()
            setNeedsLayout()
        }
    }

    /// It has left the page, which may be another by now: a glide's late end
    /// tells it nothing.
    func retire() {
        delegate = nil
        letGo()
        moved = { _ in }
        ended = { _ in }
        tapped = { _, _ in }
    }

    /// Takes the scale out of the finger's hold, or its glide.
    private func letGo() {
        isDriven = false
        panGestureRecognizer.isEnabled = false
        panGestureRecognizer.isEnabled = true
        setContentOffset(contentOffset, animated: false)
    }

    /// A finger that stops a gliding scale and lifts again doesn't drag it,
    /// and UIKit may then not say that it has come to rest.
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        restIfLetGo()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        restIfLetGo()
    }

    /// The movement is over, unless a finger or a glide still has the scale.
    private func restIfLetGo() {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isTracking, !self.isDecelerating, !self.isDragging else { return }
            self.finish()
        }
    }

    @objc private func tap(_ tap: UITapGestureRecognizer) {
        let point = tap.location(in: self)
        tapped(Self.minute(axis.date(at: point.x)), point.y - strip.layout.lane.top)
    }

    private static func minute(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded() * 60)
    }

    // MARK: UIScrollViewDelegate

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        isDriven = true
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard isDriven, !isPlacing else { return }
        current = axis.date(at: contentOffset.x + bounds.width / 2)
        moved(Self.minute(current))
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { finish() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        finish()
    }

    private func finish() {
        guard isDriven else { return }
        isDriven = false
        current = Self.minute(current)
        ended(current)
    }
}

/// A finger that stops a gliding scale doesn't tap it as well.
private final class ScaleTapGuard: NSObject, UIGestureRecognizerDelegate {
    var isStill: () -> Bool = { true }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        isStill()
    }
}
