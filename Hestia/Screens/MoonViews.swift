import HestiaKit
import SwiftUI

// The Moon in Frame (#117): the silver disc the header and the forecast's
// night hours share, and the window with the phases to come. The phase comes
// from `MoonPhase` in HestiaKit; nothing here says the Moon is up.

/// The lit part of the disc, as seen from north of the equator: on the right
/// while it grows, on the left while it shrinks.
struct MoonLit: Shape {
    let elongation: Double

    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) / 2
        let side: Double = MoonPhase(elongation: elongation).isWaxing ? 1 : -1
        // The terminator is the limb squeezed by this.
        let squeeze = side * cos(elongation * .pi / 180)
        let angles = stride(from: -90.0, through: 90, by: 5).map { $0 * .pi / 180 }
        func point(_ x: Double, _ angle: Double) -> CGPoint {
            CGPoint(x: rect.midX + radius * x * cos(angle), y: rect.midY + radius * sin(angle))
        }
        var path = Path()
        path.addLines(angles.map { point(side, $0) } + angles.reversed().map { point(squeeze, $0) })
        path.closeSubpath()
        return path
    }
}

/// Silver on a dark disc, with a rim that shows on paper and on a night sky.
struct MoonDisc: View {
    let phase: MoonPhase
    let size: CGFloat

    static let dark = Color(red: 0.180, green: 0.231, blue: 0.341)  // #2E3B57
    static let silver = Color(red: 0.839, green: 0.871, blue: 0.918)  // #D6DEEA
    static let rim = Color(red: 0.486, green: 0.537, blue: 0.639)  // #7C89A3

    var body: some View {
        ZStack {
            Circle().fill(Self.dark)
            MoonLit(elongation: phase.elongation).fill(Self.silver)
            // Faint seas, so a full disc still reads as the Moon.
            seas.fill(Self.dark.opacity(0.16))
                .mask(MoonLit(elongation: phase.elongation))
            Circle().strokeBorder(Self.rim, lineWidth: max(size / 20, 0.75))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var seas: Path {
        Path { path in
            for (x, y, width) in [(0.22, 0.2, 0.26), (0.54, 0.46, 0.3), (0.3, 0.66, 0.16)] {
                path.addEllipse(in: CGRect(x: size * x, y: size * y, width: size * width, height: size * width))
            }
        }
    }
}

enum MoonText {
    static func name(_ name: MoonPhase.Name) -> String {
        switch name {
        case .new: String(localized: "New moon", bundle: .app, locale: .app)
        case .waxingCrescent: String(localized: "Waxing crescent", bundle: .app, locale: .app)
        case .firstQuarter: String(localized: "First quarter", bundle: .app, locale: .app)
        case .waxingGibbous: String(localized: "Waxing gibbous", bundle: .app, locale: .app)
        case .full: String(localized: "Full moon", bundle: .app, locale: .app)
        case .waningGibbous: String(localized: "Waning gibbous", bundle: .app, locale: .app)
        case .lastQuarter: String(localized: "Last quarter", bundle: .app, locale: .app)
        case .waningCrescent: String(localized: "Waning crescent", bundle: .app, locale: .app)
        }
    }

    static func name(_ kind: MoonPhase.Principal.Kind) -> String { name(kind.phase.name) }

    /// "Moon: Waxing gibbous".
    static func spoken(_ phase: MoonPhase) -> String {
        String(localized: "Moon: \(name(phase.name))", bundle: .app, locale: .app)
    }

    /// "24 December", by the calendar's time zone.
    static func day(_ date: Date, calendar: Calendar) -> String {
        var style = Date.FormatStyle.appDateTime.day().month(.wide)
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }

    /// Never "0 %" or "100 %" beside another phase's name.
    static func lit(_ phase: MoonPhase) -> String {
        var lit = phase.illumination
        if phase.name != .new { lit = max(lit, 0.01) }
        if phase.name != .full { lit = min(lit, 0.99) }
        let share = lit.formatted(.percent.precision(.fractionLength(0)).locale(.app))
        return String(localized: "\(share) lit", bundle: .app, locale: .app)
    }
}

/// Where the header's moon is, for a touch on Glance.
struct MoonButtonFrame: PreferenceKey {
    static let defaultValue = CGRect.zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

/// Now's phase under the header's temperature, whatever the sky; a tap shows
/// the phases to come.
struct MoonButton: View {
    let now: Date
    let open: () -> Void

    static let size: CGFloat = 44

    var body: some View {
        let phase = MoonPhase(at: now)
        Button(action: open) {
            MoonDisc(phase: phase, size: 24)
                .frame(width: Self.size, height: Self.size)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: MoonText.spoken(phase)))
        .accessibilityHint(Text("Shows the next four phases"))
        .background(GeometryReader { box in
            Color.clear.preference(key: MoonButtonFrame.self, value: box.frame(in: .global))
        })
    }
}

/// The phases window over Home, closed by its ✕ or a tap beside it.
struct MoonWindow: View {
    /// As `WeatherWindow.fixedNow`.
    var fixedNow: Date?
    let close: () -> Void

    var body: some View {
        TimelineView(.everyMinute) { context in
            MoonWindowContent(now: fixedNow ?? context.date, calendar: .autoupdatingCurrent, close: close)
        }
    }
}

/// The window for a given time, so previews and tests can feed it directly.
struct MoonWindowContent: View {
    let now: Date
    let calendar: Calendar
    let close: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
                .onTapGesture(perform: close)
                .accessibilityHidden(true)
            card
                .padding(12)
                .frame(maxWidth: 700)
        }
        .foregroundColor(Frame.ink)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
    }

    private var card: some View {
        let phase = MoonPhase(at: now)
        return VStack(spacing: 18) {
            HStack(spacing: 14) {
                MoonDisc(phase: phase, size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: MoonText.name(phase.name)).font(Frame.heading(28))
                    Text(verbatim: MoonText.lit(phase))
                        .font(Frame.text(16, weight: .medium))
                        .foregroundColor(Frame.mute)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                closeButton
            }
            Rectangle().fill(Frame.hairline).frame(height: 1)
            HStack(alignment: .top, spacing: 8) {
                ForEach(MoonPhase.principals(4, after: now), id: \.date) { next in
                    VStack(spacing: 6) {
                        MoonDisc(phase: next.kind.phase, size: 48)
                        Text(verbatim: MoonText.name(next.kind))
                            .font(Frame.text(15, weight: .semibold))
                            .multilineTextAlignment(.center)
                        Text(verbatim: MoonText.day(next.date, calendar: calendar))
                            .font(Frame.number(21))
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                }
            }
            Text("Approximate dates, in this iPad's time zone.")
                .font(Frame.text(13, weight: .regular))
                .foregroundColor(Frame.mute)
        }
        .padding(20)
        .background(Frame.paper, in: RoundedRectangle(cornerRadius: 24))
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
    }
}

#Preview("Moon") {
    MoonWindowContent(now: .now, calendar: .autoupdatingCurrent, close: {})
}
