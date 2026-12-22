import HestiaKit
import SwiftUI

/// The Frame theme (design note "Frame Home"): a newspaper page in warm
/// paper, dark ink and teal actions, with Oswald figures, Bitter headings and
/// Golos Text for everything else, all bundled (`Hestia/Fonts`).
enum Frame {
    static let paper = Color(red: 0.969, green: 0.957, blue: 0.922)  // #F7F4EB
    static let card = Color(red: 1.000, green: 0.992, blue: 0.973)  // #FFFDF8
    static let fill = Color(red: 0.914, green: 0.898, blue: 0.855)  // #E9E5DA
    static let ink = Color(red: 0.098, green: 0.212, blue: 0.251)  // #193640
    static let mute = Color(red: 0.322, green: 0.408, blue: 0.416)  // #52686A
    static let teal = Color(red: 0.090, green: 0.369, blue: 0.322)  // #175E52
    static let rule = Color(red: 0.871, green: 0.875, blue: 0.839)  // #DEDFD6
    /// The top of the header's fade into the paper, until the city lands (#115).
    static let sky = Color(red: 0.804, green: 0.871, blue: 0.906)  // #CDDEE7
    static let lit = Color(red: 0.984, green: 0.855, blue: 0.635)  // #FBDAA2
    static let alert = Color(red: 0.804, green: 0.239, blue: 0.149)  // #CD3D26

    /// The bundled faces, by PostScript name. Bitter is one variable file and
    /// these are its named instances.
    enum Face: String, CaseIterable {
        case figures = "Oswald-SemiBold"
        case heading = "Bitter-Bold"
        case serif = "Bitter-Medium"
        case textRegular = "GolosText-Regular"
        case textMedium = "GolosText-Medium"
        case textSemibold = "GolosText-SemiBold"
        case textBold = "GolosText-Bold"

        func font(_ size: CGFloat) -> Font { .custom(rawValue, fixedSize: size) }
    }

    /// Condensed figures (clock, temperatures).
    static func number(_ size: CGFloat) -> Font {
        Face.figures.font(size)
    }

    /// Section and date headings.
    static func heading(_ size: CGFloat) -> Font {
        Face.heading.font(size)
    }

    /// Dates, titles and the weather note.
    static func serif(_ size: CGFloat) -> Font {
        Face.serif.font(size)
    }

    /// Small uppercase labels.
    static func caps(_ size: CGFloat) -> Font {
        Face.textBold.font(size)
    }

    static func text(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        let face: Face = switch weight {
        case .ultraLight, .thin, .light, .regular: .textRegular
        case .medium: .textMedium
        case .semibold: .textSemibold
        default: .textBold
        }
        return face.font(size)
    }

    /// `time` with every digit a zero, Oswald's widest: the room a clock keeps,
    /// as the face has no tabular figures.
    static func clockTemplate(_ time: String) -> String {
        String(time.map { $0.isNumber ? "0" : $0 })
    }
}

/// A big clock that keeps one width, whatever its digits.
struct FrameClock: View {
    let time: String
    let size: CGFloat

    var body: some View {
        Text(verbatim: Frame.clockTemplate(time))
            .hidden()
            .overlay(alignment: .leading) { Text(verbatim: time).rollingDigits(time) }
            .font(Frame.number(size))
            .monospacedDigit()
            .lineLimit(1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: time))
    }
}

/// A full-width ink rule.
struct FrameRule: View {
    var height: CGFloat = 3

    var body: some View {
        Rectangle().fill(Frame.ink).frame(height: height)
    }
}

/// "TUESDAY 8 December": caps weekday, serif day and month.
struct FrameDateLine: View {
    let date: Date
    var size: CGFloat = 20

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.4) {
            Text(date.formatted(.appDateTime.weekday(.wide)).uppercased())
                .font(Frame.caps(size))
                .tracking(size * 0.07)
            Text(date.formatted(.appDateTime.day().month(.wide)))
                .font(Frame.serif(size * 1.45))
        }
    }
}

extension EventColor {
    var color: Color { Color(red: red, green: green, blue: blue) }
}
