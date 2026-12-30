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
    var tick: Color
    var label: Color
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

    /// The horizon behind the lower ticks is lighter than Dial's plain page.
    @MainActor static let ambient: DialPalette = {
        var palette = day
        palette.tick = DialHomeSky.mute
        palette.label = day.ink
        return palette
    }()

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

/// Dial Ambient keeps the weather and time inside today's event arcs.
struct DialAmbient: View {
    let now: Date
    let today: AgendaDay?
    let calendar: Calendar
    let report: WeatherReport?
    let age: WeatherRefresh.Age?

    var body: some View {
        GeometryReader { geometry in
            let diameter = min(geometry.size.width, geometry.size.height) - 120
            let time = DialPalette.time(now)
            ZStack {
                DialRing(now: now, spans: today.map { DialLayout.ring($0, calendar: calendar) } ?? [], palette: .ambient)
                VStack(spacing: 12) {
                    Text(Paper.longDate(now)).font(DialPalette.font(26, weight: .regular))
                        .foregroundColor(DialHomeSky.mute)
                    Text(time).rollingDigits(time).font(DialPalette.font(diameter * 0.27)).tracking(-2)
                    if let report {
                        HStack(spacing: 16) {
                            Text(degrees(report.now.temperature))
                                .font(DialPalette.font(40, weight: .medium))
                                .foregroundColor(PageLook(.dial).accent)
                            ConditionLabel(condition: report.now.condition, daylight: report.now.isDaylight)
                        }
                        WeatherAgeMark(age: age, size: 15, tint: DialHomeSky.mute)
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.45)
                .frame(width: diameter * 0.8)
            }
        }
        .padding(16)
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
