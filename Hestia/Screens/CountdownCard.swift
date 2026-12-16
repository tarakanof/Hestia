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

    private func content(_ item: Countdowns.Upcoming) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("COUNTDOWN").font(Frame.caps(13)).tracking(1).foregroundColor(Frame.mute)
                Text(title(item.countdown))
                    .font(Frame.text(20, weight: .heavy))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                if let date = item.countdown.day.date(in: calendar) {
                    Text(date, format: .appDateTime.day().month(.wide).year())
                        .font(Frame.text(15, weight: .regular))
                        .foregroundColor(Frame.mute)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            daysLeft(item.daysLeft)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Frame.card, in: RoundedRectangle(cornerRadius: 20))
        .contentShape(RoundedRectangle(cornerRadius: 20))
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
            Text("TODAY").font(Frame.number(34)).lineLimit(1).minimumScaleFactor(0.6)
        } else {
            VStack(alignment: .trailing, spacing: 0) {
                Text(verbatim: "\(days)").font(Frame.number(56)).lineLimit(1).minimumScaleFactor(0.5)
                Text(Self.unit(days))
                    .font(Frame.caps(13)).tracking(1).foregroundColor(Frame.mute)
            }
        }
    }
}
