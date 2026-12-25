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

/// Paper Ambient: the date, a large thin serif clock, a hairline, then what's
/// next. Weather joins the bottom row with #5.
struct PaperAmbient: View {
    let now: Date
    let next: CalendarEvent?
    let calendar: Calendar

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(Paper.longDate(now)).font(Paper.text(22)).foregroundColor(Paper.mute)
            Text(Paper.time(now))
                .rollingDigits(Paper.time(now))
                .font(Paper.serif(300))
                .tracking(-8)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            Rectangle().fill(Paper.rule).frame(height: 1)
            HStack(alignment: .top, spacing: 28) {
                if let next {
                    Circle().fill(next.color.color).frame(width: 14, height: 14).padding(.top, 14)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(next.title).font(Paper.serif(44, weight: .regular)).lineLimit(1)
                        Text(PaperWhen.text(Agenda.when(next, now: now, calendar: calendar), calendar: next.calendarTitle))
                            .font(Paper.text(20)).foregroundColor(Paper.mute)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(height: 150, alignment: .top)
            .padding(.top, 30)
        }
        .padding(.horizontal, 72)
        .padding(.top, 60)
        .foregroundColor(Paper.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Paper.paper.ignoresSafeArea())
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

/// Paper's words for times: lower-case and plain.
enum PaperWhen {
    static func text(_ when: AgendaWhen, calendar title: String) -> String {
        let time = Date.FormatStyle.appDateTime.hour().minute()
        let when: String = switch when {
        case .now(let until): String(localized: "Now, until \(until.formatted(time))", bundle: .app, locale: .app)
        case .today(let at): at.formatted(time)
        case .tomorrow(let at): String(localized: "Tomorrow \(at.formatted(time))", bundle: .app, locale: .app)
        case .later(let at): at.formatted(.appDateTime.weekday().day().hour().minute())
        }
        return [when, title].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
