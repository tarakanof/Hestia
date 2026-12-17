import HestiaKit
import SwiftUI

/// Home Assistant's messages on Frame's Home, newest first, each until someone
/// taps Done (#90). A new one slides in from the top; Done fades it away.
struct HomeMessages: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let messages: [PanelMessage]
    /// How many cards fit; the rest are counted under them.
    let shown: Int
    let now: Date
    let calendar: Calendar
    let dismiss: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(messages.prefix(shown)) { message in
                HomeMessageCard(message: message, now: now, calendar: calendar) { dismiss(message.id) }
                    .transition(.asymmetric(
                        insertion: reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)),
                        removal: reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.92))
                    ))
            }
            if messages.count > shown {
                Text("More messages: \(messages.count - shown)")
                    .font(Frame.text(14, weight: .semibold))
                    .foregroundColor(Frame.mute)
                    .padding(.leading, 6)
            }
        }
        .animation(
            reduceMotion ? .linear(duration: 0.15) : .spring(response: 0.5, dampingFraction: 0.85),
            value: messages.map(\.id)
        )
    }
}

/// One message: its title, text and time, and a Done big enough for a child.
struct HomeMessageCard: View {
    let message: PanelMessage
    let now: Date
    let calendar: Calendar
    let done: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                if let title = message.title {
                    Text(verbatim: title)
                        .font(Frame.text(19, weight: .heavy))
                        .lineLimit(2)
                }
                Text(verbatim: message.message)
                    .font(Frame.text(message.title == nil ? 19 : 17, weight: message.title == nil ? .heavy : .medium))
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: time)
                    .font(Frame.text(13, weight: .semibold))
                    .opacity(0.65)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: done) {
                Text("Done")
                    .font(Frame.text(16, weight: .heavy))
                    .padding(.horizontal, 16)
                    .frame(minWidth: 60, minHeight: 60)
                    .background(Frame.ink, in: Capsule())
                    .foregroundColor(Frame.card)
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .foregroundColor(Frame.ink)
        .background(Frame.lit, in: RoundedRectangle(cornerRadius: 22))
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: Text("Done"), done)
    }

    /// "12:40", or "Yesterday 21:15" for one left from before today.
    private var time: String {
        let clock = message.received.formatted(Date.FormatStyle.appDateTime.hour().minute())
        guard !calendar.isDate(message.received, inSameDayAs: now) else { return clock }
        return message.received.formatted(Date.FormatStyle.appDateTime.weekday(.wide)) + " " + clock
    }
}
