import HestiaKit
import SwiftUI

/// Home Assistant's messages on Frame's Home, newest first, each until someone
/// taps Done (#90). A new one slides in from the top; Done fades it away.
/// `GlanceContent` animates the changes, so the first card and the last glide too.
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
            // On Glance the waking touch takes it: Active replaces Glance
            // before the button sees the touch end (#90 review).
            .background(GeometryReader { box in
                Color.clear.preference(key: MessageDoneFrames.self, value: [message.id: box.frame(in: .global)])
            })
        }
        .padding(16)
        .foregroundColor(Frame.ink)
        .background(Frame.lit, in: RoundedRectangle(cornerRadius: 22))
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
