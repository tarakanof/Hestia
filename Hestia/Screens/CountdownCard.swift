import HestiaKit
import SwiftUI

/// Home's Countdown card (#52), first in the right column: a COUNTDOWN label,
/// the holiday picture or emoji, title, the date, and the days left big (TODAY on the day). It
/// shows the nearest countdown still to come; a tap shows the next one, then
/// the first again. Nothing shows when none is left to come. Dial has the days
/// in a ring.
struct CountdownCard: View {
    @Environment(\.pageLook) private var look
    let countdowns: [Countdown]
    let now: Date
    let calendar: Calendar
    /// The card takes the height it is offered, to end level with the agenda,
    /// and the days grow with it.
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

    private func content(_ item: Countdowns.Upcoming) -> some View {
        Group {
            if fills {
                ViewThatFits(in: .vertical) {
                    large(item, scale: 3)
                    large(item, scale: 2.2)
                    large(item, scale: 1.6)
                    wide(item)
                    small(item)
                }
            } else {
                small(item)
            }
        }
        .padding(.horizontal, look.inset)
        .padding(.vertical, 12)
        .padding(.bottom, cardFoot)
        .frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil, alignment: .topLeading)
        .homeCard(look)
        .contentShape(RoundedRectangle(cornerRadius: 16))
    }

    private var caption: some View {
        Text("COUNTDOWN").font(look.caps(11)).tracking(1.4).foregroundColor(look.mute)
    }

    /// With the column to itself: the days fill the card.
    private func large(_ item: Countdowns.Upcoming, scale: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            caption
            Spacer(minLength: 4)
            // The height chose the scale; "TODAY" may be too wide for it.
            ViewThatFits(in: .horizontal) {
                ForEach([3, 2.2, 1.6, 1].filter { $0 <= scale }, id: \.self) { figure(item, scale: $0, cardScale: scale) }
            }
            words(item, scale: 0.9 + scale / 4).padding(.top, 4)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func illustration(_ countdown: Countdown, width: CGFloat, emojiSize: CGFloat) -> some View {
        if let emoji = countdown.emoji {
            Text(verbatim: emoji).font(.system(size: emojiSize))
        } else if let holiday = countdown.holidayPicture {
            HolidayPicture(holiday: holiday, theme: look.theme)
                .frame(width: width, height: width / 1.6)
        }
    }

    private func figure(_ item: Countdowns.Upcoming, scale: CGFloat, cardScale: CGFloat) -> some View {
        let holiday = item.countdown.holidayPicture
        return HStack(spacing: holiday == nil ? 16 : 0) {
            daysLeft(item.daysLeft, scale: scale)
            Spacer(minLength: 0)
            if let holiday {
                // Size the art by card height even when a wide number scales down.
                // The PNG already has clear margins on every side.
                let width = min(220, 100 * cardScale, 130 * scale)
                HolidayPicture(holiday: holiday, theme: look.theme)
                    .frame(width: width, height: width / 1.6)
                    .padding(.horizontal, -width * 0.06)
                    .padding(.vertical, -width * 0.05)
            } else if let emoji = item.countdown.emoji {
                Text(verbatim: emoji).font(.system(size: 32 * scale))
            }
        }
    }

    /// Too low for the days over the words: bigger, side by side, in the
    /// middle of the card. "TODAY" is as wide as the words beside it can
    /// spare, so it stays as it is.
    private func wide(_ item: Countdowns.Upcoming) -> some View {
        let isToday = item.daysLeft == 0
        return VStack(alignment: .leading, spacing: 0) {
            caption
            Spacer(minLength: 4)
            row(item, scale: isToday ? 1 : 1.6, words: isToday ? 1 : 1.25)
            Spacer(minLength: 0)
        }
    }

    private func row(_ item: Countdowns.Upcoming, scale: CGFloat, words size: CGFloat) -> some View {
        HStack(alignment: .center, spacing: 12) {
            // TODAY takes more room than a number. Keep the art in the
            // same footprint as an emoji so the month remains readable.
            illustration(item.countdown, width: item.daysLeft == 0 ? 40 : 68 * size, emojiSize: 34 * size)
            words(item, scale: size)
            Spacer(minLength: 4)
            daysLeft(item.daysLeft, scale: scale).layoutPriority(1)
        }
    }

    private func small(_ item: Countdowns.Upcoming) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            caption
            row(item, scale: 1, words: 1)
        }
        // Its text can shrink, so it would ask for less room than it takes
        // and push the last card off the page.
        .fixedSize(horizontal: false, vertical: true)
    }

    private func words(_ item: Countdowns.Upcoming, scale: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: item.countdown.title)
                .font(look.text(16 * scale, weight: .heavy))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            if let date = item.countdown.day.date(in: calendar) {
                Text(date, format: .appDateTime.weekday(.abbreviated).day().month(.wide))
                    .font(look.text(13 * scale, weight: .regular))
                    .foregroundColor(look.mute)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    /// "DAYS" in the plural the count needs ("ДЕНЬ", "ДНЯ", "ДНЕЙ"): the
    /// catalog entry holds the number too, which the big figure already shows.
    private static func unit(_ days: Int) -> String {
        String(String(localized: "\(days) DAYS", bundle: .app, locale: .app).drop { $0.isNumber || $0.isWhitespace })
    }

    @ViewBuilder private func daysLeft(_ days: Int, scale: CGFloat) -> some View {
        if days == 0 {
            Text("TODAY").font(look.number(28 * scale)).lineLimit(1).minimumScaleFactor(0.6)
                .foregroundColor(look.theme == .frame ? look.ink : look.accent)
        } else if look.theme == .dial {
            // The ring grows less than the figure, which it has to spare for.
            let size = 72 * (1 + (scale - 1) * 0.65)
            VStack(spacing: -2 * scale) {
                Text(verbatim: "\(days)").font(look.number(size * 0.39)).lineLimit(1).minimumScaleFactor(0.5)
                Text(Self.unit(days)).font(look.caps(size * 0.132)).foregroundColor(look.mute).lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(size * 0.11)
            .frame(width: size, height: size)
            .background(Circle().strokeBorder(look.accent, lineWidth: 4 * min(scale, 1.5)))
        } else {
            let unit = Text(Self.unit(days)).font(look.caps(scale > 1 ? 15 : 9.5)).tracking(1).foregroundColor(look.mute)
            if scale > 1 {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: "\(days)").font(look.number(36 * scale)).lineLimit(1).minimumScaleFactor(0.5)
                    unit
                }
            } else {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(verbatim: "\(days)").font(look.number(36)).lineLimit(1).minimumScaleFactor(0.5)
                    unit
                }
            }
        }
    }
}
