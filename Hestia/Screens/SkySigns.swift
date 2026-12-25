import HestiaKit
import SwiftUI

/// What in the sky answers a tap (#149): the Moon with its phase, and the wind
/// beside its figure with where it comes from.
enum SkySign: Hashable {
    case moon, wind
}

private struct SkySignPlaces: PreferenceKey {
    static let defaultValue: [SkySign: Anchor<CGRect>] = [:]

    static func reduce(value: inout [SkySign: Anchor<CGRect>], nextValue: () -> [SkySign: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// The wind's figure and its sock: a tap on them is `skySigns`'s.
    func windSign() -> some View {
        anchorPreference(key: SkySignPlaces.self, value: .bounds) { [.wind: $0] }
    }

    /// Lets a tap on the Moon, and on what is marked `windSign`, say what it
    /// is. For the page whose top the scenery fills: the words lie over
    /// everything in it. `isWindBelow`: the wind's words go under its figure,
    /// where the line it ends has no room beside it. Without a `height` the sky
    /// is as high as the view (#153).
    func skySigns(
        moon: HeaderScene.Moon?, wind: WeatherWind?, height: CGFloat?, moonInset: CGFloat, look: WeatherLook,
        isWindBelow: Bool = false, isOn: Bool = true
    ) -> some View {
        modifier(SkySigns(moon: moon, wind: wind, height: height, moonInset: moonInset, look: look, isWindBelow: isWindBelow, isOn: isOn))
    }
}

private struct SkySigns: ViewModifier {
    let moon: HeaderScene.Moon?
    let wind: WeatherWind?
    let height: CGFloat?
    let moonInset: CGFloat
    let look: WeatherLook
    let isWindBelow: Bool
    let isOn: Bool
    @State private var open: SkySign?

    func body(content: Content) -> some View {
        content.overlayPreferenceValue(SkySignPlaces.self) { places in
            if isOn {
                GeometryReader { page in
                    let height = height ?? page.size.height
                    ZStack(alignment: .topLeading) {
                        if let moon {
                            let place = HeaderScenery.moonPlace(moon, width: page.size.width, height: height, inset: moonInset)
                            let size = max(2 * HeaderArt.moonRadius * height / HeaderArt.designHeight, 44)
                            let area = CGRect(x: place.x - size / 2, y: place.y - size / 2, width: size, height: size)
                            sign(.moon, SkySignText.moon(moon.phase), area: area, isLeft: place.x < page.size.width / 2)
                        }
                        if let wind, let anchor = places[.wind] {
                            let shown = page[anchor]
                            let area = shown.insetBy(dx: min((shown.width - 44) / 2, 0), dy: min((shown.height - 44) / 2, 0))
                            sign(.wind, SkySignText.wind(wind), area: area)
                        }
                    }
                }
            }
        }
        .task(id: open) {
            guard open != nil else { return }
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if !Task.isCancelled { open = nil }
        }
    }

    @ViewBuilder private func sign(_ sign: SkySign, _ lines: [String], area: CGRect, isLeft: Bool = false) -> some View {
        Button { open = open == sign ? nil : sign } label: { Color.clear.contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: lines.joined(separator: ", ")))
            .frame(width: area.width, height: area.height)
            .offset(x: area.minX, y: area.minY)
        if open == sign {
            SkySignWords(lines: lines, look: look)
                // Beside the sign, inside the sky: the Moon is on the right, or
                // by the clock on the left (Paper's Home).
                .alignmentGuide(.leading) { size in
                    if sign == .moon, !isLeft { return size.width + 6 - area.minX }
                    return sign == .wind && isWindBelow ? size.width - area.maxX : -(area.maxX + 6)
                }
                .alignmentGuide(.top) { size in
                    sign == .wind && isWindBelow ? -(area.maxY + 6) : -max(area.midY - size.height / 2, 8)
                }
                .onTapGesture { open = nil }
                .transition(.opacity)
                .zIndex(1)
        }
    }
}

/// What a tap on a sign says, on a card of its own.
struct SkySignWords: View {
    let lines: [String]
    let look: WeatherLook

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                Text(verbatim: line).font(look.text(index == 0 ? 17 : 16, weight: index == 0 ? .semibold : .medium))
            }
        }
        .foregroundColor(look.ink)
        .fixedSize()
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(look.card, in: RoundedRectangle(cornerRadius: min(look.radius, 14)))
        .overlay { if look.isRuled { Rectangle().stroke(look.ink, lineWidth: 1) } }
        .shadow(color: .black.opacity(0.2), radius: 8, y: 2)
        .accessibilityHidden(true)
    }
}

enum SkySignText {
    /// "Waxing crescent" and "34% lit".
    static func moon(_ phase: MoonPhase) -> [String] {
        [name(phase.name), String(localized: "\(Int((phase.illumination * 100).rounded()))% lit", bundle: .app, locale: .app)]
    }

    /// "Wind 4 m/s", "Gusts up to 7 m/s", "From the south-west": what is known.
    static func wind(_ wind: WeatherWind) -> [String] {
        func figure(_ value: Double) -> String { WeatherText.wind(value, locale: .app) }
        // A calm comes from nowhere.
        let blows = max(wind.speed ?? 0, wind.gust ?? 0) >= 0.5
        return [
            wind.speed.map { String(localized: "Wind \(figure($0))", bundle: .app, locale: .app) },
            wind.gust.map { String(localized: "Gusts up to \(figure($0))", bundle: .app, locale: .app) },
            blows ? wind.compass.map(from) : nil,
        ].compactMap { $0 }
    }

    private static func name(_ name: MoonPhase.Name) -> String {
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

    private static func from(_ point: WeatherWind.Compass) -> String {
        switch point {
        case .north: String(localized: "From the north", bundle: .app, locale: .app)
        case .northEast: String(localized: "From the north-east", bundle: .app, locale: .app)
        case .east: String(localized: "From the east", bundle: .app, locale: .app)
        case .southEast: String(localized: "From the south-east", bundle: .app, locale: .app)
        case .south: String(localized: "From the south", bundle: .app, locale: .app)
        case .southWest: String(localized: "From the south-west", bundle: .app, locale: .app)
        case .west: String(localized: "From the west", bundle: .app, locale: .app)
        case .northWest: String(localized: "From the north-west", bundle: .app, locale: .app)
        }
    }
}
