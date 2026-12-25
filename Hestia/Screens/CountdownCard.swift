import HestiaKit
import SwiftUI

/// Home's Countdown card (#52), first in the right column: a COUNTDOWN label,
/// the emoji and title, the date, and the days left big (TODAY on the day). It
/// shows the nearest countdown still to come; a tap shows the next one, then
/// the first again. Nothing shows when none is left to come. Dial has the days
/// in a ring.
struct CountdownCard: View {
    @Environment(\.pageLook) private var look
    let countdowns: [Countdown]
    let now: Date
    let calendar: Calendar
    /// The card takes the height it is offered, to end level with the agenda.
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
                content(current)
            }
            .buttonStyle(.plain)
            .accessibilityHint(upcoming.count > 1 ? Text("Shows the next countdown.") : Text(verbatim: ""))
        }
    }

    /// The source's card (#94): COUNTDOWN over the emoji big on the left, the
    /// title and date beside it, and the days left on the right.
    private func content(_ item: Countdowns.Upcoming) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("COUNTDOWN").font(look.caps(11)).tracking(1.4).foregroundColor(look.mute)
            HStack(alignment: .center, spacing: 12) {
                if let emoji = item.countdown.emoji {
                    Text(verbatim: emoji).font(.system(size: 34))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: item.countdown.title)
                        .font(look.text(16, weight: .heavy))
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    if let date = item.countdown.day.date(in: calendar) {
                        Text(date, format: .appDateTime.weekday(.abbreviated).day().month(.wide))
                            .font(look.text(13, weight: .regular))
                            .foregroundColor(look.mute)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                daysLeft(item.daysLeft)
            }
        }
        .padding(.horizontal, look.inset)
        .padding(.vertical, 12)
        .padding(.bottom, cardFoot)
        .frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil, alignment: .topLeading)
        .homeCard(look)
        .contentShape(RoundedRectangle(cornerRadius: 16))
    }

    /// "DAYS" in the plural the count needs ("ДЕНЬ", "ДНЯ", "ДНЕЙ"): the
    /// catalog entry holds the number too, which the big figure already shows.
    private static func unit(_ days: Int) -> String {
        String(String(localized: "\(days) DAYS", bundle: .app, locale: .app).drop { $0.isNumber || $0.isWhitespace })
    }

    @ViewBuilder private func daysLeft(_ days: Int) -> some View {
        if days == 0 {
            Text("TODAY").font(look.number(28)).lineLimit(1).minimumScaleFactor(0.6)
                .foregroundColor(look.theme == .frame ? look.ink : look.accent)
        } else if look.theme == .dial {
            VStack(spacing: -2) {
                Text(verbatim: "\(days)").font(look.number(28)).lineLimit(1).minimumScaleFactor(0.5)
                Text(Self.unit(days)).font(look.caps(9.5)).foregroundColor(look.mute).lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(8)
            .frame(width: 72, height: 72)
            .background(Circle().strokeBorder(look.accent, lineWidth: 4))
        } else {
            VStack(alignment: .trailing, spacing: 0) {
                Text(verbatim: "\(days)").font(look.number(36)).lineLimit(1).minimumScaleFactor(0.5)
                Text(Self.unit(days))
                    .font(look.caps(9.5)).tracking(1).foregroundColor(look.mute)
            }
        }
    }
}
