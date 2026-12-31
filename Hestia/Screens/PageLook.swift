import HestiaKit
import SwiftUI

/// What a theme gives Home, the Calendar and the rail: colours, type and
/// shapes. The layout and what is shown are the same in every theme; the pages
/// read the look from the environment.
///
/// - Frame: warm paper, cards, teal actions, Oswald and Bitter.
/// - Paper: no cards but rules, square corners, thin serif figures, events as
///   a tint with a thin mark of their colour.
/// - Dial: soft dark cards, pills and rings, SF Rounded, a warm light.
struct PageLook: Equatable {
    let theme: Theme
    /// The weather screens' look, which this one shares its page and type with.
    private var weather: WeatherLook { WeatherLook(theme) }

    init(_ theme: Theme) { self.theme = theme }

    // MARK: Colours

    var page: Color { weather.page }
    var card: Color { weather.card }
    var ink: Color { weather.ink }
    var mute: Color { weather.mute }
    /// Controls at rest, a lane's track, a day outside the month.
    var fill: Color { pick(Frame.fill, 0xE6DFD2, 0x2A2E34) }
    var rule: Color { pick(Frame.rule, 0xD8D1C4, 0x33373D) }
    /// Words and icons that stand out: how soon, a day's name on the scale.
    var accent: Color { pick(Frame.teal, 0x9C4A24, 0xFFB35C) }
    /// Fills an action and what is chosen.
    var chosen: Color { weather.chosen }
    var onChosen: Color { theme == .frame ? .white : weather.onChosen }
    /// Behind the row that is on now.
    var lit: Color { pick(Frame.lit, 0xE9CFAE, 0x66492A) }
    /// The time scale's cursor, NOW, and today's line on the Calendar.
    var alert: Color { pick(Frame.alert, 0xB93A28, 0xEF7464) }
    var onAlert: Color { theme == .dial ? HeaderColor(0x15171A).color : .white }
    var rain: Color { pick(Frame.rain, 0x3B5F80, 0x8DBAFF) }
    var rainFill: Color { pick(Frame.rainFill, 0xD5DEE3, 0x24344D) }
    /// The temperature's line.
    var warm: Color { weather.line }
    /// Between the Calendar's hours and days.
    var grid: Color { ink.opacity(0.12) }
    var tones: ForecastSymbol.Tones {
        theme == .frame ? .home : weather.symbol(.clear, date: .distantPast, size: 1).tones
    }

    // MARK: Type

    /// Figures: Oswald, a light New York, SF Rounded.
    func number(_ size: CGFloat) -> Font { weather.number(size) }
    func heading(_ size: CGFloat) -> Font { weather.heading(size) }
    func serif(_ size: CGFloat) -> Font { weather.serif(size) }
    func text(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        weather.text(size, weight: weight == .heavy ? .bold : weight)
    }
    func caps(_ size: CGFloat) -> Font { text(size) }

    // MARK: Shapes

    /// Every page's side margin.
    static let margin: CGFloat = 18
    /// Paper marks its parts with rules; the others put them on cards.
    var isRuled: Bool { theme == .paper }
    /// A card's text from its edge: a rule needs no inset.
    var inset: CGFloat { pick(14, 2, 18) }
    /// Pills, round buttons and the like; more than half their height is round.
    var pill: RoundedRectangle { RoundedRectangle(cornerRadius: pick(500, 3, 500)) }
    /// A highlighted row, a day's column, a label of `radius` in Frame.
    func corner(_ radius: CGFloat) -> CGFloat { pick(radius, min(radius, 2), radius * 1.6) }
    func shape(_ radius: CGFloat) -> RoundedRectangle { RoundedRectangle(cornerRadius: corner(radius)) }

    /// An event's block: Paper's is a tint under dark words.
    func block(_ color: Color) -> Color { isRuled ? color.opacity(0.16) : color }
    var onBlock: Color { isRuled ? ink : .white }

    /// The clock: thin in Paper, so a size larger.
    func clock(_ size: CGFloat) -> Font {
        switch theme {
        case .frame: Frame.number(size)
        case .paper: Paper.serif(size * 1.1)
        // As wide as the room before Kula Belgrade.
        case .dial: DialPalette.font(size * 0.91)
        }
    }

    private func pick(_ frame: Color, _ paper: UInt32, _ dial: UInt32) -> Color {
        switch theme {
        case .frame: frame
        case .paper: HeaderColor(paper).color
        case .dial: HeaderColor(dial).color
        }
    }

    private func pick(_ frame: CGFloat, _ paper: CGFloat, _ dial: CGFloat) -> CGFloat {
        switch theme {
        case .frame: frame
        case .paper: paper
        case .dial: dial
        }
    }
}

private struct PageLookKey: EnvironmentKey {
    static let defaultValue = PageLook(.frame)
}

extension EnvironmentValues {
    var pageLook: PageLook {
        get { self[PageLookKey.self] }
        set { self[PageLookKey.self] = newValue }
    }
}

extension View {
    /// A part of Home: a card, or in Paper what stands under a rule.
    func homeCard(_ look: PageLook) -> some View {
        background {
            if look.isRuled {
                Rectangle().fill(look.ink.opacity(0.7)).frame(height: 1).frame(maxHeight: .infinity, alignment: .top)
            } else {
                RoundedRectangle(cornerRadius: look.theme == .dial ? 24 : 16).fill(look.card)
            }
        }
    }

    /// A control's face, the same on every page: filled when it is chosen,
    /// else a card with a thin edge.
    func controlFace(_ look: PageLook, chosen: Bool = false) -> some View {
        foregroundColor(chosen ? look.onChosen : look.ink)
            .background(chosen ? look.chosen : look.card, in: look.pill)
            .overlay(look.pill.strokeBorder(chosen ? look.chosen : look.rule, lineWidth: 1))
    }

    /// An event's block on the Calendar. What is over is faint, its words still
    /// dark enough to read.
    func eventBlock(_ look: PageLook, _ color: Color, isOver: Bool, corner: CGFloat) -> some View {
        foregroundColor(isOver ? look.ink.opacity(0.75) : look.onBlock)
            .background(look.block(color).opacity(isOver ? (look.isRuled ? 0.6 : 0.3) : 1), in: look.shape(corner))
            .blockMark(look, color.opacity(isOver ? 0.5 : 1))
    }

    /// Paper's thin mark of an event's colour on the block's leading edge.
    func blockMark(_ look: PageLook, _ color: Color) -> some View {
        overlay(alignment: .leading) { if look.isRuled { Rectangle().fill(color).frame(width: 3) } }
    }
}

/// × in the top right corner of what opens over a page.
struct CloseButton: View {
    let look: PageLook
    var size: CGFloat = 54
    let close: () -> Void

    var body: some View {
        Button(action: close) {
            Image(systemName: "xmark")
                .font(.system(size: size * 0.37, weight: .bold))
                .frame(width: size, height: size)
                .controlFace(look)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Close"))
    }
}
