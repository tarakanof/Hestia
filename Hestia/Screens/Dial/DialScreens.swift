import HestiaKit
import SwiftUI

/// The Dial theme (design note "Look and themes"): time as a shape. A 24-hour
/// ring with today's events as arcs; days as timelines; SF Rounded. Night is
/// a dim red-brown ring and clock.
struct DialPalette {
    let background: Color
    let ink: Color
    let dim: Color
    let track: Color
    let tick: Color
    let label: Color
    let now: Color
    /// Event colours are dimmed at night.
    let eventOpacity: Double

    static let day = DialPalette(
        background: Color(red: 0.082, green: 0.090, blue: 0.102),  // #15171A
        ink: Color(red: 0.910, green: 0.902, blue: 0.882),  // #E8E6E1
        dim: Color(red: 0.545, green: 0.561, blue: 0.588),  // #8B8F96
        track: Color(red: 0.141, green: 0.153, blue: 0.173),  // #24272C
        tick: Color(red: 0.290, green: 0.306, blue: 0.333),  // #4A4E55
        label: Color(red: 0.420, green: 0.439, blue: 0.471),  // #6B7078
        now: .white,
        eventOpacity: 1
    )

    static let night = DialPalette(
        background: .black,
        ink: Color(red: 0.361, green: 0.165, blue: 0.133),  // #5C2A22
        dim: Color(red: 0.239, green: 0.114, blue: 0.094),  // #3D1D18
        track: Color(red: 0.078, green: 0.031, blue: 0.027),  // #140807
        tick: Color(red: 0.165, green: 0.078, blue: 0.067),  // #2A1411
        label: Color(red: 0.165, green: 0.078, blue: 0.067),
        now: Color(red: 0.361, green: 0.165, blue: 0.133),
        eventOpacity: 0.45
    )

    static func font(_ size: CGFloat, weight: Font.Weight = .light) -> Font {
        .system(size: size, weight: weight, design: .rounded).monospacedDigit()
    }

    static func time(_ date: Date) -> String {
        ClockText.time(date, locale: .app, timeZone: .autoupdatingCurrent)
    }

    /// "Tue 8 Dec", in the iPad's language and region.
    static func shortDate(_ date: Date) -> String {
        date.formatted(.appDateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}

/// The 24-hour ring: midnight at the top, an hour tick each hour, today's
/// events as arcs and a dot at the current time.
struct DialRing: View {
    let now: Date
    let spans: [DialLayout.Span]
    let palette: DialPalette
    var width: CGFloat = 26

    var body: some View {
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            let radius = size / 2 - 60
            let center = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)
            ZStack {
                Circle().stroke(palette.track, lineWidth: width)
                    .frame(width: radius * 2, height: radius * 2)
                ForEach(spans, id: \.event.id) { span in
                    Circle()
                        // A point event still shows as a short mark.
                        .trim(from: span.start, to: max(span.start + 0.004, span.end - 0.002))
                        .stroke(span.event.color.color.opacity(palette.eventOpacity), lineWidth: width)
                        .rotationEffect(.degrees(-90))
                        .frame(width: radius * 2, height: radius * 2)
                }
                ticks(center: center, radius: radius)
                Circle().fill(palette.now).frame(width: 18, height: 18)
                    .position(point(center, radius, DialLayout.dayFraction(now, calendar: .autoupdatingCurrent)))
                    .liveAnimation(now)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }

    @ViewBuilder private func ticks(center: CGPoint, radius: CGFloat) -> some View {
        let ticks = DialLayout.hourTicks(on: now, calendar: .autoupdatingCurrent)
        Path { path in
            for (hour, fraction) in ticks.enumerated() {
                path.move(to: point(center, radius + 22, fraction))
                path.addLine(to: point(center, radius + (hour % 6 == 0 ? 34 : 28), fraction))
            }
        }
        .stroke(palette.tick, lineWidth: 1.5)
        ForEach([0, 6, 12, 18], id: \.self) { hour in
            Text(verbatim: "\(hour)")
                .font(DialPalette.font(14, weight: .regular))
                .foregroundColor(palette.label)
                .position(point(center, radius + 50, ticks[hour]))
        }
    }

    private func point(_ center: CGPoint, _ radius: CGFloat, _ fraction: Double) -> CGPoint {
        let angle = fraction * 2 * .pi - .pi / 2
        return CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
    }
}

/// Dial Ambient: the ring with today's events, the date and clock inside it.
/// Weather joins the centre with #5.
struct DialAmbient: View {
    let now: Date
    let today: AgendaDay?
    let calendar: Calendar

    var body: some View {
        ZStack {
            DialRing(now: now, spans: today.map { DialLayout.ring($0, calendar: calendar) } ?? [], palette: .day)
            VStack(spacing: 8) {
                Text(DialPalette.shortDate(now)).font(DialPalette.font(22, weight: .regular))
                    .foregroundColor(DialPalette.day.dim)
                Text(DialPalette.time(now)).rollingDigits(DialPalette.time(now)).font(DialPalette.font(132)).tracking(-2)
                    .lineLimit(1).minimumScaleFactor(0.5)
            }
            .foregroundColor(DialPalette.day.ink)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DialPalette.day.background.ignoresSafeArea())
    }
}

/// Dial's Home (Glance, and Active's Today): the clock, then today and
/// tomorrow as timelines, one lane per calendar, with a line at the current
/// time; the countdown and the next days beside them, the family at the foot.
struct DialGlance: View {
    let now: Date
    let access: CalendarAccess
    /// Whether every plan for the days is here, so an empty timeline is a
    /// free day.
    var coverage = ScheduleCoverage.confirmed
    let days: [AgendaDay]
    let calendar: Calendar
    /// Nil hides the temperature; a tap on it opens the weather screen.
    var weather: WeatherReport?
    var weatherAge: WeatherRefresh.Age?
    /// The level of the warning that holds or is near (#155).
    var warning: WeatherWarning.Level?
    var members: [MemberTile] = []
    var countdowns: [Countdown] = []
    var openWeather: (() -> Void)?
    var openMember: (UUID) -> Void = { _ in }
    private let hours = 7...23

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Over the timelines, for what a tap on the sky says.
            header.zIndex(1)
            HStack(alignment: .top, spacing: 28) {
                timelines
                if HomeCardColumn.hasCards(countdowns: countdowns, weather: weather, now: now, calendar: calendar) {
                    HomeCardColumn(
                        theme: .dial, countdowns: countdowns, weather: weather, now: now, calendar: calendar,
                        openWeather: openWeather
                    )
                    .frame(width: 260, alignment: .top)
                }
            }
            .padding(.horizontal, DialHomeSky.margin)
            .frame(maxHeight: .infinity, alignment: .top)
            if !members.isEmpty {
                FamilyStrip(tiles: members, look: .of(.dial), open: openMember)
                    .padding(.top, 14)
                    .padding(.horizontal, DialHomeSky.margin)
            }
        }
        .padding(.bottom, members.isEmpty ? 0 : 16)
        .foregroundColor(DialPalette.day.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(DialPalette.day.background.ignoresSafeArea())
    }

    /// The clock and the date on the left, the sky in words, the gusts and the
    /// temperature on the right, in the light of the weather (#153). The words
    /// hang beside the temperature and take no room in the layout.
    private var header: some View {
        let scene = HeaderScene(weather, now: now)
        let moonInset = DialHomeSky.moonInset(isStale: weatherAge.map { $0 != .fresh } ?? false, warns: warning != nil)
        return HStack(alignment: .firstTextBaseline, spacing: 18) {
            Text(DialPalette.time(now)).rollingDigits(DialPalette.time(now)).font(DialPalette.font(72))
            Text(DialPalette.shortDate(now)).font(DialPalette.font(20, weight: .regular))
                .foregroundColor(DialHomeSky.mute)
            Spacer(minLength: 0)
            if let weather {
                VStack(alignment: .trailing, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        if let warning { HomeWarningSign(level: warning) }
                        Text(degrees(weather.now.temperature)).font(DialPalette.font(44, weight: .regular)).lineLimit(1)
                    }
                    WeatherAgeMark(age: weatherAge, font: DialPalette.font(14, weight: .regular), tint: DialHomeSky.mute)
                }
                .frame(minWidth: DialHomeSky.temperatureWidth, alignment: .trailing)
                .opensWeather(openWeather)
                .accessibilityIdentifier("dial-temperature")
                .overlay(alignment: .topLeading) {
                    skyWords(scene)
                        .alignmentGuide(.leading) { $0.width + DialHomeSky.wordsSpacing }
                }
            } else if let warning {
                HomeWarningSign(level: warning).opensWeather(openWeather)
            }
        }
        .padding(.horizontal, DialHomeSky.margin)
        .padding(.top, 30)
        .padding(.bottom, 24)
        .background {
            // Without weather there is no sky to tell of.
            if weather != nil {
                GeometryReader { header in
                    DialHomeSky(scene: scene, height: header.size.height, moonInset: moonInset).ignoresSafeArea()
                }
            }
        }
        // On Glance the first touch only wakes the panel.
        .skySigns(
            moon: scene.moon, wind: scene.wind, height: nil, moonInset: moonInset,
            look: WeatherLook(.dial), isWindBelow: true, isOn: openWeather != nil
        )
    }

    /// From the scene, so they name the sky behind them.
    private func skyWords(_ scene: HeaderScene) -> some View {
        VStack(alignment: .trailing, spacing: 3) {
            if scene.condition != .unknown {
                Text(scene.condition.title).font(DialPalette.font(17, weight: .regular))
                    .opensWeather(openWeather)
            }
            if let wind = scene.wind, let strongest = wind.gust ?? wind.speed {
                let figure = WeatherText.wind(strongest, locale: .app)
                HStack(spacing: 6) {
                    WindsockView(wind: wind, stripe: Frame.warm, line: DialPalette.day.ink, height: 26)
                    Text(verbatim: wind.gust == nil ? figure : String(localized: "up to \(figure)", bundle: .app, locale: .app))
                        .font(DialPalette.font(17, weight: .semibold))
                }
                .windSign()
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(width: DialHomeSky.wordsWidth, alignment: .trailing)
        .padding(.top, 6)
    }

    @ViewBuilder private var timelines: some View {
        if access == .denied {
            VStack(alignment: .leading, spacing: 8) {
                Text("Calendars are off").font(DialPalette.font(30, weight: .regular))
                Text("Allow Hestia in Settings › Privacy & Security › Calendars.")
                    .font(DialPalette.font(17, weight: .regular)).foregroundColor(DialPalette.day.dim)
            }
            .padding(.top, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                CoverageLine(coverage: coverage, now: now, calendar: calendar, look: .of(.dial))
                    .padding(.bottom, 12)
                if let today = days.first {
                    label("TODAY", today)
                    DialTimeline(day: today, hours: hours, calendar: calendar, now: now, height: 240, shortLabels: true)
                }
                Rectangle().fill(DialPalette.day.track).frame(height: 1).padding(.vertical, 18)
                if days.count > 1 {
                    label("TOMORROW", days[1])
                    DialTimeline(day: days[1], hours: hours, calendar: calendar, now: nil, height: 150, shortLabels: true)
                }
            }
        }
    }

    /// "TODAY · RECYCLING DAY": the day and its all-day events.
    private func label(_ title: LocalizedStringKey, _ day: AgendaDay) -> some View {
        HStack(spacing: 0) {
            Text(title)
            ForEach(day.allDay) { event in
                Text(" · " + event.title.uppercased()).foregroundColor(event.color.color)
            }
        }
        .font(DialPalette.font(14, weight: .medium))
        .tracking(1.4)
        .foregroundColor(DialPalette.day.dim)
        .lineLimit(1)
        .padding(.bottom, 10)
    }
}

/// One day as a timeline: hour lines every two hours, events as rounded bars
/// in their calendar's lane, each followed by its time and title.
struct DialTimeline: View {
    let day: AgendaDay
    let hours: ClosedRange<Int>
    let calendar: Calendar
    /// The current time, drawn as a line; nil for days other than today.
    let now: Date?
    let height: CGFloat
    /// Hour numbers under the lines; stacked timelines show them on the last.
    var labels = true
    /// Where little room follows a bar, its label is the title alone: Home's
    /// timelines are narrowed by the column beside them.
    var shortLabels = false

    var body: some View {
        let layout = DialLayout.timeline(day, hours: hours, calendar: calendar)
        let lineHeight = labels ? height - 20 : height
        GeometryReader { geometry in
            let width = geometry.size.width
            let lanes = DialLayout.lanes(height: lineHeight - 4, count: layout.lanes)
            let lane = CGFloat(lanes.pitch)
            let bar = CGFloat(lanes.bar)
            ZStack(alignment: .topLeading) {
                ForEach(Array(stride(from: hours.lowerBound, through: hours.upperBound, by: 2)), id: \.self) { hour in
                    let x = width * CGFloat(hour - hours.lowerBound) / CGFloat(hours.count - 1)
                    Rectangle().fill(DialPalette.day.track).frame(width: 1, height: lineHeight).offset(x: x)
                    if labels {
                        Text(verbatim: "\(hour)").font(DialPalette.font(12, weight: .regular))
                            .foregroundColor(DialPalette.day.dim)
                            .offset(x: x - 6, y: height - 16)
                    }
                }
                ForEach(layout.spans, id: \.event.id) { span in
                    let x = width * span.start
                    let barWidth = max(10, width * (span.end - span.start) - 2)
                    let y = 4 + CGFloat(span.lane) * lane
                    Capsule().fill(span.event.color.color)
                        .frame(width: barWidth, height: bar)
                        .offset(x: x, y: y)
                        .opacity(span.event.end <= (now ?? .distantPast) ? 0.45 : span.event.shade)
                    // The label goes after the bar while there's room up to the
                    // next bar in its lane; otherwise inside a wide enough bar.
                    let after = width * span.room - 16
                    if after >= 60 {
                        label(span, size: bar, timed: !shortLabels || after >= 110)
                            .foregroundColor(DialPalette.day.ink.opacity(0.85))
                            .frame(maxWidth: after, alignment: .leading)
                            .frame(height: bar)
                            .offset(x: x + barWidth + 8, y: y)
                            .opacity(span.event.shade)
                    } else if barWidth >= 70 {
                        label(span, size: bar)
                            .foregroundColor(DialPalette.day.background)
                            .frame(maxWidth: barWidth - 16, alignment: .leading)
                            .frame(height: bar)
                            .offset(x: x + 8, y: y)
                            .opacity(span.event.shade)
                    } else if shortLabels, x >= 70, !layout.spans.contains(where: { $0.lane == span.lane && $0.start < span.start }) {
                        // Late in the day, alone in its lane: before the bar.
                        label(span, size: bar, timed: false)
                            .foregroundColor(DialPalette.day.ink.opacity(0.85))
                            .frame(width: x - 8, height: bar, alignment: .trailing)
                            .offset(y: y)
                            .opacity(span.event.shade)
                    }
                }
                if let now, day.day <= now {
                    let fraction = DialLayout.fraction(of: now, in: day.day, hours: hours, calendar: calendar)
                    if (0...1).contains(fraction) {
                        Rectangle().fill(DialPalette.day.now).frame(width: 2, height: labels ? height - 16 : height)
                            .offset(x: width * fraction)
                            .liveAnimation(now)
                    }
                }
            }
        }
        .frame(height: height)
    }

    private func label(_ span: DialLayout.Span, size: CGFloat, timed: Bool = true) -> some View {
        HStack(spacing: 5) {
            if timed { Text(time(of: span)).opacity(0.6) }
            Text(span.event.title)
        }
        .font(DialPalette.font(size >= 18 ? 14 : 12, weight: .regular))
        .lineLimit(1)
        .truncationMode(.tail)
    }

    /// Its start; on a later day of an event that began earlier, "…" and the
    /// time it ends that day.
    private func time(of span: DialLayout.Span) -> String {
        let style = Date.FormatStyle.appDateTime.hour().minute()
        guard span.startsBeforeDay else { return span.event.start.formatted(style) }
        return span.endsAfterDay ? "…" : "…" + span.event.end.formatted(style)
    }
}

/// Dial's countdown: the days left inside a ring, the title and date beside it.
struct DialCountdown: View {
    let title: String
    let date: Date?
    let days: Int
    let unit: String

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().stroke(DialPalette.day.tick, lineWidth: 6)
                if days == 0 {
                    Text("TODAY").font(DialPalette.font(17, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.5).padding(8)
                } else {
                    VStack(spacing: -2) {
                        Text(verbatim: "\(days)").font(DialPalette.font(36))
                        Text(unit).font(DialPalette.font(11, weight: .medium)).foregroundColor(DialPalette.day.dim)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(8)
                }
            }
            .frame(width: 92, height: 92)
            VStack(alignment: .leading, spacing: 4) {
                Text("COUNTDOWN").font(DialPalette.font(12, weight: .medium)).tracking(1.4)
                    .foregroundColor(DialPalette.day.dim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(title)
                    .font(DialPalette.font(19, weight: .medium))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                if let date {
                    Text(date, format: .appDateTime.day().month(.abbreviated).year())
                        .font(DialPalette.font(14, weight: .regular)).foregroundColor(DialPalette.day.dim)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DialPalette.day.track, in: RoundedRectangle(cornerRadius: 36, style: .continuous))
        .contentShape(Rectangle())
    }
}

/// Dial's next days: a pill per day with its temperature range as a track.
struct DialNextDays: View {
    let days: [DayForecast]
    let range: ClosedRange<Double>

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("NEXT DAYS").font(DialPalette.font(12, weight: .medium)).tracking(1.4)
                .foregroundColor(DialPalette.day.dim)
            ForEach(days, id: \.date) { day in
                HStack(spacing: 8) {
                    Text(day.date.formatted(.appDateTime.weekday(.abbreviated)))
                        .font(DialPalette.font(15, weight: .medium))
                        .frame(width: 34, alignment: .leading)
                    Image(systemName: day.condition.symbol())
                        .font(.system(size: 15))
                        .frame(width: 24)
                    Text(day.low.map(degrees) ?? "")
                        .font(DialPalette.font(14, weight: .regular)).foregroundColor(DialPalette.day.dim)
                        .frame(width: 34, alignment: .trailing)
                    track(day)
                    Text(degrees(day.high))
                        .font(DialPalette.font(14, weight: .medium))
                        .frame(width: 34, alignment: .leading)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(DialPalette.day.track, in: Capsule())
            }
        }
        .contentShape(Rectangle())
    }

    private func track(_ day: DayForecast) -> some View {
        GeometryReader { geometry in
            let span = max(range.upperBound - range.lowerBound, 1)
            let start = ((day.low ?? day.high) - range.lowerBound) / span * geometry.size.width
            let end = (day.high - range.lowerBound) / span * geometry.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(DialPalette.day.tick.opacity(0.5))
                Capsule()
                    .fill(LinearGradient(colors: [Frame.cold, Frame.warm], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(end - start, 6))
                    .offset(x: start)
            }
        }
        .frame(height: 6)
    }
}

/// Dial Night: the ring without events, dim red-brown, and the clock.
struct DialNight: View {
    let now: Date

    var body: some View {
        ZStack {
            DialRing(now: now, spans: [], palette: .night, width: 16)
            VStack(spacing: 10) {
                Text(DialPalette.time(now)).rollingDigits(DialPalette.time(now)).font(DialPalette.font(120))
                Text(DialPalette.shortDate(now)).font(DialPalette.font(20, weight: .regular))
                    .foregroundColor(DialPalette.night.dim)
            }
            .foregroundColor(DialPalette.night.ink)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
    }
}
