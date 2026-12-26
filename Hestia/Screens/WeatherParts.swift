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

/// An hour's sky on Home, in its own colours: gold rays, grey clouds, blue
/// rain and pale snow. A night hour has the Moon in the phase it will have
/// then (#117), behind whatever covers it. An unknown sky draws nothing.
struct ForecastSymbol: View {
    let condition: WeatherCondition
    var isDaylight: Bool?
    /// The hour drawn.
    let date: Date
    let size: CGFloat
    /// The weather screens of Paper and Dial have their own (#147).
    var tones: Tones = .home

    struct Tones: Equatable, Sendable {
        let cloud, sun, rain, snow, windy: Color
        var isFilled = true

        nonisolated static let home = Tones(cloud: ForecastSymbol.cloud, sun: ForecastSymbol.sun, rain: Frame.rain, snow: ForecastSymbol.snow, windy: Frame.teal)
    }

    nonisolated fileprivate static let cloud = Color(red: 0.51, green: 0.59, blue: 0.66)  // #8297A8
    nonisolated fileprivate static let sun = Color(red: 0.90, green: 0.60, blue: 0.04)  // #E6990A
    nonisolated fileprivate static let snow = Color(red: 0.36, green: 0.66, blue: 0.85)  // #5CA8D9

    var body: some View {
        if condition == .unknown {
            Color.clear.frame(width: size, height: size)
        } else if isDaylight != false {
            sky(name, size: size)
        } else if condition == .clear {
            MoonDisc(phase: MoonPhase(at: date), size: size)
        } else {
            // The Moon above and to the right, the weather over its lower
            // left: more of the Moon under a partly cloudy sky.
            let isPartly = condition == .partlyCloudy
            ZStack {
                MoonDisc(phase: MoonPhase(at: date), size: size * (isPartly ? 0.9 : 0.7))
                    .offset(x: size * 0.28, y: -size * 0.16)
                sky(name, size: size * (isPartly ? 0.68 : 0.95))
                    .offset(x: -size * 0.14, y: size * 0.16)
            }
        }
    }

    private func sky(_ name: String, size: CGFloat) -> some View {
        let colors = colors
        return Image(systemName: name)
            .symbolRenderingMode(.palette)
            .foregroundStyle(colors.0, colors.1, colors.2)
            .font(.system(size: size))
    }

    private var name: String {
        // The night's own moon stands in for the symbol's.
        if isDaylight == false, condition == .partlyCloudy { return "cloud.fill" }
        return switch condition {
        case .clear, .partlyCloudy, .cloudy, .fog, .lightning, .drizzle, .rain, .heavyRain, .thunderstorm,
             .snow, .sleet, .hail:
            condition.symbol(daylight: isDaylight) + (tones.isFilled ? ".fill" : "")
        case .windy, .unknown:
            condition.symbol(daylight: isDaylight)
        }
    }

    /// By the symbol's layers, in order.
    private var colors: (Color, Color, Color) {
        let (cloud, sun, rain, snow) = (tones.cloud, tones.sun, tones.rain, tones.snow)
        return switch condition {
        case .clear: (sun, sun, sun)
        case .partlyCloudy: (cloud, isDaylight == false ? cloud : sun, cloud)
        case .cloudy, .fog, .unknown: (cloud, cloud, cloud)
        case .windy: (tones.windy, tones.windy, tones.windy)
        case .lightning: (cloud, sun, sun)
        case .thunderstorm: (cloud, sun, rain)
        case .drizzle, .rain, .heavyRain: (cloud, rain, rain)
        case .snow, .sleet, .hail: (cloud, snow, snow)
        }
    }
}

enum ForecastText {
    static var unavailable: String { String(localized: "No forecast", bundle: .app, locale: .app) }

    /// "Rain, 6°", or that there is none. A wet hour says its chance, and names
    /// what falls when the sky's word doesn't.
    static func spoken(_ hour: HomeForecastTrack.Hour?) -> String {
        guard let hour else { return unavailable }
        let falls = hour.condition.precipitation == nil ? hour.wet : nil
        let chance = hour.wet == nil ? nil : hour.precipitationChance.map { "\(Int(($0 * 100).rounded()))%" }
        return [
            hour.condition == .unknown ? nil : hour.condition.title,
            falls.map { ($0 == .rain ? WeatherCondition.rain : .snow).title },
            chance, degrees(hour.temperature),
        ].compactMap { $0 }.joined(separator: ", ")
    }
}

/// Degrees in the region's unit.
func degrees(_ celsius: Double) -> String {
    WeatherText.temperature(celsius, locale: .app)
}

func hourText(_ date: Date, timeZone: TimeZone = .autoupdatingCurrent) -> String {
    var style = Date.FormatStyle.appDateTime.hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits)
    style.timeZone = timeZone
    return date.formatted(style)
}

extension WeatherNote {
    /// "Coat, umbrella.", "Rain from 18:00.", and one line for the wind or else
    /// a clear change of temperature.
    var lines: [String] {
        [takeLine, skyLine, wind.map(Self.windLine) ?? swing.map(Self.swingLine)].compactMap { $0 }
    }

    /// What to wear and take, as a plain list; nil when there is nothing to say.
    var takeLine: String? {
        var things: [String] = []
        switch wear {
        case .warmCoat: things.append(String(localized: "warm coat", bundle: .app, locale: .app))
        case .coat: things.append(String(localized: "coat", bundle: .app, locale: .app))
        // A raincoat takes the jacket's place.
        case .jacket where rainGear != .hood: things.append(String(localized: "jacket", bundle: .app, locale: .app))
        case .jacket, .noJacket, nil: break
        }
        switch rainGear {
        case .hood where things.isEmpty: things.append(String(localized: "raincoat", bundle: .app, locale: .app))
        case .hood: things.append(String(localized: "hood", bundle: .app, locale: .app))
        case .umbrella: things.append(String(localized: "umbrella", bundle: .app, locale: .app))
        case .either: things.append(String(localized: "umbrella or raincoat", bundle: .app, locale: .app))
        case nil: break
        }
        if boots { things.append(String(localized: "boots", bundle: .app, locale: .app)) }
        if things.isEmpty {
            return wear == .noJacket ? String(localized: "No jacket needed.", bundle: .app, locale: .app) : nil
        }
        let list = things.joined(separator: ", ")
        return list.prefix(1).uppercased() + list.dropFirst() + "."
    }

    // Whole sentences: Russian can't be built from a word and a time.
    private var skyLine: String {
        switch sky {
        case .falls(let kind, let timing): Self.line(kind, timing)
        case .both(let first, let start, let second, let next): Self.line(first, start) + " " + Self.line(second, next)
        case .turns(.rain, from: let start?, to: _, let date):
            String(localized: "Rain from \(hourText(start)), snow from \(hourText(date)).", bundle: .app, locale: .app)
        case .turns(.rain, from: nil, to: _, let date):
            String(localized: "Rain now, snow from \(hourText(date)).", bundle: .app, locale: .app)
        case .turns(.snow, from: let start?, to: _, let date):
            String(localized: "Snow from \(hourText(start)), rain from \(hourText(date)).", bundle: .app, locale: .app)
        case .turns(.snow, from: nil, to: _, let date):
            String(localized: "Snow now, rain from \(hourText(date)).", bundle: .app, locale: .app)
        case .dry: String(localized: "No rain ahead.", bundle: .app, locale: .app)
        case .dryUntil(let date): String(localized: "No rain before \(hourText(date)).", bundle: .app, locale: .app)
        case .unavailable: String(localized: "Rain forecast unavailable.", bundle: .app, locale: .app)
        case .outdated: String(localized: "Forecast out of date.", bundle: .app, locale: .app)
        }
    }

    private static func line(_ kind: Precipitation, _ timing: Timing) -> String {
        kind == .snow ? snowLine(timing) : rainLine(timing)
    }

    private static func rainLine(_ timing: Timing) -> String {
        switch timing {
        case .now: String(localized: "Rain now.", bundle: .app, locale: .app)
        case .until(let date): String(localized: "Rain until \(hourText(date)).", bundle: .app, locale: .app)
        case .continues: String(localized: "Rain for hours.", bundle: .app, locale: .app)
        case .from(let date): String(localized: "Rain from \(hourText(date)).", bundle: .app, locale: .app)
        case .around(let date): String(localized: "Rain around \(hourText(date)).", bundle: .app, locale: .app)
        }
    }

    private static func snowLine(_ timing: Timing) -> String {
        switch timing {
        case .now: String(localized: "Snow now.", bundle: .app, locale: .app)
        case .until(let date): String(localized: "Snow until \(hourText(date)).", bundle: .app, locale: .app)
        case .continues: String(localized: "Snow for hours.", bundle: .app, locale: .app)
        case .from(let date): String(localized: "Snow from \(hourText(date)).", bundle: .app, locale: .app)
        case .around(let date): String(localized: "Snow around \(hourText(date)).", bundle: .app, locale: .app)
        }
    }

    private static func windLine(_ timing: Timing) -> String {
        switch timing {
        case .now: String(localized: "Windy now.", bundle: .app, locale: .app)
        case .until(let date): String(localized: "Windy until \(hourText(date)).", bundle: .app, locale: .app)
        case .continues: String(localized: "Windy for hours.", bundle: .app, locale: .app)
        case .from(let date): String(localized: "Windy from \(hourText(date)).", bundle: .app, locale: .app)
        case .around(let date): String(localized: "Windy around \(hourText(date)).", bundle: .app, locale: .app)
        }
    }

    private static func swingLine(_ swing: Swing) -> String {
        switch swing {
        case .warmer(let date): String(localized: "Warmer from \(hourText(date)).", bundle: .app, locale: .app)
        case .colder(let date): String(localized: "Colder from \(hourText(date)).", bundle: .app, locale: .app)
        }
    }
}

/// The serif note, right-aligned unless told otherwise: "Coat, umbrella." in
/// italic over "Rain from 18:00.". One size for all its lines, the largest at which each fits on one;
/// where none does (Home's header beside the rail) they run on as one small
/// paragraph, so no time or advice is cut.
struct WeatherNoteView: View {
    @Environment(\.pageLook) private var look
    let note: WeatherNote
    var size: CGFloat = 46
    var alignment: HorizontalAlignment = .trailing

    var body: some View {
        let lines = note.lines
        ViewThatFits(in: .horizontal) {
            block(lines, size: size)
            block(lines, size: size * 0.85)
            block(lines, size: size * 0.7)
            paragraph(lines, size: size * 0.62)
        }
        .multilineTextAlignment(alignment == .leading ? .leading : .trailing)
    }

    private func block(_ lines: [String], size: CGFloat) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                Text(line)
                    .font(index == 0 && lines.count > 1 ? look.serif(size).italic() : look.serif(size))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }

    private func paragraph(_ lines: [String], size: CGFloat) -> some View {
        let rest = lines.dropFirst().joined(separator: " ")
        return (Text(lines.first ?? "").font(look.serif(size).italic()) + Text(verbatim: " " + rest).font(look.serif(size)))
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// "PARTLY CLOUDY" with its symbol.
struct ConditionLabel: View {
    @Environment(\.pageLook) private var look
    let condition: WeatherCondition
    var daylight: Bool?
    var size: CGFloat = 18
    /// In place of the condition's symbol.
    var symbol: String?

    var body: some View {
        HStack(spacing: size * 0.4) {
            Image(systemName: symbol ?? condition.symbol(daylight: daylight))
            Text(condition.title.uppercased()).tracking(size * 0.06)
        }
        .font(look.caps(size))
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
    @Environment(\.pageLook) private var look
    let age: WeatherRefresh.Age?
    var size: CGFloat = 14
    /// Paper and Dial set their own type and colour.
    var font: Font?
    var tint = Frame.mute

    var body: some View {
        if let text {
            Label(text, systemImage: "arrow.clockwise")
                .font(font ?? look.caps(size))
                .foregroundColor(tint)
        }
    }

    private var text: String? {
        switch age {
        case .minutes(let n): String(localized: "Updated \(n) min ago", bundle: .app, locale: .app)
        case .hours(let n): n == 1 ? String(localized: "Updated 1 hour ago", bundle: .app, locale: .app) : String(localized: "Updated \(n) hours ago", bundle: .app, locale: .app)
        case .days(let n): n == 1 ? String(localized: "Updated 1 day ago", bundle: .app, locale: .app) : String(localized: "Updated \(n) days ago", bundle: .app, locale: .app)
        case .fresh, nil: nil
        }
    }
}

/// The source's credit, with Apple Weather's mark and legal link. Only in
/// Settings › Weather: the owner wants none on the panel's screens (ADR 0005).
/// Draws nothing for a source that asks for no credit.
struct WeatherAttributionView: View {
    let report: WeatherReport
    @Environment(\.colorScheme) private var colorScheme
    @State private var showsLegal = false

    var body: some View {
        if report.provider == .apple {
            HStack(spacing: 10) {
                appleMark
                Spacer(minLength: 0)
                if let url = report.attribution?.legalPage {
                    Button("Other data sources") { showsLegal = true }
                        .buttonStyle(.borderless)
                        .sheet(isPresented: $showsLegal) { LegalPage(url: url) }
                }
            }
        } else if let text = report.attribution?.text {
            Text(text).foregroundColor(.secondary)
        }
    }

    @ViewBuilder private var appleMark: some View {
        let fallback = Text(verbatim: "\u{F8FF} Weather").fontWeight(.semibold).foregroundColor(.secondary)
        if let url = colorScheme == .dark ? report.attribution?.markDark : report.attribution?.markLight {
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
