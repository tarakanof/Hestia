import HestiaKit
import SwiftUI

/// The Paper theme (design note "Look and themes"): quiet editorial. A thin
/// serif clock on paper, hairlines, thin colour marks; New York and SF.
enum Paper {
    static let paper = Color(red: 0.953, green: 0.937, blue: 0.906)  // #F3EFE7
    static let ink = Color(red: 0.114, green: 0.106, blue: 0.094)  // #1D1B18
    static let mute = Color(red: 0.478, green: 0.447, blue: 0.408)  // #7A7268
    static let rule = Color(red: 0.847, green: 0.820, blue: 0.769)  // #D8D1C4
    static let hairline = Color(red: 0.878, green: 0.851, blue: 0.800)  // #E0D9CC
    /// Today's number and the line for now on the Calendar pages.
    static let accent = Color(red: 0.886, green: 0.341, blue: 0.298)  // #E2574C
    static let nightClock = Color(red: 0.231, green: 0.184, blue: 0.145)  // #3B2F25
    static let nightText = Color(red: 0.173, green: 0.141, blue: 0.114)  // #2C241D

    static func serif(_ size: CGFloat, weight: Font.Weight = .light) -> Font {
        .system(size: size, weight: weight, design: .serif).monospacedDigit()
    }

    static func text(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    static func time(_ date: Date) -> String {
        ClockText.time(date, locale: .app, timeZone: .autoupdatingCurrent)
    }

    /// "Tuesday, 8 December", in the iPad's language and region.
    static func longDate(_ date: Date) -> String {
        date.formatted(.appDateTime.weekday(.wide).day().month(.wide))
    }
}

/// Paper Night: black, a dim serif clock in the middle and the date under it.
struct PaperNight: View {
    let now: Date

    var body: some View {
        VStack(spacing: 18) {
            Text(Paper.time(now))
                .rollingDigits(Paper.time(now))
                .font(Paper.serif(200))
                .tracking(-4)
                .foregroundColor(Paper.nightClock)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(Paper.longDate(now)).font(Paper.text(20)).foregroundColor(Paper.nightText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
    }
}
