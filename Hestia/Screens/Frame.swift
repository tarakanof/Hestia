import HestiaKit
import SwiftUI

/// The Frame theme (design note "Look and themes"): warm paper, ink, thick
/// rules, narrow heavy numbers and serif text. System fonts stand in for
/// Archivo and Instrument Serif until they are bundled.
enum Frame {
    static let paper = Color(red: 0.949, green: 0.933, blue: 0.902)  // #F2EEE6
    static let card = Color(red: 0.984, green: 0.980, blue: 0.965)  // #FBFAF6
    static let fill = Color(red: 0.914, green: 0.890, blue: 0.847)  // #E9E3D8
    static let ink = Color(red: 0.078, green: 0.078, blue: 0.078)  // #141414
    static let mute = Color(red: 0.549, green: 0.529, blue: 0.494)  // #8C877E
    static let lit = Color(red: 0.984, green: 0.855, blue: 0.635)  // #FBDAA2
    static let alert = Color(red: 0.878, green: 0.192, blue: 0.169)  // #E0312B
    /// The Today card with nothing left today.
    static let deep = Color(red: 0.188, green: 0.149, blue: 0.420)  // #30266B
    /// The right column's live cards (Home Assistant's messages), their
    /// raised buttons, rules and icon discs (#94).
    static let navy = Color(red: 0.118, green: 0.035, blue: 0.357)  // #1E095B
    static let navyRaised = Color(red: 0.259, green: 0.188, blue: 0.459)  // #423075
    static let navyLine = Color(red: 0.337, green: 0.267, blue: 0.541)  // #56448A
    static let lavender = Color(red: 0.847, green: 0.808, blue: 0.969)  // #D8CEF7

    /// Narrow heavy numbers (clock, temperatures).
    static func number(_ size: CGFloat) -> Font {
        .system(size: size, weight: .heavy).width(.compressed).monospacedDigit()
    }

    /// Dates, headings and notes.
    static func serif(_ size: CGFloat) -> Font {
        .system(size: size, weight: .regular, design: .serif)
    }

    /// Small uppercase labels.
    static func caps(_ size: CGFloat) -> Font {
        .system(size: size, weight: .heavy)
    }

    static func text(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight)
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
