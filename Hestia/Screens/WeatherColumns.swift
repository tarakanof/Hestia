import HestiaKit
import SwiftUI

/// Columns (#148): the days side by side on one temperature scale; the open
/// one tells its parts and what to wear, and a part its hours.
///
/// Light enough for the wall iPad: a tap moves the closed columns, which are
/// drawn once, and builds only the day it opens.
struct WeatherColumns: View {
    /// What it opens at; the pictures for review open elsewhere.
    struct Opening {
        var day = 0
        /// Which of the day's parts shows its hours, counted from the first one shown.
        var part: Int?
    }

    static let top: CGFloat = 96

    @Environment(\.weatherLook) private var look
    let timeline: WeatherTimeline
    let age: WeatherRefresh.Age?
    let calendar: Calendar
    let warnings: [WeatherWarning]
    let openWarnings: () -> Void
    @StateObject private var choice: WeatherColumnsChoice

    /// `choice`: a test's own finger.
    init(
        timeline: WeatherTimeline, age: WeatherRefresh.Age?, calendar: Calendar, warnings: [WeatherWarning] = [],
        openWarnings: @escaping () -> Void = {}, opensAt: Opening = Opening(),
        choice: WeatherColumnsChoice? = nil
    ) {
        self.timeline = timeline
        self.age = age
        self.calendar = calendar
        (self.warnings, self.openWarnings) = (warnings, openWarnings)
        let day = timeline.days.first { $0.index == opensAt.day }
        _choice = StateObject(wrappedValue: choice ?? WeatherColumnsChoice(
            day: opensAt.day == 0 ? nil : day?.date,
            part: opensAt.part.flatMap { index in day.map { timeline.parts(of: $0, calendar: calendar)[index].id } }
        ))
    }

    var body: some View {
        let open = choice.open(in: timeline)
        let signs = WarningDays.levels(warnings, timeline: timeline, calendar: calendar)
        ZStack(alignment: .topLeading) {
            WeatherColumnsNow(reading: timeline.reading(at: timeline.now), isGusts: timeline.windIsGusts, age: age)
                .frame(height: 54)
                .padding(.leading, 34)
                // Clear of the close button.
                .padding(.trailing, 90)
                .padding(.top, 20)
            GeometryReader { page in
                let layout = WeatherColumnsLayout(size: page.size, days: timeline.days, open: open.index, gap: look.isRuled ? 0 : 8)
                ZStack(alignment: .topLeading) {
                    ForEach(timeline.days) { day in
                        let isOpen = day.index == open.index
                        WeatherColumn(
                            look: look, day: day, warning: signs[day.index], layout: layout.scale, today: timeline.days[0].date, calendar: calendar
                        ) {
                            choice.choose(day)
                        }
                        .equatable()
                        .frame(width: layout.closed, height: page.size.height)
                        .opacity(isOpen ? 0 : 1)
                        .allowsHitTesting(!isOpen)
                        .accessibilityHidden(isOpen)
                        .offset(x: layout.x(day.index))
                    }
                    WeatherOpenDay(
                        timeline: timeline, day: open, calendar: calendar,
                        warnings: warnings.on(open.date, now: timeline.now, calendar: calendar), openWarnings: openWarnings,
                        choice: choice, width: layout.wide
                    )
                        .frame(width: layout.wide, height: page.size.height)
                        .id(open.date)
                        .transition(.opacity)
                        .offset(x: layout.x(open.index))
                }
                .animation(.easeInOut(duration: Motion.tab), value: open.date)
            }
            .padding(.horizontal, DayLine.margin)
            .padding(.top, Self.top)
            .padding(.bottom, DayLine.margin)
        }
        .skySigns(
            moon: nil, wind: timeline.reading(at: timeline.now)?.air, height: 0, moonInset: 0, look: look, isWindBelow: true
        )
    }
}

/// The open day, and which of its parts shows its hours.
@MainActor
final class WeatherColumnsChoice: ObservableObject {
    /// Its midnight, so the day stays the one opened when the date changes; nil
    /// is today, whichever day that is.
    @Published private var date: Date?
    /// The part's `WeatherPeriod.id`.
    @Published private(set) var part: Date?
    /// The open days' skies, let go with the screen: one for each day.
    let store = HeaderArtStore(keeps: 6)

    init(day: Date? = nil, part: Date? = nil) {
        date = day
        self.part = part
    }

    /// Midnight may take away the day that was open.
    func open(in timeline: WeatherTimeline) -> WeatherTimeline.Day {
        timeline.days.first { $0.date == date } ?? timeline.days[0]
    }

    func choose(_ day: WeatherTimeline.Day) {
        part = nil
        date = day.index == 0 ? nil : day.date
        Log.display.notice("weather day \(day.index, privacy: .public)")
    }

    /// The part already showing its hours folds up.
    func toggle(_ period: WeatherPeriod) {
        part = part == period.id ? nil : period.id
        Log.display.notice("weather part \(self.part == nil ? "closed" : "open", privacy: .public)")
    }
}

/// Where the columns stand, and the one scale all of them share.
struct WeatherColumnsLayout: Equatable {
    /// What a closed column needs to draw its bar; the same whichever day is open.
    struct Scale: Equatable {
        /// Below the name, the sky and a warning's sign (#155).
        static let top: CGFloat = 196
        static let bottom: CGFloat = 84

        let height: CGFloat
        let range: ClosedRange<Double>?

        func y(_ value: Double) -> CGFloat {
            guard let range, range.upperBound > range.lowerBound else { return Self.top }
            let share = (range.upperBound - value) / (range.upperBound - range.lowerBound)
            return Self.top + share * max(height - Self.top - Self.bottom, 1)
        }
    }

    let closed: CGFloat
    let wide: CGFloat
    let gap: CGFloat
    let open: Int
    /// The days' indices, in order: a day nobody knows anything about has no column.
    let indices: [Int]
    let scale: Scale

    init(size: CGSize, days: [WeatherTimeline.Day], open: Int, gap: CGFloat) {
        let others = CGFloat(days.count - 1)
        closed = max(88, (size.width * 0.09).rounded())
        wide = max(size.width - others * (closed + gap), closed)
        self.gap = gap
        self.open = open
        indices = days.map(\.index)
        scale = Scale(height: size.height, range: WeatherReport.temperatureRange(days.compactMap(\.outline)))
    }

    func x(_ index: Int) -> CGFloat {
        let place = CGFloat(indices.firstIndex(of: index) ?? 0)
        return place * (closed + gap) + (index > open ? wide - closed : 0)
    }
}

// MARK: Above the columns

/// The weather now, once, on one line.
private struct WeatherColumnsNow: View {
    @Environment(\.weatherLook) private var look
    let reading: WeatherReading?
    let isGusts: Bool
    let age: WeatherRefresh.Age?

    var body: some View {
        if let reading {
            ViewThatFits(in: .horizontal) {
                line(reading, size: 21)
                line(reading, size: 18)
                line(reading, size: 15)
            }
            .lineLimit(1)
        }
    }

    private func line(_ reading: WeatherReading, size: CGFloat) -> some View {
        HStack(spacing: 14) {
            Text("Now").font(look.text(size))
            look.symbol(reading.condition, isDaylight: reading.isDaylight, date: reading.date, size: 32)
            Text(verbatim: degrees(reading.temperature)).font(look.number(44))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: WeatherColumnsText.now(reading)).font(look.text(size, weight: .medium))
                WeatherAgeMark(age: age, font: look.text(15, weight: .medium), tint: look.mute)
            }
            if let wind = reading.wind {
                HStack(spacing: 7) {
                    if let air = reading.air { WindsockView(wind: air, stripe: look.line, line: look.ink, height: 36, isFine: look.isRuled) }
                    Text(verbatim: WeatherColumnsText.wind(wind, isGusts: isGusts)).font(look.text(size, weight: .medium))
                }
                .windSign()
                .padding(.leading, 8)
            }
        }
        .fixedSize()
    }
}

// MARK: A closed day

/// Its name, its sky, a bar from its high to its low, how much falls.
struct WeatherColumn: View, Equatable {
    /// Counts the drawings, for tests.
    static let draws = ScaleDayStrip.Draws()

    let look: WeatherLook
    let day: WeatherTimeline.Day
    /// The worst level that day.
    let warning: WeatherWarning.Level?
    let layout: WeatherColumnsLayout.Scale
    let today: Date
    let calendar: Calendar
    var locale = Locale.app
    let choose: () -> Void

    init(
        look: WeatherLook, day: WeatherTimeline.Day, warning: WeatherWarning.Level?, layout: WeatherColumnsLayout.Scale, today: Date, calendar: Calendar,
        choose: @escaping () -> Void
    ) {
        (self.look, self.day, self.layout, self.today, self.calendar) = (look, day, layout, today, calendar)
        self.warning = warning
        self.choose = choose
    }

    /// By what it shows: a day's hours change with every minute's timeline.
    nonisolated static func == (old: WeatherColumn, new: WeatherColumn) -> Bool {
        old.look == new.look && old.day.index == new.day.index && old.day.date == new.day.date
            && old.day.outline == new.day.outline && old.warning == new.warning && old.layout == new.layout && old.today == new.today
            && old.calendar == new.calendar && old.locale == new.locale
    }

    var body: some View {
        let _ = Self.draws.seen?(day.date)
        Button(action: choose) {
            ZStack(alignment: .top) {
                head
                if let outline = day.outline { bar(outline) }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(look.isRuled ? .clear : look.card, in: RoundedRectangle(cornerRadius: look.radius))
            .overlay(alignment: .top) { if look.isRuled { Rectangle().fill(look.ink).frame(height: 1) } }
            .overlay(alignment: .leading) { if look.isRuled { Rectangle().fill(look.hairline).frame(width: 1) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var head: some View {
        VStack(spacing: 2) {
            Text(verbatim: day.index < 2 ? DayLineText.day(day.date, now: today, calendar: calendar) : WeatherColumnsText.weekday(day.date))
                .font(look.text(18))
                .minimumScaleFactor(0.83)
            Text(verbatim: day.date.formatted(.appDateTime.day())).font(look.text(17, weight: .medium)).foregroundColor(look.mute)
            if let outline = day.outline {
                look.symbol(outline.condition, date: outline.date, size: 34).frame(height: 42).padding(.top, 8)
            } else {
                Text(verbatim: "—").font(look.number(25)).foregroundColor(look.mute).padding(.top, 8)
            }
            if let warning { WarningSign(level: warning, size: 28).padding(.top, 3) }
        }
        .padding(.horizontal, 3)
        .padding(.top, 14)
    }

    private func bar(_ summary: DayForecast) -> some View {
        let high = layout.y(summary.high)
        let low = max(summary.low.map(layout.y) ?? high, high + 14)
        return ZStack(alignment: .top) {
            Text(verbatim: degrees(summary.high)).font(look.number(25)).frame(height: 32).offset(y: high - 36)
            RoundedRectangle(cornerRadius: 7).fill(look.bar).frame(width: 14, height: low - high).offset(y: high)
            if let lowest = summary.low {
                Text(verbatim: degrees(lowest)).font(look.number(23)).foregroundColor(look.mute).frame(height: 30).offset(y: low + 4)
            }
            if let amount = summary.precipitationAmount, amount >= 0.1 {
                Text(verbatim: WeatherText.rain(amount, locale: .app))
                    .font(look.text(16, weight: .semibold))
                    .minimumScaleFactor(0.94)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 15)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

// MARK: The open day

private struct WeatherOpenDay: View {
    static let skyHeight: CGFloat = 150
    /// Between the Moon's room and the card's edge.
    static let moonInset: CGFloat = 20

    @Environment(\.weatherLook) private var look
    let timeline: WeatherTimeline
    let day: WeatherTimeline.Day
    let calendar: Calendar
    /// The day's own, the worst first.
    let warnings: [WeatherWarning]
    let openWarnings: () -> Void
    @ObservedObject var choice: WeatherColumnsChoice
    let width: CGFloat

    var body: some View {
        let parts = timeline.parts(of: day, calendar: calendar)
        VStack(spacing: 0) {
            sky
            if let worst = warnings.first {
                WarningStrip(
                    warning: worst, others: Array(warnings.dropFirst()),
                    when: WarningText.hours(worst, on: day.date, now: timeline.now, calendar: calendar), open: openWarnings
                )
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            if parts.isEmpty {
                WeatherDaySummary(summary: day.summary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                GeometryReader { page in
                    let heights = heights(parts, in: page.size.height)
                    VStack(spacing: 0) {
                        ForEach(Array(parts.enumerated()), id: \.element.id) { index, part in
                            WeatherPartRow(look: look, period: part, isOpen: part.id == choice.part, calendar: calendar) { choice.toggle(part) }
                                .equatable()
                                .frame(height: heights[index])
                                .overlay(alignment: .top) {
                                    if index > 0 { Rectangle().fill(look.hairline).frame(height: 1).padding(.horizontal, 16) }
                                }
                                .clipped()
                        }
                    }
                    .animation(.easeInOut(duration: Motion.tab), value: choice.part)
                }
            }
        }
        .background(look.card)
        .clipShape(RoundedRectangle(cornerRadius: look.radius))
        .overlay(alignment: .top) { if look.isRuled { Rectangle().fill(look.ink).frame(height: 1) } }
        // Beside the day before it, as the closed columns are.
        .overlay(alignment: .leading) {
            if look.isRuled, day.index > 0 { Rectangle().fill(look.hairline).frame(width: 1) }
        }
    }

    /// The part with its hours takes the room they need; the rest share what is left.
    private func heights(_ parts: [WeatherPeriod], in height: CGFloat) -> [CGFloat] {
        let isOpen = parts.map { $0.id == choice.part }
        guard isOpen.contains(true), parts.count > 1 else { return parts.map { _ in height / CGFloat(parts.count) } }
        let tall = min(max(height / CGFloat(parts.count), 206), height)
        return isOpen.map { $0 ? tall : (height - tall) / CGFloat(parts.count - 1) }
    }

    /// The sky now, or at noon of another day.
    private var sky: some View {
        let scene = timeline.scene(at: timeline.start(of: day), in: day)
        // Drawn as wide as the header's, whose sun stands right of the middle.
        let shift: CGFloat = 130
        return VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: DayLineText.day(day.date, now: timeline.now, calendar: calendar)).font(look.serif(32))
            Text(verbatim: WeatherColumnsText.date(day)).font(look.text(19, weight: .medium))
        }
        .lineLimit(1)
        .padding(.leading, 20)
        .padding(.top, 16)
        .foregroundColor(look.theme == .frame ? scene.ink.text : look.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(alignment: .topLeading) {
            HeaderScenery(
                scene: scene, height: Self.skyHeight, showsCity: false, moonInset: Self.moonInset, theme: look.theme, isOnCard: true,
                store: choice.store, name: "weather sky"
            )
            .frame(width: width + shift, height: Self.skyHeight)
            .offset(x: -shift)
        }
        .frame(height: Self.skyHeight)
        .clipped()
        .skySigns(moon: scene.moon, wind: nil, height: Self.skyHeight, moonInset: Self.moonInset, look: look)
    }
}

/// A day the source gives no hours for: its words and what its column showed.
private struct WeatherDaySummary: View {
    @Environment(\.weatherLook) private var look
    let summary: DayForecast?

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 16) {
                if let summary {
                    look.symbol(summary.condition, date: summary.date, size: 48)
                    Text(verbatim: summary.condition.title).font(look.heading(31))
                } else {
                    Text(verbatim: ForecastText.unavailable).font(look.heading(31))
                }
            }
            if let summary {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text(verbatim: degrees(summary.high)).font(look.number(64))
                    if let low = summary.low { Text(verbatim: degrees(low)).font(look.number(44)).foregroundColor(look.mute) }
                }
                if let falls = WeatherColumnsText.falls(summary) { Text(verbatim: falls).font(look.text(21, weight: .medium)) }
            }
            Text("No hourly forecast for this day from this source.").font(look.text(17, weight: .medium)).foregroundColor(look.mute)
        }
        .padding(20)
    }
}

/// A part of the day; open, its hours too.
private struct WeatherPartRow: View, Equatable {
    let look: WeatherLook
    let period: WeatherPeriod
    let isOpen: Bool
    let calendar: Calendar
    var locale = Locale.app
    let toggle: () -> Void

    init(look: WeatherLook, period: WeatherPeriod, isOpen: Bool, calendar: Calendar, toggle: @escaping () -> Void) {
        (self.look, self.period, self.isOpen, self.calendar) = (look, period, isOpen, calendar)
        self.toggle = toggle
    }

    nonisolated static func == (old: WeatherPartRow, new: WeatherPartRow) -> Bool {
        old.look == new.look && old.period == new.period && old.isOpen == new.isOpen && old.calendar == new.calendar
            && old.locale == new.locale
    }

    var body: some View {
        if let forecast = period.forecast {
            Button(action: toggle) {
                VStack(spacing: 10) {
                    row(forecast)
                    if isOpen {
                        WeatherPartHours(look: look, hours: forecast.hours).transition(.opacity)
                    }
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            HStack(spacing: 10) {
                name.frame(width: 94, alignment: .leading)
                Text(verbatim: ForecastText.unavailable).font(look.text(19, weight: .medium)).foregroundColor(look.mute)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(maxHeight: .infinity)
        }
    }

    private var name: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: period.part.title).font(look.text(20)).minimumScaleFactor(0.8)
            Text(verbatim: WeatherColumnsText.span(period, calendar: calendar))
                .font(look.text(16, weight: .medium)).foregroundColor(look.mute).minimumScaleFactor(0.94)
        }
        .lineLimit(1)
    }

    private func words(_ forecast: WeatherPeriod.Forecast, size: CGFloat, hasFigures: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: WeatherColumnsText.sky(forecast, hasFigures: hasFigures)).font(look.text(size, weight: .medium))
            if let wear = forecast.note.takeLine {
                Text(verbatim: wear).font(look.text(max(size - 2, 15), weight: .medium)).foregroundColor(look.mute)
            }
        }
    }

    private func row(_ forecast: WeatherPeriod.Forecast) -> some View {
        HStack(spacing: 10) {
            name.frame(width: 94, alignment: .leading)
            look.symbol(forecast.condition, isDaylight: forecast.isDaylight, date: forecast.known.start, size: 34).frame(width: 42)
            // The day's parts by their high, the dark ones by their low.
            Text(verbatim: degrees(period.part == .evening || period.part == .night ? forecast.low : forecast.high))
                .font(look.number(38))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 72, alignment: .trailing)
            // Beside an open part there is less room: smaller words first, then
            // no amounts, which the hours have; strong wind is never cut.
            ViewThatFits(in: .vertical) {
                words(forecast, size: 19)
                words(forecast, size: 17)
                words(forecast, size: 15)
                words(forecast, size: 15, hasFigures: false)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.down")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(look.mute)
                .rotationEffect(.degrees(isOpen ? 180 : 0))
                .accessibilityHidden(true)
        }
    }
}

private struct WeatherPartHours: View {
    let look: WeatherLook
    let hours: [HourForecast]

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(hours, id: \.date) { hour in
                VStack(spacing: 3) {
                    Text(verbatim: WeatherColumnsText.hour(hour.date)).font(look.text(16, weight: .medium)).foregroundColor(look.mute)
                    look.symbol(hour.condition, isDaylight: hour.isDaylight, date: hour.date, size: 23).frame(height: 28)
                    Text(verbatim: degrees(hour.temperature)).font(look.number(23))
                    Text(verbatim: WeatherColumnsText.falls(hour) ?? " ")
                        .font(look.text(15, weight: .medium)).minimumScaleFactor(0.9)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity)
            }
        }
    }
}

// MARK: Words

extension DayPart {
    var title: String {
        switch self {
        case .morning: String(localized: "Morning", bundle: .app, locale: .app)
        case .afternoon: String(localized: "Afternoon", bundle: .app, locale: .app)
        case .evening: String(localized: "Evening", bundle: .app, locale: .app)
        case .night: String(localized: "weather.night", defaultValue: "Night", bundle: .app, locale: .app)
        }
    }
}

enum WeatherColumnsText {
    /// "Partly cloudy, feels like 4°".
    static func now(_ reading: WeatherReading) -> String {
        guard let feelsLike = reading.feelsLike else { return reading.condition.title }
        return String(localized: "\(reading.condition.title), feels like \(degrees(feelsLike))", bundle: .app, locale: .app)
    }

    static func wind(_ value: Double, isGusts: Bool) -> String {
        let figure = unbroken(WeatherText.wind(value, locale: .app))
        return isGusts
            ? String(localized: "Gusts \(figure)", bundle: .app, locale: .app)
            : String(localized: "Wind \(figure)", bundle: .app, locale: .app)
    }

    /// A figure stays on one line with its unit.
    private static func unbroken(_ figure: String) -> String { figure.replacingOccurrences(of: " ", with: "\u{A0}") }

    /// "Sun".
    static func weekday(_ date: Date) -> String { capitalized(date.formatted(.appDateTime.weekday(.abbreviated))) }

    /// "Friday, 25 December"; without the weekday where the title says it.
    static func date(_ day: WeatherTimeline.Day) -> String {
        let style = Date.FormatStyle.appDateTime.day().month(.wide)
        return capitalized(day.date.formatted(day.index < 2 ? style.weekday(.wide) : style))
    }

    private static func capitalized(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    static func hour(_ date: Date) -> String { date.formatted(.appDateTime.hour(.defaultDigits(amPM: .narrow))) }

    /// "until 18:00" for the part underway, else the hours that are known: "18–24".
    static func span(_ period: WeatherPeriod, calendar: Calendar) -> String {
        let (start, end) = (period.forecast?.known.start ?? period.window.start, period.forecast?.known.end ?? period.window.end)
        if period.isUnderway { return String(localized: "until \(hourText(end, timeZone: calendar.timeZone))", bundle: .app, locale: .app) }
        let last = hour(end)
        // A day ends at 24 where hours are counted so.
        let isMidnight = calendar.startOfDay(for: end) == end && Int(last) != nil
        return "\(hour(start))–\(isMidnight ? "24" : last)"
    }

    /// "Rain until 23:00, 6.1 mm. Gusts 17 m/s."
    static func sky(_ forecast: WeatherPeriod.Forecast, hasFigures: Bool = true) -> String {
        var sentences = forecast.falls.map { fall in
            // A thunderstorm or hail is more than rain.
            let isAlone = forecast.falls.count == 1
            let words = spell(fall, name: isAlone ? forecast.condition.title : (fall.kind == .snow ? WeatherCondition.snow : .rain).title)
            return (hasFigures ? figure(fall.amount, fall.chance) : nil).map { "\(words), \($0)." } ?? "\(words)."
        }
        if sentences.isEmpty, forecast.condition != .unknown { sentences = ["\(forecast.condition.title)."] }
        switch forecast.wind {
        case .gusts(let value): sentences.append(wind(value, isGusts: true) + ".")
        case .speed(let value): sentences.append(wind(value, isGusts: false) + ".")
        case .unmeasured where forecast.condition != .windy: sentences.append("\(WeatherCondition.windy.title).")
        case .unmeasured, nil: break
        }
        return sentences.isEmpty ? "—" : sentences.joined(separator: " ")
    }

    private static func spell(_ fall: WeatherPeriod.Fall, name: String) -> String {
        switch (fall.start, fall.end) {
        case (nil, nil): name
        case (let start?, nil): String(localized: "\(name) from \(hourText(start))", bundle: .app, locale: .app)
        case (nil, let end?): String(localized: "\(name) until \(hourText(end))", bundle: .app, locale: .app)
        case (let start?, let end?): "\(name) \(hourText(start))–\(hourText(end))"
        }
    }

    private static func figure(_ amount: Double?, _ chance: Double?) -> String? {
        amount.map { unbroken(WeatherText.rain($0, locale: .app)) } ?? chance.map(DayLineText.percent)
    }

    /// An hour's amount, or its chance when nobody gives amounts.
    static func falls(_ hour: HourForecast) -> String? {
        guard hour.expected != nil else { return nil }
        if let amount = hour.precipitationAmount { return amount >= 0.1 ? WeatherText.rain(amount, locale: .app) : nil }
        return hour.precipitationChance.map(DayLineText.percent)
    }

    /// "Rain, 2.4 mm" of a day told by its summary.
    static func falls(_ day: DayForecast) -> String? {
        let name = (day.condition.precipitation == .snow ? WeatherCondition.snow : .rain).title
        if let amount = day.precipitationAmount, amount >= 0.1 { return "\(name), \(WeatherText.rain(amount, locale: .app))" }
        return day.precipitationChance.map { "\(DayLineText.chance(of: day.condition.precipitation ?? .rain)): \(DayLineText.percent($0))" }
    }
}
