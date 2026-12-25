import HestiaKit
import SwiftUI

/// What a theme gives the weather screens (#145): their colours, type, symbols
/// and card shapes. A weather screen reads it from the environment; only the
/// look differs between themes, never what is shown.
struct WeatherLook: Equatable {
    let theme: Theme

    init(_ theme: Theme) { self.theme = theme }

    // MARK: Colours

    /// Behind the whole screen, and what the sky runs out into.
    var page: Color { pick(Frame.paper, Paper.paper, DialPalette.day.background) }
    /// Behind the graph, a day and a control. Paper has rules instead.
    var card: Color { pick(Frame.card, Paper.paper, Color(hex: 0x1D2024)) }
    var ink: Color { pick(Frame.ink, Paper.ink, DialPalette.day.ink) }
    var mute: Color { pick(Frame.mute, Color(hex: 0x6A6259), Color(hex: 0x9BA0A8)) }
    var hairline: Color { pick(Frame.hairline, Paper.rule, Color(hex: 0x2F343A)) }
    /// Fills the chosen day and the chosen line's button.
    var chosen: Color { pick(Frame.teal, Paper.ink, DialPalette.day.ink) }
    /// The close button, which stands on the sky.
    var button: Color { pick(Frame.card, Paper.paper, Color(hex: 0x2A2E34)) }
    /// Over `chosen`, where it fills.
    var onChosen: Color { pick(Frame.card, Paper.paper, Color(hex: 0x15171A)) }
    /// The graph's line.
    var line: Color { pick(Frame.warm, Color(hex: 0xC0693F), Color(hex: 0xFFB35C)) }
    /// A day from its high to its low.
    var bar: Color { pick(Color(hex: 0x6FAEB3), Color(hex: 0x7D9B9C), Color(hex: 0x6AC4CE)) }
    var lineWidth: CGFloat { pick(4, 2, 6) }
    var rain: Color { pick(Frame.rain, Color(hex: 0x4A7093), Color(hex: 0x6FA8FF)) }
    var snow: Color { pick(Color(hex: 0x7FA6D9), Color(hex: 0x8AA0B4), Color(hex: 0xD5E4FF)) }
    /// Over the night hours.
    var night: Color { pick(Frame.ink.opacity(0.07), Paper.ink.opacity(0.063), Color.black.opacity(0.22)) }

    // MARK: Type

    /// Temperatures and figures: Oswald, a light New York, SF Rounded.
    func number(_ size: CGFloat) -> Font {
        switch theme {
        case .frame: Frame.number(size)
        case .paper: Paper.serif(size, weight: size > 60 ? .light : .regular)
        case .dial: DialPalette.font(size, weight: size > 60 ? .light : .regular)
        }
    }

    /// The sky in words.
    func heading(_ size: CGFloat) -> Font {
        switch theme {
        case .frame: Frame.heading(size)
        case .paper: Paper.serif(size, weight: .regular)
        case .dial: DialPalette.font(size, weight: .medium)
        }
    }

    /// Titles and sentences.
    func serif(_ size: CGFloat) -> Font {
        theme == .frame ? Frame.serif(size) : heading(size)
    }

    /// Everything else. Frame's Golos is bold unless said otherwise; the
    /// system faces carry the same weight one step lighter.
    func text(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        let lighter: Font.Weight = weight == .bold ? .semibold : weight
        return switch theme {
        case .frame: Frame.text(size, weight: weight)
        case .paper: Paper.text(size, weight: lighter)
        case .dial: DialPalette.font(size, weight: lighter)
        }
    }

    // MARK: Shapes

    /// Paper marks its parts with rules; the others put them on cards.
    var isRuled: Bool { theme == .paper }
    var radius: CGFloat { pick(18, 0, 26) }

    /// An hour's or a day's sky. A clear night keeps the Moon in its phase.
    func symbol(_ condition: WeatherCondition, isDaylight: Bool? = nil, date: Date, size: CGFloat) -> ForecastSymbol {
        var symbol = ForecastSymbol(condition: condition, isDaylight: isDaylight, date: date, size: size)
        switch theme {
        case .frame: break
        case .paper: symbol.tones = .init(cloud: ink, sun: line, rain: rain, snow: rain, windy: ink, isFilled: false)
        case .dial: symbol.tones = .init(cloud: ink, sun: line, rain: rain, snow: snow, windy: ink, isFilled: false)
        }
        return symbol
    }

    private func pick<Value>(_ frame: Value, _ paper: Value, _ dial: Value) -> Value {
        switch theme {
        case .frame: frame
        case .paper: paper
        case .dial: dial
        }
    }
}

private extension Color {
    init(hex: UInt32) { self = HeaderColor(hex).color }
}

private struct WeatherLookKey: EnvironmentKey {
    static let defaultValue = WeatherLook(.frame)
}

extension EnvironmentValues {
    var weatherLook: WeatherLook {
        get { self[WeatherLookKey.self] }
        set { self[WeatherLookKey.self] = newValue }
    }
}
