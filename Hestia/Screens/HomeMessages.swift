import HestiaKit
import SwiftUI

/// Home Assistant's messages on Home, newest first, each until someone
/// taps Done (#90): one card with a row per message. A new one slides in from the top; Done fades it away.
/// `GlanceContent` animates the changes, so the first row and the last glide too.
struct HomeMessages: View {
    @Environment(\.pageLook) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let messages: [PanelMessage]
    /// How many rows fit; the rest are counted under them.
    let shown: Int
    let now: Date
    let calendar: Calendar
    /// The card takes the height it is offered, to end level with the agenda.
    var fills = false
    let dismiss: (UUID) -> Void
    @Environment(\.cardFoot) private var cardFoot

    var body: some View {
        let rows = Array(messages.prefix(shown))
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, message in
                VStack(spacing: 0) {
                    if index > 0 { Rectangle().fill(look.rule).frame(height: 1) }
                    HomeMessageCard(message: message, now: now, calendar: calendar) { dismiss(message.id) }
                }
                .transition(.asymmetric(
                    insertion: reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)),
                    removal: reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.92))
                ))
            }
            if messages.count > shown {
                Text("More messages: \(messages.count - shown)")
                    .font(look.text(13, weight: .semibold))
                    .foregroundColor(look.mute)
                    .padding(.top, 2)
                    .padding(.bottom, 10)
            }
        }
        .padding(.horizontal, look.inset)
        .padding(.vertical, 4)
        .padding(.bottom, cardFoot)
        .frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil, alignment: .topLeading)
        .homeCard(look)
    }
}

/// One message: a bell in a warm disc, the title, the text and the time,
/// and Done. The pill is the source's size; it takes touches 60 pt around, a
/// child's target.
struct HomeMessageCard: View {
    @Environment(\.pageLook) private var look
    let message: PanelMessage
    let now: Date
    let calendar: Calendar
    let done: () -> Void

    /// Around the pill, so the touch area is 60 pt tall.
    private static let reach: CGFloat = 12

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "bell.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(look.ink)
                .frame(width: 36, height: 36)
                .background(look.lit, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: message.title ?? message.message)
                    .font(look.text(16, weight: .heavy))
                    .lineLimit(2)
                Group {
                    if message.title != nil {
                        Text(verbatim: message.message + " · " + time)
                    } else {
                        Text(verbatim: time)
                    }
                }
                .font(look.text(13, weight: .regular))
                .opacity(0.8)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: done) {
                Text("Done")
                    .font(look.text(14, weight: .heavy))
                    .padding(.horizontal, 18)
                    .frame(height: 60 - 2 * Self.reach)
                    .foregroundColor(look.onChosen)
                    .background(look.chosen, in: look.pill)
                    .padding(Self.reach)
                    .contentShape(Rectangle())
                    // On Glance the waking touch takes it: Active replaces
                    // Glance before the button sees the touch end (#90 review).
                    .background(GeometryReader { box in
                        Color.clear.preference(key: MessageDoneFrames.self, value: [message.id: box.frame(in: .global)])
                    })
                    .padding(-Self.reach)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 12)
        .foregroundColor(look.ink)
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: Text("Done"), done)
    }

    /// "12:40", or "Tuesday 21:15" for one left from before today.
    private var time: String {
        let clock = message.received.formatted(Date.FormatStyle.appDateTime.hour().minute())
        guard !calendar.isDate(message.received, inSameDayAs: now) else { return clock }
        return message.received.formatted(Date.FormatStyle.appDateTime.weekday(.wide)) + " " + clock
    }
}

/// Where each message's Done is, for the touch that wakes Glance.
struct MessageDoneFrames: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]

    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }

    /// The message whose Done is under `point`, if any.
    static func message(at point: CGPoint, in frames: [UUID: CGRect]) -> UUID? {
        frames.first { $0.value.contains(point) }?.key
    }
}
