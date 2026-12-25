import HestiaKit
import SwiftUI

// Official warnings (#155): the sign on Home and on a day, the strip and the
// sheet of the weather screens. A weather screen places `WarningStrip`;
// `WeatherScreenContent` shows the sheet over any of them.

extension WeatherWarning.Level {
    /// The same in every theme: they mean the same to everyone.
    var color: Color {
        switch self {
        case .yellow: HeaderColor(0xF2C230).color
        case .orange: HeaderColor(0xF08A24).color
        case .red: HeaderColor(0xD7372B).color
        }
    }

    var title: String {
        switch self {
        case .yellow: String(localized: "Yellow level", bundle: .app, locale: .app)
        case .orange: String(localized: "Orange level", bundle: .app, locale: .app)
        case .red: String(localized: "Red level", bundle: .app, locale: .app)
        }
    }
}

/// A triangle in the level's colour with an exclamation mark.
struct WarningSign: View {
    let level: WeatherWarning.Level
    var size: CGFloat = 26

    var body: some View {
        ZStack {
            Triangle().fill(level.color)
            Triangle().stroke(level.color, style: StrokeStyle(lineWidth: size * 0.115, lineJoin: .round))
            Mark().stroke(level == .red ? .white : HeaderColor(0x1D1B18).color, style: StrokeStyle(lineWidth: size * 0.1, lineCap: .round))
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel(Text("Weather warning"))
        .accessibilityValue(Text(verbatim: level.title))
    }

    private struct Triangle: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.addLines([(0.5, 0.135), (0.923, 0.865), (0.077, 0.865)].map { CGPoint(x: rect.width * $0.0, y: rect.height * $0.1) })
            path.closeSubpath()
            return path
        }
    }

    private struct Mark: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            for (top, bottom) in [(0.38, 0.6), (0.755, 0.76)] {
                path.move(to: CGPoint(x: rect.width / 2, y: rect.height * top))
                path.addLine(to: CGPoint(x: rect.width / 2, y: rect.height * bottom))
            }
            return path
        }
    }
}

/// One line a tap opens the sheet from: the worst warning, its hours, and how
/// many more there are.
struct WarningStrip: View {
    nonisolated static let height: CGFloat = 54

    @Environment(\.weatherLook) private var look
    let warning: WeatherWarning
    /// The next worst, and how many there are besides `warning`.
    var others: [WeatherWarning] = []
    let when: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            // Its kind and hours are never cut: the hint goes first, then they take
            // a line each.
            ViewThatFits(in: .horizontal) {
                line(19, hint: true)
                line(19, hint: false)
                line(16, hint: false)
                line(16, hint: false, isStacked: true).minimumScaleFactor(0.7)
            }
            .lineLimit(1)
            .padding(.horizontal, look.isRuled ? 24 : 18)
            .frame(maxWidth: .infinity, minHeight: Self.height, maxHeight: Self.height)
            .background { back }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundColor(look.ink)
    }

    private func line(_ size: CGFloat, hint: Bool, isStacked: Bool = false) -> some View {
        let words = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 1)) : AnyLayout(HStackLayout(spacing: 14))
        return HStack(spacing: 14) {
            WarningSign(level: warning.level, size: 30)
            words {
                Text(verbatim: WarningText.kind(warning.kind)).font(look.text(size))
                Text(verbatim: when).font(look.text(size, weight: .medium))
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                if let next = others.first {
                    WarningSign(level: next.level, size: 20)
                    if hint { Text("\(others.count) more") } else { Text(verbatim: "+\(others.count)") }
                } else if hint {
                    Text("What to do")
                }
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).accessibilityHidden(true)
            }
            .font(look.text(16))
        }
    }

    @ViewBuilder private var back: some View {
        if look.isRuled {
            Rectangle().fill(look.page)
                .overlay(Rectangle().strokeBorder(look.ink, lineWidth: 1))
                .overlay(alignment: .leading) { Rectangle().fill(warning.level.color).frame(width: 10) }
        } else {
            let shape = RoundedRectangle(cornerRadius: min(look.radius, 27))
            shape.fill(look.theme == .dial ? look.card : look.page).overlay(shape.fill(warning.level.color.opacity(0.28)))
        }
    }
}

/// Every warning in full, over the weather screen: how bad, when, what to
/// expect and do in the service's own words, who says so, and the credit
/// MeteoAlarm's terms ask for (ADR 0010).
struct WarningSheet: View {
    @Environment(\.weatherLook) private var look
    let warnings: [WeatherWarning]
    let now: Date
    let calendar: Calendar
    let close: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea().onTapGesture(perform: close)
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Weather warnings").font(look.serif(30)).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 12)
                    Button(action: close) {
                        Image(systemName: "xmark")
                            .font(.system(size: 19, weight: .semibold))
                            .frame(width: 50, height: 50)
                            .background(look.theme == .dial ? look.button : look.card, in: Circle())
                            .overlay(Circle().strokeBorder(look.ink, lineWidth: look.isRuled ? 1 : 0))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Close"))
                }
                .padding(.bottom, 14)
                ViewThatFits(in: .vertical) {
                    list
                    ScrollView { list }
                }
            }
            .padding(.horizontal, 30)
            .padding(.top, 22)
            .padding(.bottom, 24)
            .foregroundColor(look.ink)
            .background(look.theme == .dial ? look.card : look.page, in: RoundedRectangle(cornerRadius: look.isRuled ? 0 : look.radius + 6))
            .frame(maxWidth: 740)
            .padding(24)
        }
        .accessibilityAddTraits(.isModal)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(warnings) { warning in
                rule
                WarningDetail(warning: warning, now: now, calendar: calendar).padding(.vertical, 18)
            }
            rule
            Text(verbatim: WarningText.credit)
                .font(look.text(15, weight: .medium))
                .foregroundColor(look.mute)
                .padding(.top, 14)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var rule: some View { Rectangle().fill(look.hairline).frame(height: 1) }
}

private struct WarningDetail: View {
    @Environment(\.weatherLook) private var look
    let warning: WeatherWarning
    let now: Date
    let calendar: Calendar

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            WarningSign(level: warning.level, size: 46)
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: WarningText.kind(warning.kind)).font(look.heading(24))
                HStack(spacing: 9) {
                    HStack(spacing: 5) {
                        ForEach(WeatherWarning.Level.allCases, id: \.self) { level in
                            Capsule().fill(level <= warning.level ? warning.level.color : look.ink.opacity(0.15)).frame(width: 26, height: 9)
                        }
                    }
                    .accessibilityHidden(true)
                    (Text(verbatim: warning.level.title).font(look.text(18))
                        + Text(verbatim: "  \(WarningText.when(warning, now: now, calendar: calendar))").font(look.text(18, weight: .medium)))
                }
                if let text = warning.text(inRussian: WarningText.isRussian) {
                    if let expect = text.description { Text(verbatim: expect).font(look.text(18, weight: .medium)) }
                    if let act = text.instruction {
                        (Text("What to do").font(look.text(18)) + Text(verbatim: ". \(act)").font(look.text(18, weight: .medium)))
                    }
                    Text(verbatim: WarningText.source(warning, text)).font(look.text(15, weight: .medium)).foregroundColor(look.mute)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

enum WarningText {
    static var isRussian: Bool { Locale.app.language.languageCode == .russian }

    static func kind(_ kind: WeatherWarning.Kind) -> String {
        switch kind {
        case .wind: String(localized: "warning.wind", defaultValue: "Strong wind", bundle: .app, locale: .app)
        case .snowIce: String(localized: "warning.snowIce", defaultValue: "Snow and ice", bundle: .app, locale: .app)
        case .thunderstorm: String(localized: "warning.thunderstorm", defaultValue: "Thunderstorms", bundle: .app, locale: .app)
        case .fog: String(localized: "warning.fog", defaultValue: "Fog", bundle: .app, locale: .app)
        case .highTemperature: String(localized: "warning.highTemperature", defaultValue: "High temperature", bundle: .app, locale: .app)
        case .lowTemperature: String(localized: "warning.lowTemperature", defaultValue: "Low temperature", bundle: .app, locale: .app)
        case .coast: String(localized: "warning.coast", defaultValue: "Danger on the coast", bundle: .app, locale: .app)
        case .forestFire: String(localized: "warning.forestFire", defaultValue: "Forest fire danger", bundle: .app, locale: .app)
        case .avalanche: String(localized: "warning.avalanche", defaultValue: "Avalanches", bundle: .app, locale: .app)
        case .rain: String(localized: "warning.rain", defaultValue: "Heavy rain", bundle: .app, locale: .app)
        case .flood: String(localized: "warning.flood", defaultValue: "Flooding", bundle: .app, locale: .app)
        case .rainFlood: String(localized: "warning.rainFlood", defaultValue: "Flooding from rain", bundle: .app, locale: .app)
        case .sea: String(localized: "warning.sea", defaultValue: "Danger at sea", bundle: .app, locale: .app)
        case .drought: String(localized: "warning.drought", defaultValue: "Drought", bundle: .app, locale: .app)
        }
    }

    /// "Today, 17:00–23:00", "Until midnight", "Tomorrow, 17:00 – 27 December, 18:00".
    /// Beside another day than today, `besideAnotherDay`: "Today, until midnight".
    static func when(_ warning: WeatherWarning, now: Date, calendar: Calendar, besideAnotherDay: Bool = false) -> String {
        let (start, end) = (warning.onset, warning.end)
        let isToMidnight = calendar.startOfDay(for: end) == end
        // Midnight ends the day before it.
        let last = isToMidnight ? end.addingTimeInterval(-60) : end
        if start <= now {
            if calendar.isDate(last, inSameDayAs: now) {
                guard besideAnotherDay else { return isToMidnight ? untilMidnight : until(end, calendar) }
                return isToMidnight
                    ? String(localized: "Today, until midnight", bundle: .app, locale: .app)
                    : String(localized: "Today, until \(hour(end, calendar))", bundle: .app, locale: .app)
            }
            let date = date(last)
            return isToMidnight
                ? String(localized: "Until the end of \(date)", bundle: .app, locale: .app)
                : String(localized: "Until \(date), \(hour(end, calendar))", bundle: .app, locale: .app)
        }
        let name = DayLineText.day(start, now: now, calendar: calendar)
        guard calendar.isDate(start, inSameDayAs: last) else { return "\(name), \(hour(start, calendar)) – \(date(end)), \(hour(end, calendar))" }
        if isToMidnight, calendar.startOfDay(for: start) == start {
            return String(localized: "\(name), all day", bundle: .app, locale: .app)
        }
        return "\(name), \(hour(start, calendar))–\(hour(end, calendar))"
    }

    /// The hours it takes of one day, which the screen names: "17:00–23:00",
    /// "From 17:00", "Until 18:00", "All day".
    static func hours(_ warning: WeatherWarning, on day: Date, now: Date, calendar: Calendar) -> String {
        guard let window = calendar.dateInterval(of: .day, for: day) else { return when(warning, now: now, calendar: calendar) }
        let starts = warning.onset > max(window.start, now), ends = warning.end < window.end
        switch (starts, ends) {
        case (true, true): return "\(hour(warning.onset, calendar))–\(hour(warning.end, calendar))"
        case (true, false): return String(localized: "From \(hour(warning.onset, calendar))", bundle: .app, locale: .app)
        case (false, true): return until(warning.end, calendar)
        case (false, false): return window.contains(now) ? untilMidnight : String(localized: "All day", bundle: .app, locale: .app)
        }
    }

    private static var untilMidnight: String { String(localized: "Until midnight", bundle: .app, locale: .app) }

    private static func until(_ date: Date, _ calendar: Calendar) -> String {
        String(localized: "Until \(hour(date, calendar))", bundle: .app, locale: .app)
    }

    private static func hour(_ date: Date, _ calendar: Calendar) -> String { hourText(date, timeZone: calendar.timeZone) }

    private static func date(_ date: Date) -> String { date.formatted(.appDateTime.day().month(.wide)) }

    /// Its own headline, who issued it and when.
    static func source(_ warning: WeatherWarning, _ text: WeatherWarning.Text) -> String {
        let issued = "\(date(warning.issued)), \(hourText(warning.issued))"
        let who = String(localized: "\(text.sender), issued \(issued).", bundle: .app, locale: .app)
        // In Russian the words above are the service's, in Serbian.
        let whose = isRussian && text.isSerbian ? String(localized: "In Serbian, as issued.", bundle: .app, locale: .app) : nil
        let quotes = isRussian ? ("«", "»") : ("“", "”")
        return [text.headline.map { "\(quotes.0)\($0)\(quotes.1)." }, who, whose].compactMap { $0 }.joined(separator: " ")
    }

    /// What MeteoAlarm's terms ask for: the source, the address and the disclaimer.
    static var credit: String {
        String(localized: "Through EUMETNET – MeteoAlarm. Time delays between Hestia and www.meteoalarm.org are possible. For the most up-to-date awareness information as published by the participating National Meteorological and Hydrological Services, please refer to www.meteoalarm.org.", bundle: .app, locale: .app)
    }

    static func choice(_ choice: WarningChoice) -> String {
        switch choice {
        case .all: String(localized: "All levels", bundle: .app, locale: .app)
        case .orangeAndRed: String(localized: "Orange and red", bundle: .app, locale: .app)
        case .off: String(localized: "Off", bundle: .app, locale: .app)
        }
    }

    static func area(_ area: WarningArea) -> String {
        switch area {
        case .banat: String(localized: "Banat", bundle: .app, locale: .app)
        case .backa: String(localized: "Bačka", bundle: .app, locale: .app)
        case .belgrade: String(localized: "Belgrade", bundle: .app, locale: .app)
        case .east: String(localized: "Eastern Serbia", bundle: .app, locale: .app)
        case .southEast: String(localized: "Southeastern Serbia", bundle: .app, locale: .app)
        case .southWest: String(localized: "Southwestern Serbia", bundle: .app, locale: .app)
        case .kosovo: String(localized: "Kosovo and Metohija", bundle: .app, locale: .app)
        case .pomoravlje: String(localized: "Pomoravlje", bundle: .app, locale: .app)
        case .srem: String(localized: "Srem", bundle: .app, locale: .app)
        case .sumadija: String(localized: "Šumadija", bundle: .app, locale: .app)
        case .west: String(localized: "Western Serbia", bundle: .app, locale: .app)
        }
    }
}

/// Where warnings fall on a weather screen's days and hours.
enum WarningDays {
    struct Band: Equatable {
        let hours: DateInterval
        let level: WeatherWarning.Level
    }

    /// What Columns' strip says: the open day's worst warning and its hours of that
    /// day, or else the worst there is with its day. The others are all counted,
    /// so none is left out for being on another day, or on one without a column.
    struct Strip: Equatable {
        let warning: WeatherWarning
        let others: [WeatherWarning]
        let when: String

        init?(_ warnings: [WeatherWarning], on day: Date, now: Date, calendar: Calendar) {
            let ofDay = warnings.on(day, now: now, calendar: calendar).first
            guard let shown = ofDay ?? warnings.first else { return nil }
            warning = shown
            others = warnings.filter { $0.id != shown.id }
            when = ofDay == nil
                ? WarningText.when(shown, now: now, calendar: calendar, besideAnotherDay: !calendar.isDate(day, inSameDayAs: now))
                : WarningText.hours(shown, on: day, now: now, calendar: calendar)
        }
    }

    /// By the day's index, the worst level it has.
    static func levels(_ warnings: [WeatherWarning], timeline: WeatherTimeline, calendar: Calendar) -> [Int: WeatherWarning.Level] {
        guard !warnings.isEmpty else { return [:] }
        return timeline.days.reduce(into: [:]) { $0[$1.index] = warnings.on($1.date, now: timeline.now, calendar: calendar).first?.level }
    }

    /// Their hours in `window`, one after another: where some overlap, the worst.
    static func bands(_ warnings: [WeatherWarning], in window: DateInterval) -> [Band] {
        let all = warnings.compactMap { warning in warning.span(in: window).map { Band(hours: $0, level: warning.level) } }
        let edges = Set(all.flatMap { [$0.hours.start, $0.hours.end] }).sorted()
        return zip(edges, edges.dropFirst()).reduce(into: []) { bands, edge in
            let (start, end) = edge
            guard let level = all.filter({ $0.hours.start <= start && end <= $0.hours.end }).map(\.level).max() else { return }
            if let last = bands.last, last.level == level, last.hours.end == start {
                bands[bands.count - 1] = Band(hours: DateInterval(start: last.hours.start, end: end), level: level)
            } else {
                bands.append(Band(hours: DateInterval(start: start, end: end), level: level))
            }
        }
    }
}

/// On Paper's and Dial's Home, on the line of the figures beside it.
struct HomeWarningSign: View {
    let level: WeatherWarning.Level

    var body: some View {
        WarningSign(level: level, size: 32).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
    }
}
