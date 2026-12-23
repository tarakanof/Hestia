import HestiaKit
import SwiftUI

/// Home's Countdown card (#52), first in the right column: a COUNTDOWN label,
/// the emoji and title, the date, and the days left big (TODAY on the day). It
/// shows the nearest countdown still to come; a tap shows the next one, then
/// the first again. Nothing shows when none is left to come. Paper and Dial
/// draw it their own way (#80).
struct CountdownCard: View {
    var theme: Theme = .frame
    let countdowns: [Countdown]
    let now: Date
    let calendar: Calendar
    /// Frame: the card takes the height it is offered, to end level with the agenda.
    var fills = false
    @Environment(\.cardFoot) private var cardFoot
    /// Which of the upcoming ones is shown; wraps around.
    @State private var shown = 0

    var body: some View {
        let upcoming = Countdowns.upcoming(countdowns, now: now, calendar: calendar)
        if !upcoming.isEmpty {
            let current = upcoming[shown % upcoming.count]
            Button {
                // Which one is shown is counted from the list as it is now.
                shown = (shown % upcoming.count + 1) % upcoming.count
            } label: {
                face(current)
            }
            .buttonStyle(.plain)
            .accessibilityHint(upcoming.count > 1 ? Text("Shows the next countdown.") : Text(verbatim: ""))
        }
    }

    @ViewBuilder private func face(_ item: Countdowns.Upcoming) -> some View {
        switch theme {
        case .frame: content(item)
        case .paper:
            PaperCountdown(
                title: title(item.countdown), date: item.countdown.day.date(in: calendar),
                days: item.daysLeft, unit: Self.unit(item.daysLeft)
            )
        case .dial:
            DialCountdown(
                title: title(item.countdown), date: item.countdown.day.date(in: calendar),
                days: item.daysLeft, unit: Self.unit(item.daysLeft)
            )
        }
    }

    /// The source's card (#94): COUNTDOWN over the emoji big on the left, the
    /// title and date beside it, and the days left on the right.
    private func content(_ item: Countdowns.Upcoming) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("COUNTDOWN").font(Frame.caps(11)).tracking(1.4).foregroundColor(Frame.mute)
            HStack(alignment: .center, spacing: 12) {
                if let emoji = item.countdown.emoji {
                    Text(verbatim: emoji).font(.system(size: 34))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: item.countdown.title)
                        .font(Frame.text(16, weight: .heavy))
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    if let date = item.countdown.day.date(in: calendar) {
                        Text(date, format: .appDateTime.weekday(.abbreviated).day().month(.wide))
                            .font(Frame.text(13, weight: .regular))
                            .foregroundColor(Frame.mute)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                daysLeft(item.daysLeft)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .padding(.bottom, cardFoot)
        .frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil, alignment: .topLeading)
        .background(Frame.card, in: RoundedRectangle(cornerRadius: 16))
        .contentShape(RoundedRectangle(cornerRadius: 16))
    }

    private func title(_ countdown: Countdown) -> String {
        [countdown.emoji, countdown.title].compactMap { $0 }.joined(separator: " ")
    }

    /// "DAYS" in the plural the count needs ("ДЕНЬ", "ДНЯ", "ДНЕЙ"): the
    /// catalog entry holds the number too, which the big figure already shows.
    private static func unit(_ days: Int) -> String {
        String(String(localized: "\(days) DAYS", bundle: .app, locale: .app).drop { $0.isNumber || $0.isWhitespace })
    }

    @ViewBuilder private func daysLeft(_ days: Int) -> some View {
        if days == 0 {
            Text("TODAY").font(Frame.number(28)).lineLimit(1).minimumScaleFactor(0.6)
        } else {
            VStack(alignment: .trailing, spacing: 0) {
                Text(verbatim: "\(days)").font(Frame.number(36)).lineLimit(1).minimumScaleFactor(0.5)
                Text(Self.unit(days))
                    .font(Frame.caps(9.5)).tracking(1).foregroundColor(Frame.mute)
            }
        }
    }
}
