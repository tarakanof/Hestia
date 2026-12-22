import HestiaKit
import SafariServices
import SwiftUI

/// Frame colours for weather (design note "Look and themes").
extension Frame {
    static let rain = Color(red: 0.243, green: 0.435, blue: 0.961)  // #3E6FF5
    static let rainFill = Color(red: 0.863, green: 0.902, blue: 0.984)  // #DCE6FB
    static let hairline = Color(red: 0.863, green: 0.835, blue: 0.784)  // #DCD5C8
    static let cold = Color(red: 0.357, green: 0.553, blue: 0.937)  // #5B8DEF
    static let warm = Color(red: 0.933, green: 0.604, blue: 0.302)  // #EE9A4D
    /// The same two, deep enough for a number on paper.
    static let coldNumber = Color(red: 0.180, green: 0.373, blue: 0.722)  // #2E5FB8
    static let warmNumber = Color(red: 0.753, green: 0.373, blue: 0.078)  // #C05F14
}

extension WeatherCondition {
    func symbol(daylight: Bool? = nil) -> String {
        let night = daylight == false
        switch self {
        case .clear: return night ? "moon.stars" : "sun.max"
        case .partlyCloudy: return night ? "cloud.moon" : "cloud.sun"
        case .cloudy, .unknown: return "cloud"
        case .fog: return "cloud.fog"
        case .windy: return "wind"
        case .lightning: return "cloud.bolt"
        case .drizzle: return "cloud.drizzle"
        case .rain: return "cloud.rain"
        case .heavyRain: return "cloud.heavyrain"
        case .thunderstorm: return "cloud.bolt.rain"
        case .snow: return "cloud.snow"
        case .sleet: return "cloud.sleet"
        case .hail: return "cloud.hail"
        }
    }

    var title: String {
        switch self {
        case .clear: String(localized: "Clear", bundle: .app, locale: .app)
        case .partlyCloudy: String(localized: "Partly cloudy", bundle: .app, locale: .app)
        case .cloudy: String(localized: "Cloudy", bundle: .app, locale: .app)
        case .fog: String(localized: "Fog", bundle: .app, locale: .app)
        case .windy: String(localized: "Windy", bundle: .app, locale: .app)
        case .lightning: String(localized: "Lightning", bundle: .app, locale: .app)
        case .drizzle: String(localized: "Drizzle", bundle: .app, locale: .app)
        case .rain: String(localized: "Rain", bundle: .app, locale: .app)
        case .heavyRain: String(localized: "Heavy rain", bundle: .app, locale: .app)
        case .thunderstorm: String(localized: "Thunderstorm", bundle: .app, locale: .app)
        case .snow: String(localized: "Snow", bundle: .app, locale: .app)
        case .sleet: String(localized: "Sleet", bundle: .app, locale: .app)
        case .hail: String(localized: "Hail", bundle: .app, locale: .app)
        case .unknown: "—"
        }
    }
}

/// Degrees in the region's unit.
func degrees(_ celsius: Double) -> String {
    WeatherText.temperature(celsius, locale: .app)
}

func hourText(_ date: Date) -> String {
    date.formatted(.appDateTime.hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits))
}

extension WeatherNote {
    /// "Coat." and "Rain from 18:00.", each on its own line.
    var lines: [String] {
        var lines: [String] = []
        switch wear {
        case .warmCoat: lines.append(String(localized: "Warm coat.", bundle: .app, locale: .app))
        case .coat: lines.append(String(localized: "Coat.", bundle: .app, locale: .app))
        case .jacket: lines.append(String(localized: "Jacket.", bundle: .app, locale: .app))
        case nil: break
        }
        // Whole sentences: Russian can't be built from a word and a time.
        switch sky {
        case .from(let kind, let date):
            let time = hourText(date)
            lines.append(kind == .snow ? String(localized: "Snow from \(time).", bundle: .app, locale: .app) : String(localized: "Rain from \(time).", bundle: .app, locale: .app))
        case .until(let kind, let date):
            let time = hourText(date)
            lines.append(kind == .snow ? String(localized: "Snow until \(time).", bundle: .app, locale: .app) : String(localized: "Rain until \(time).", bundle: .app, locale: .app))
        case .continues(let kind):
            lines.append(kind == .snow ? String(localized: "Snow for hours.", bundle: .app, locale: .app) : String(localized: "Rain for hours.", bundle: .app, locale: .app))
        case .dry: lines.append(String(localized: "No rain ahead.", bundle: .app, locale: .app))
        case nil: break
        }
        return lines
    }
}

/// The serif note, right-aligned: "Coat." in italic over "Rain from 18:00.".
struct WeatherNoteView: View {
    let note: WeatherNote
    var size: CGFloat = 46
    var alignment: HorizontalAlignment = .trailing

    var body: some View {
        let lines = note.lines
        VStack(alignment: alignment, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                Text(line)
                    .font(index == 0 && lines.count > 1 ? Frame.serif(size).italic() : Frame.serif(size))
                    // Beside Home's hours, a long line takes a second one.
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
            }
        }
        .multilineTextAlignment(alignment == .leading ? .leading : .trailing)
    }
}

/// "PARTLY CLOUDY" with its symbol.
struct ConditionLabel: View {
    let condition: WeatherCondition
    var daylight: Bool?
    var size: CGFloat = 18

    var body: some View {
        HStack(spacing: size * 0.4) {
            Image(systemName: condition.symbol(daylight: daylight))
            Text(condition.title.uppercased()).tracking(size * 0.06)
        }
        .font(Frame.caps(size))
    }
}

/// "High 9° · Low 2° · Feels 4°"
func highLowText(today: DayForecast?, feelsLike: Double?) -> String {
    var parts: [String] = []
    if let today {
        parts.append(String(localized: "High \(degrees(today.high))", bundle: .app, locale: .app))
        if let low = today.low { parts.append(String(localized: "Low \(degrees(low))", bundle: .app, locale: .app)) }
    }
    if let feelsLike { parts.append(String(localized: "Feels \(degrees(feelsLike))", bundle: .app, locale: .app)) }
    return parts.joined(separator: " · ")
}

/// "Updated 45 min ago", shown once the weather is stale.
struct WeatherAgeMark: View {
    let age: WeatherRefresh.Age?
    var size: CGFloat = 14
    /// Also say "Updated just now" while fresh (the Weather window).
    var always = false
    /// Paper and Dial set their own type and colour.
    var font: Font?
    var tint = Frame.mute

    var body: some View {
        if let text {
            Label(text, systemImage: "arrow.clockwise")
                .font(font ?? Frame.caps(size))
                .foregroundColor(tint)
        }
    }

    private var text: String? {
        switch age {
        case .fresh: always ? String(localized: "Updated just now", bundle: .app, locale: .app) : nil
        case .minutes(let n): String(localized: "Updated \(n) min ago", bundle: .app, locale: .app)
        case .hours(let n): n == 1 ? String(localized: "Updated 1 hour ago", bundle: .app, locale: .app) : String(localized: "Updated \(n) hours ago", bundle: .app, locale: .app)
        case .days(let n): n == 1 ? String(localized: "Updated 1 day ago", bundle: .app, locale: .app) : String(localized: "Updated \(n) days ago", bundle: .app, locale: .app)
        case nil: nil
        }
    }
}

/// The source's credit. Apple Weather's mark is required wherever its data
/// shows; its legal link goes on the Weather window.
struct WeatherAttributionView: View {
    let report: WeatherReport
    var showsLegalLink = false
    /// For a dark theme: the mark made for dark backgrounds, and a light-on-dark tint.
    var tint = Frame.mute
    var onDark = false
    /// The text credit's size: smaller in Home's header (#94).
    var size: CGFloat = 12
    @State private var showsLegal = false

    var body: some View {
        HStack(spacing: 10) {
            if report.provider == .apple {
                appleMark
                if showsLegalLink, report.attribution?.legalPage != nil {
                    Button("Other data sources") { showsLegal = true }
                        .font(Frame.text(13, weight: .medium))
                        .foregroundColor(tint)
                        .underline()
                }
            } else if let text = report.attribution?.text {
                Text(text).font(Frame.text(size, weight: .regular)).foregroundColor(tint).lineLimit(1)
            }
        }
        .sheet(isPresented: $showsLegal) {
            if let url = report.attribution?.legalPage { LegalPage(url: url) }
        }
    }

    @ViewBuilder private var appleMark: some View {
        let fallback = Text(verbatim: "\u{F8FF} Weather").font(Frame.text(14, weight: .semibold)).foregroundColor(tint)
        if let url = onDark ? report.attribution?.markDark : report.attribution?.markLight {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFit().frame(height: 14)
                } else {
                    fallback
                }
            }
            .accessibilityLabel("Apple Weather")
        } else {
            fallback
        }
    }
}

/// Apple Weather's legal attribution page, inside Hestia.
private struct LegalPage: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewControllerHost {
        SFSafariViewControllerHost(url: url)
    }

    func updateUIViewController(_ controller: SFSafariViewControllerHost, context: Context) {}
}

final class SFSafariViewControllerHost: SFSafariViewController {
    init(url: URL) {
        let configuration = SFSafariViewController.Configuration()
        configuration.entersReaderIfAvailable = false
        super.init(url: url, configuration: configuration)
        dismissButtonStyle = .close
    }
}

/// Hours side by side: time, symbol, temperature; rain hours shaded.
struct HourlyStrip: View {
    let hours: [HourForecast]
    var width: CGFloat = 64
    var showsChance = false
    /// Text and symbol sizes grow by this.
    var scale: CGFloat = 1

    var body: some View {
        HStack(spacing: 4) {
            ForEach(hours, id: \.date) { hour in
                let wet = hour.precipitation != nil
                VStack(spacing: 4 * scale) {
                    // "06:00 PM" stays on its line.
                    Text(hourText(hour.date)).font(Frame.caps(12 * scale)).lineLimit(1).minimumScaleFactor(0.7)
                    Image(systemName: hour.condition.symbol(daylight: hour.isDaylight))
                        .font(.system(size: 20 * scale))
                        .foregroundColor(wet ? Frame.rain : Frame.ink)
                        .frame(height: 24 * scale)
                    Text(degrees(hour.temperature)).font(Frame.caps(15 * scale))
                    if showsChance {
                        Text(verbatim: hour.precipitationChance.map { "\(Int(($0 * 100).rounded()))%" } ?? " ")
                            .font(Frame.text(12 * scale, weight: .semibold))
                            .foregroundColor(wet ? Frame.rain : Frame.mute)
                    }
                }
                .padding(.vertical, 5 * scale)
                .frame(width: width)
                .background(wet ? Frame.rainFill : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }
}

/// One day: name, symbol, low, a bar on the week's scale, high.
struct DayBarRow: View {
    let day: DayForecast
    let range: ClosedRange<Double>
    let isToday: Bool
    var size: CGFloat = 16
    var showsChance = false

    var body: some View {
        HStack(spacing: 12) {
            Text(isToday ? String(localized: "Today", bundle: .app, locale: .app) : day.date.formatted(.appDateTime.weekday(.abbreviated)))
                .font(Frame.text(size))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: size * 3.4, alignment: .leading)
            Image(systemName: day.condition.symbol())
                .font(.system(size: size + 3))
                .foregroundColor(day.condition.precipitation != nil ? Frame.rain : Frame.ink)
                .frame(width: size * 1.8)
            if showsChance {
                Text(verbatim: day.precipitationChance.map { $0 >= 0.2 ? "\(Int(($0 * 100).rounded()))%" : "" } ?? "")
                    .font(Frame.text(size - 3, weight: .semibold))
                    .foregroundColor(Frame.rain)
                    .frame(width: size * 2.6, alignment: .leading)
            }
            Text(day.low.map(degrees) ?? "")
                .font(Frame.caps(size - 1)).foregroundColor(Frame.mute)
                .frame(width: size * 2.4, alignment: .trailing)
            TemperatureBar(low: day.low ?? day.high, high: day.high, range: range)
            Text(degrees(day.high))
                .font(Frame.caps(size - 1))
                .frame(width: size * 2.4, alignment: .leading)
        }
    }
}

struct TemperatureBar: View {
    let low: Double
    let high: Double
    let range: ClosedRange<Double>

    var body: some View {
        GeometryReader { geometry in
            let span = max(range.upperBound - range.lowerBound, 1)
            let start = (low - range.lowerBound) / span * geometry.size.width
            let end = (high - range.lowerBound) / span * geometry.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Frame.fill)
                Capsule()
                    .fill(LinearGradient(colors: [Frame.cold, Frame.warm], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(end - start, 6))
                    .offset(x: start)
            }
        }
        .frame(height: 6)
    }
}
