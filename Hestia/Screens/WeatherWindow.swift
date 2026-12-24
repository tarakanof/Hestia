import HestiaKit
import SwiftUI

/// The Weather window over Home, opened from its weather (design note "Frame,
/// screen by screen", 6), in Frame's look in every theme.
struct WeatherWindow: View {
    @ObservedObject var weather: WeatherModel
    /// The instant drawn instead of the clock's, for tests with a fixed day.
    var fixedNow: Date?
    let close: () -> Void

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = fixedNow ?? context.date
            WeatherWindowContent(
                now: now,
                report: weather.shown(at: now),
                age: weather.age(at: now),
                isLoading: weather.isLoading,
                problems: weather.problemLines,
                calendar: .autoupdatingCurrent,
                close: close
            )
        }
    }
}

/// The window for given data, so previews and snapshots can feed it directly.
struct WeatherWindowContent: View {
    let now: Date
    let report: WeatherReport?
    let age: WeatherRefresh.Age?
    let isLoading: Bool
    let problems: [String]
    let calendar: Calendar
    let close: () -> Void

    var body: some View {
        ZStack {
            // Home stays in sight around the window, out of reach.
            Color.black.opacity(0.4).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 10) {
                if let report {
                    content(report)
                } else {
                    empty
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Frame.paper)
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .overlay(alignment: .topTrailing) { closeButton }
            .padding(12)
        }
        .foregroundColor(Frame.ink)
        .accessibilityAddTraits(.isModal)
    }

    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark")
                .font(.system(size: 20, weight: .semibold))
                .frame(width: 48, height: 48)
                .background(Frame.card, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Close"))
        .padding(14)
    }

    private var title: some View {
        let date = now.formatted(.appDateTime.weekday(.wide).day().month(.wide))
        return Text(verbatim: "\(String(localized: "Weather", bundle: .app, locale: .app)) · \(date)".uppercased())
            .font(Frame.caps(14))
            .tracking(1)
    }

    @ViewBuilder private func content(_ report: WeatherReport) -> some View {
        header(report)
        let periods = WeatherPeriod.upcoming(report, now: now, calendar: calendar)
        let hours = report.hours(from: now, count: 24)
        if hours.isEmpty {
            Text("No hourly forecast from this source.")
                .font(Frame.serif(22)).foregroundColor(Frame.mute)
        } else {
            HStack(spacing: 10) {
                ForEach(periods, id: \.start) { PeriodCard(period: $0) }
            }
            .fixedSize(horizontal: false, vertical: true)
            NextHours(hours: hours, now: now, calendar: calendar)
        }
        HStack(alignment: .top, spacing: 24) {
            days(report)
            today(report)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func header(_ report: WeatherReport) -> some View {
        HStack(spacing: 18) {
            Image(systemName: report.now.condition.symbol(daylight: report.now.isDaylight))
                .font(.system(size: 30))
                .frame(width: 62, height: 62)
                .background(Frame.card, in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                title
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(degrees(report.now.temperature)).font(Frame.serif(50))
                    Text(report.now.condition.title)
                        .font(Frame.text(20))
                        .foregroundColor(Frame.mute)
                }
                Text(summary(report))
                    .font(Frame.text(17, weight: .semibold))
                    .foregroundColor(Frame.mute)
            }
            .lineLimit(1)
        }
        // Clear of the close button.
        .padding(.trailing, 60)
    }

    /// "High 9° · Low 2° · Feels like 4°"
    private func summary(_ report: WeatherReport) -> String {
        var parts = [highLowText(today: report.today(now, calendar: calendar), feelsLike: nil)]
        if let feelsLike = report.now.feelsLike { parts.append(String(localized: "Feels like \(degrees(feelsLike))", bundle: .app, locale: .app)) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func days(_ report: WeatherReport) -> some View {
        let days = Array(report.days(from: now, calendar: calendar).prefix(6))
        return VStack(alignment: .leading, spacing: 0) {
            sectionLabel(String(localized: "Next days", bundle: .app, locale: .app)).padding(.bottom, 4)
            if let range = WeatherReport.temperatureRange(days) {
                ForEach(days, id: \.date) { day in
                    Rectangle().fill(Frame.hairline).frame(height: 1)
                    WindowDayRow(day: day, name: name(of: day.date), range: range)
                }
            } else {
                Text("No daily forecast from this source.")
                    .font(Frame.serif(20)).foregroundColor(Frame.mute)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func name(of day: Date) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return String(localized: "Today", bundle: .app, locale: .app) }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(day, inSameDayAs: tomorrow) {
            return String(localized: "Tomorrow", bundle: .app, locale: .app)
        }
        let name = day.formatted(.appDateTime.weekday(.wide))
        // Russian writes weekdays in lower case; this one starts its row.
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    private func today(_ report: WeatherReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel(String(localized: "Today", bundle: .app, locale: .app))
            if let outlook = RainOutlook.today(report, now: now, calendar: calendar) {
                RainTodayCard(outlook: outlook)
            }
            Spacer(minLength: 0)
            WeatherAgeMark(age: age, size: 13, always: true)
            WeatherAttributionView(report: report, showsLegalLink: true)
        }
        .frame(width: 230, alignment: .topLeading)
    }

    @ViewBuilder private var empty: some View {
        title
        Text("Weather").font(Frame.serif(52))
        FrameRule()
        if isLoading {
            HStack(spacing: 12) {
                ProgressView()
                Text("Fetching the weather…").font(Frame.serif(28))
            }
        } else {
            if problems.isEmpty {
                Text("No weather yet.").font(Frame.serif(28))
            }
            ForEach(problems, id: \.self) { line in
                Text(line).font(Frame.serif(28))
            }
            Text("Choose where the weather comes from in Settings › Weather.")
                .font(Frame.text(18, weight: .regular)).foregroundColor(Frame.mute)
        }
    }

    private func sectionLabel(_ label: String) -> some View {
        Text(label.uppercased()).font(Frame.caps(13)).tracking(1).foregroundColor(Frame.mute)
    }
}

private func percent(_ chance: Double) -> String { "\(Int((chance * 100).rounded()))%" }

private func millimetres(_ amount: Double) -> String {
    WeatherText.rain(amount, locale: .app)
}

/// Its own key: "Dry" alone is also a climate mode, another word in Russian.
private var dryWord: String {
    String(localized: "weather.dry", defaultValue: "Dry", bundle: .app, locale: .app)
}

extension Precipitation {
    fileprivate var word: String {
        self == .snow ? String(localized: "Snow", bundle: .app, locale: .app) : String(localized: "Rain", bundle: .app, locale: .app)
    }
}

/// "THIS AFTERNOON": symbol, temperatures, sky, and "Dry" or how likely and
/// how much it rains.
private struct PeriodCard: View {
    let period: WeatherPeriod

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .font(Frame.caps(12))
                .tracking(0.5)
                .foregroundColor(Frame.mute)
                .minimumScaleFactor(0.7)
            if let forecast = period.forecast {
                Image(systemName: forecast.condition.symbol(daylight: forecast.isDaylight))
                    .font(.system(size: 26))
                    .foregroundColor(forecast.condition.precipitation != nil ? Frame.rain : Frame.ink)
                    .frame(height: 32)
                Text(WeatherText.range(forecast.low, forecast.high, locale: .app))
                    .font(Frame.number(32))
                Text(forecast.condition.title)
                    .font(Frame.text(15))
                    .minimumScaleFactor(0.7)
                rain(forecast.rain)
                    .font(Frame.text(13))
                    .minimumScaleFactor(0.7)
            } else {
                Text(verbatim: "—").font(Frame.number(32)).foregroundColor(Frame.mute)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Frame.card, in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder private func rain(_ outlook: RainOutlook) -> some View {
        switch outlook {
        case .dry:
            Text(dryWord).foregroundColor(Frame.mute)
        case .wet(let kind, let chance, let amount):
            let parts = [chance.map(percent), amount.map(millimetres)].compactMap { $0 }
            Text(parts.isEmpty ? kind.word : parts.joined(separator: " · ")).foregroundColor(Frame.rain)
        }
    }

    private var label: String {
        switch period.part {
        case .morning:
            period.isTomorrow ? String(localized: "Tomorrow morning", bundle: .app, locale: .app) : String(localized: "This morning", bundle: .app, locale: .app)
        case .afternoon:
            period.isTomorrow ? String(localized: "Tomorrow afternoon", bundle: .app, locale: .app) : String(localized: "This afternoon", bundle: .app, locale: .app)
        case .evening: String(localized: "Evening", bundle: .app, locale: .app)
        case .night: String(localized: "Overnight", bundle: .app, locale: .app)
        }
    }
}

/// The next 24 hours side by side, a rule where the day changes, over the
/// temperature line and the rain bars.
private struct NextHours: View {
    let hours: [HourForecast]
    let now: Date
    let calendar: Calendar

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("NEXT 24 HOURS").font(Frame.caps(13)).tracking(1).foregroundColor(Frame.mute)
            HStack(spacing: 0) {
                ForEach(Array(hours.enumerated()), id: \.element.date) { index, hour in
                    column(hour, index: index)
                }
            }
            HourChart(hours: hours).frame(height: 32)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Frame.card, in: RoundedRectangle(cornerRadius: 16))
    }

    private func column(_ hour: HourForecast, index: Int) -> some View {
        let newDay = index > 0 && !calendar.isDate(hour.date, inSameDayAs: hours[index - 1].date)
        let wet = hour.expected != nil
        let underway = hour.isUnderway(at: now)
        let time = underway ? String(localized: "Now", bundle: .app, locale: .app)
            : newDay ? hour.date.formatted(.appDateTime.weekday(.abbreviated))
            : hour.date.formatted(.appDateTime.hour(.defaultDigits(amPM: .narrow)))
        return VStack(spacing: 3) {
            Text(time.uppercased())
                .font(Frame.caps(11))
                .foregroundColor(underway || newDay ? Frame.ink : Frame.mute)
            Image(systemName: hour.condition.symbol(daylight: hour.isDaylight))
                .font(.system(size: 17))
                .foregroundColor(wet ? Frame.rain : Frame.ink)
                .frame(height: 22)
            Text(degrees(hour.temperature)).font(Frame.number(20))
            // "100%" is wider than a column and may use its neighbours' margins.
            Text(verbatim: wet ? hour.precipitationChance.map(percent) ?? " " : " ")
                .font(Frame.text(10, weight: .bold))
                .foregroundColor(Frame.rain)
                .fixedSize()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .leading) {
            if newDay { Rectangle().fill(Frame.hairline).frame(width: 1) }
        }
    }
}

private struct HourChart: View {
    let hours: [HourForecast]

    var body: some View {
        let curve = WeatherChart.temperatureCurve(hours)
        let bars = WeatherChart.rainBars(hours)
        GeometryReader { geometry in
            let width = geometry.size.width / CGFloat(max(hours.count, 1))
            let height = geometry.size.height
            // Each value sits under the middle of its column; the line keeps
            // clear of the edges.
            let points = curve.enumerated().map { index, value in
                CGPoint(x: (CGFloat(index) + 0.5) * width, y: 3 + (1 - value) * (height - 6))
            }
            ZStack(alignment: .bottomLeading) {
                Path { path in
                    guard let first = points.first, let last = points.last else { return }
                    path.move(to: CGPoint(x: first.x, y: height))
                    points.forEach { path.addLine(to: $0) }
                    path.addLine(to: CGPoint(x: last.x, y: height))
                }
                .fill(Frame.warm.opacity(0.12))
                ForEach(Array(bars.enumerated()), id: \.offset) { index, value in
                    if value > 0 {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Frame.rain.opacity(0.3))
                            .frame(width: width * 0.45, height: max(height * value, 5))
                            .offset(x: (CGFloat(index) + 0.275) * width)
                    }
                }
                Path { path in
                    guard let first = points.first else { return }
                    path.move(to: first)
                    points.dropFirst().forEach { path.addLine(to: $0) }
                }
                .stroke(Frame.warm, lineWidth: 2)
            }
        }
        .accessibilityHidden(true)
    }
}

/// One of the next days: name, symbol, low, a bar on the shown days' scale, high.
private struct WindowDayRow: View {
    let day: DayForecast
    let name: String
    let range: ClosedRange<Double>

    var body: some View {
        HStack(spacing: 12) {
            Text(name)
                .font(Frame.text(17))
                .minimumScaleFactor(0.7)
                .frame(width: 120, alignment: .leading)
            Image(systemName: day.condition.symbol())
                .font(.system(size: 19))
                .foregroundColor(day.condition.precipitation != nil ? Frame.rain : Frame.ink)
                .frame(width: 30)
            Text(day.low.map(degrees) ?? "")
                .font(Frame.number(19)).foregroundColor(Frame.mute)
                .frame(width: 40, alignment: .trailing)
            TemperatureBar(low: day.low ?? day.high, high: day.high, range: range)
            Text(degrees(day.high))
                .font(Frame.number(19))
                .frame(width: 40, alignment: .trailing)
        }
        .lineLimit(1)
        // A crowded window must not shrink one row's name and not another's.
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 5)
    }
}

/// "RAIN TODAY 2.4 mm".
private struct RainTodayCard: View {
    let outlook: RainOutlook

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased()).font(Frame.caps(12)).foregroundColor(Frame.mute)
            Text(value).font(Frame.text(26)).minimumScaleFactor(0.6)
        }
        .lineLimit(1)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Frame.card, in: RoundedRectangle(cornerRadius: 16))
    }

    private var label: String {
        if case .wet(.snow, _, _) = outlook { return String(localized: "Snow today", bundle: .app, locale: .app) }
        return String(localized: "Rain today", bundle: .app, locale: .app)
    }

    private var value: String {
        switch outlook {
        case .dry: dryWord
        case .wet(let kind, let chance, let amount):
            amount.map(millimetres) ?? chance.map(percent) ?? kind.word
        }
    }
}

#Preview("Weather window") {
    WeatherWindowContent(
        now: .now, report: SampleWeather.report(now: .now), age: .fresh, isLoading: false,
        problems: [], calendar: .autoupdatingCurrent, close: {}
    )
}
